-- Study Motivate v1.12.129: 共有ホワイトボードのstatement_timeout対策
-- 既存データ・テーブル・容量上限・区画数・権限は変更しません。
-- 同一グループの保存ロックを待ち続けず、競合時はSQLSTATE 40001で早期に返します。
-- クライアント側は8区画ずつ保存し、部分成功した場合も次回は未同期区画から再開します。
BEGIN;
CREATE OR REPLACE FUNCTION public.merge_group_whiteboard_partitions(
  p_group_id uuid,
  p_partitions jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  item jsonb;
  px integer;
  py integer;
  pdata jsonb;
  result jsonb := '[]'::jsonb;
  saved jsonb;
  item_count integer := 0;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'ログインが必要です';
  END IF;
  IF NOT public.is_group_member(auth.uid(), p_group_id) THEN
    RAISE EXCEPTION 'グループへのアクセス権がありません';
  END IF;

  -- 同一グループの書き込みを直列化しつつ、競合時にstatement_timeoutまで待たせず即時に再試行可能な競合エラーを返します。
  IF NOT pg_try_advisory_xact_lock(hashtextextended(p_group_id::text, 0)) THEN
    RAISE EXCEPTION '他の端末が同じグループのホワイトボードを保存中です。最新状態を取得して再試行してください'
      USING ERRCODE = '40001';
  END IF;

  IF jsonb_typeof(p_partitions) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION '区画データは配列で指定してください';
  END IF;

  FOR item IN SELECT value FROM jsonb_array_elements(p_partitions)
  LOOP
    item_count := item_count + 1;
    IF item_count > 64 THEN
      RAISE EXCEPTION '一度に保存できる区画は64個までです';
    END IF;
    IF jsonb_typeof(item) <> 'object'
       OR jsonb_typeof(item->'x') IS DISTINCT FROM 'number'
       OR jsonb_typeof(item->'y') IS DISTINCT FROM 'number'
       OR jsonb_typeof(item->'data') IS DISTINCT FROM 'object' THEN
      RAISE EXCEPTION '区画データの形式が不正です';
    END IF;

    IF (item->>'x')::numeric <> trunc((item->>'x')::numeric)
       OR (item->>'y')::numeric <> trunc((item->>'y')::numeric) THEN
      RAISE EXCEPTION '区画座標は整数で指定してください';
    END IF;
    px := (item->>'x')::integer;
    py := (item->>'y')::integer;
    pdata := item->'data';

    IF abs(px::bigint) > 100000 OR abs(py::bigint) > 100000 THEN
      RAISE EXCEPTION '区画座標が上限を超えています';
    END IF;
    IF pg_column_size(pdata) > 8388608 THEN
      RAISE EXCEPTION '区画データは8MiB以下にしてください';
    END IF;
    IF jsonb_typeof(pdata->'notes') IS DISTINCT FROM 'array'
       OR jsonb_typeof(pdata->'strokes') IS DISTINCT FROM 'array' THEN
      RAISE EXCEPTION '区画データにnotes/strokes配列が必要です';
    END IF;

    IF jsonb_typeof(item->'expectedRevision') IS DISTINCT FROM 'number'
       OR (item->>'expectedRevision')::numeric <> trunc((item->>'expectedRevision')::numeric)
       OR (item->>'expectedRevision')::numeric < 0 THEN
      RAISE EXCEPTION '区画の期待変更番号が不正です';
    END IF;
    IF (item->>'expectedRevision')::bigint > 0
       AND NOT EXISTS (
         SELECT 1 FROM public.group_whiteboard_partitions
         WHERE group_id = p_group_id
           AND partition_x = px
           AND partition_y = py
       ) THEN
      RAISE EXCEPTION '区画が削除または初期化されています。最新データを再取得してください'
        USING ERRCODE = '40001';
    END IF;

    INSERT INTO public.group_whiteboard_partitions (
      group_id, partition_x, partition_y, revision,
      partition_data, updated_by, updated_at
    )
    VALUES (
      p_group_id, px, py, 1, pdata, auth.uid(), now()
    )
    ON CONFLICT (group_id, partition_x, partition_y)
    DO UPDATE SET
      revision = public.group_whiteboard_partitions.revision + 1,
      partition_data = EXCLUDED.partition_data,
      updated_by = auth.uid(),
      updated_at = now()
    WHERE public.group_whiteboard_partitions.revision = (item->>'expectedRevision')::bigint
    RETURNING jsonb_build_object(
      'x', partition_x,
      'y', partition_y,
      'revision', revision
    ) INTO saved;

    IF saved IS NULL THEN
      RAISE EXCEPTION '区画の同時編集を検出しました。最新データを再取得してください'
        USING ERRCODE = '40001';
    END IF;

    result := result || jsonb_build_array(saved);
  END LOOP;

  IF (
    SELECT COALESCE(sum(pg_column_size(partition_data)), 0)
    FROM public.group_whiteboard_partitions
    WHERE group_id = p_group_id
  ) > 8388608 THEN
    RAISE EXCEPTION '共有ホワイトボード全体の保存上限（8MiB）を超えています';
  END IF;

  RETURN result;
END;
$$;

REVOKE ALL ON FUNCTION public.merge_group_whiteboard_partitions(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard_partitions(uuid, jsonb) TO authenticated;
COMMIT;
