-- Study Motivate v1.12.124
-- 共有ホワイトボードを区画単位で差分同期するための追加テーブル・RPC。
-- 既存のgroup_whiteboardsとmerge_group_whiteboardは削除・変更しません。
-- 既存データは初回アクセス時に移行し、旧アプリからの更新も整数番号で検出します。

BEGIN;

CREATE TABLE IF NOT EXISTS public.group_whiteboard_partitions (
  group_id uuid NOT NULL,
  partition_x integer NOT NULL,
  partition_y integer NOT NULL,
  revision bigint NOT NULL DEFAULT 1 CHECK (revision > 0),
  partition_data jsonb NOT NULL DEFAULT '{"notes":[],"strokes":[]}'::jsonb,
  updated_by uuid,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (group_id, partition_x, partition_y),
  CONSTRAINT group_whiteboard_partitions_data_object
    CHECK (jsonb_typeof(partition_data) = 'object'),
  CONSTRAINT group_whiteboard_partitions_data_size
    CHECK (pg_column_size(partition_data) <= 8388608),
  CONSTRAINT group_whiteboard_partitions_coordinates
    CHECK (abs(partition_x::bigint) <= 100000 AND abs(partition_y::bigint) <= 100000)
);

ALTER TABLE public.group_whiteboard_partitions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.group_whiteboard_partitions FROM PUBLIC, anon, authenticated;

-- 旧アプリがgroup_whiteboardsを更新した場合だけ、整数番号で新アプリへ変更を知らせます。
CREATE TABLE IF NOT EXISTS public.group_whiteboard_legacy_revisions (
  group_id uuid PRIMARY KEY,
  revision bigint NOT NULL DEFAULT 0 CHECK (revision >= 0)
);
ALTER TABLE public.group_whiteboard_legacy_revisions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.group_whiteboard_legacy_revisions FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.bump_group_whiteboard_legacy_revision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  target_group_id uuid;
BEGIN
  IF TG_OP = 'DELETE' THEN
    target_group_id := OLD.group_id;
  ELSE
    target_group_id := NEW.group_id;
  END IF;

  INSERT INTO public.group_whiteboard_legacy_revisions (group_id, revision)
  VALUES (target_group_id, 1)
  ON CONFLICT (group_id)
  DO UPDATE SET revision = public.group_whiteboard_legacy_revisions.revision + 1;

  IF TG_OP = 'DELETE' THEN
    RETURN OLD;
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.bump_group_whiteboard_legacy_revision() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS group_whiteboards_bump_legacy_revision ON public.group_whiteboards;
CREATE TRIGGER group_whiteboards_bump_legacy_revision
AFTER INSERT OR UPDATE OR DELETE ON public.group_whiteboards
FOR EACH ROW
EXECUTE FUNCTION public.bump_group_whiteboard_legacy_revision();

CREATE OR REPLACE FUNCTION public.get_group_whiteboard_partition_revisions(p_group_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  result jsonb;
  legacy_revision bigint;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'ログインが必要です';
  END IF;
  IF NOT public.is_group_member(auth.uid(), p_group_id) THEN
    RAISE EXCEPTION 'グループへのアクセス権がありません';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'x', partition_x,
        'y', partition_y,
        'revision', revision
      )
      ORDER BY partition_y, partition_x
    ),
    '[]'::jsonb
  )
  INTO result
  FROM public.group_whiteboard_partitions
  WHERE group_id = p_group_id;

  SELECT revision INTO legacy_revision
  FROM public.group_whiteboard_legacy_revisions
  WHERE group_id = p_group_id;

  RETURN jsonb_build_object(
    'legacy_revision', COALESCE(legacy_revision, 0),
    'partitions', result
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.get_group_whiteboard_partition_changes(
  p_group_id uuid,
  p_known_revisions jsonb DEFAULT '[]'::jsonb
)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  result jsonb;
  known_item jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'ログインが必要です';
  END IF;
  IF NOT public.is_group_member(auth.uid(), p_group_id) THEN
    RAISE EXCEPTION 'グループへのアクセス権がありません';
  END IF;
  IF jsonb_typeof(COALESCE(p_known_revisions, '[]'::jsonb)) <> 'array'
     OR jsonb_array_length(COALESCE(p_known_revisions, '[]'::jsonb)) > 10000 THEN
    RAISE EXCEPTION '既知の変更番号が不正です';
  END IF;
  FOR known_item IN SELECT value FROM jsonb_array_elements(COALESCE(p_known_revisions, '[]'::jsonb))
  LOOP
    IF jsonb_typeof(known_item) IS DISTINCT FROM 'object'
       OR jsonb_typeof(known_item->'x') IS DISTINCT FROM 'number'
       OR jsonb_typeof(known_item->'y') IS DISTINCT FROM 'number'
       OR jsonb_typeof(known_item->'revision') IS DISTINCT FROM 'number'
       OR (known_item->>'x')::numeric <> trunc((known_item->>'x')::numeric)
       OR (known_item->>'y')::numeric <> trunc((known_item->>'y')::numeric)
       OR abs((known_item->>'x')::numeric) > 100000
       OR abs((known_item->>'y')::numeric) > 100000
       OR (known_item->>'revision')::numeric <> trunc((known_item->>'revision')::numeric)
       OR (known_item->>'revision')::numeric < 0
       OR (known_item->>'revision')::numeric > 9223372036854775807 THEN
      RAISE EXCEPTION '既知の変更番号に不正な値があります';
    END IF;
  END LOOP;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'x', p.partition_x,
        'y', p.partition_y,
        'revision', p.revision,
        'data', p.partition_data
      )
      ORDER BY p.partition_y, p.partition_x
    ),
    '[]'::jsonb
  )
  INTO result
  FROM public.group_whiteboard_partitions p
  WHERE p.group_id = p_group_id
    AND p.revision > COALESCE((
      SELECT max((v->>'revision')::bigint)
      FROM jsonb_array_elements(COALESCE(p_known_revisions, '[]'::jsonb)) v
      WHERE (v->>'x')::integer = p.partition_x
        AND (v->>'y')::integer = p.partition_y
    ), 0);

  RETURN result;
END;
$$;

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

  -- 同一グループの書き込みを直列化し、容量上限の同時超過を防ぎます。
  PERFORM pg_advisory_xact_lock(hashtextextended(p_group_id::text, 0));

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

REVOKE ALL ON FUNCTION public.get_group_whiteboard_partition_revisions(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_group_whiteboard_partition_changes(uuid, jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard_partitions(uuid, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_group_whiteboard_partition_revisions(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_group_whiteboard_partition_changes(uuid, jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard_partitions(uuid, jsonb) TO authenticated;

COMMIT;
