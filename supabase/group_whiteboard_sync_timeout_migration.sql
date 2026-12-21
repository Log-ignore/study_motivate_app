-- Study Motivate 共有ホワイトボード同期タイムアウト対策
-- RPC内とBEFORE UPDATEトリガーで二重に行っていたマージを1回に統一します。
-- 既存データ、権限判定、サイズ・件数上限は変更しません。
BEGIN;
CREATE OR REPLACE FUNCTION public.merge_group_whiteboard(
 p_group_id uuid,p_board_data jsonb,p_updated_by uuid
) RETURNS public.group_whiteboards
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE saved public.group_whiteboards;
BEGIN
 IF auth.uid() IS NULL THEN RAISE EXCEPTION 'authentication required'; END IF;
 IF p_updated_by IS DISTINCT FROM auth.uid() THEN RAISE EXCEPTION '更新者IDがログインユーザーと一致しません'; END IF;
 IF NOT public.is_group_member(auth.uid(),p_group_id) THEN RAISE EXCEPTION 'グループ参加者のみ共有ボードを編集できます'; END IF;
 IF p_board_data IS NULL OR jsonb_typeof(p_board_data)<>'object' THEN RAISE EXCEPTION '共有ボードのデータ形式が不正です'; END IF;
 IF pg_column_size(p_board_data)>2097152 THEN RAISE EXCEPTION '共有ホワイトボードのデータは2MiB以下にしてください'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'notes')='array' THEN p_board_data->'notes' ELSE '[]'::jsonb END))>500 THEN RAISE EXCEPTION 'メモは500件までです'; END IF;
 IF (SELECT count(*) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'strokes')='array' THEN p_board_data->'strokes' ELSE '[]'::jsonb END))>3000 THEN RAISE EXCEPTION 'ストロークは3000件までです'; END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'strokes')='array' THEN p_board_data->'strokes' ELSE '[]'::jsonb END) st WHERE CASE WHEN jsonb_typeof(st.value->'points')='array' THEN jsonb_array_length(st.value->'points')>5000 ELSE false END) THEN RAISE EXCEPTION '1ストロークあたりの点は5000件までです'; END IF;
 -- BEFORE UPDATEトリガーがOLDとNEWを一度だけマージするため、ここでは未加工の入力を渡す。
 INSERT INTO public.group_whiteboards(group_id,board_data,updated_by) VALUES(p_group_id,p_board_data,p_updated_by)
 ON CONFLICT(group_id) DO UPDATE SET board_data=EXCLUDED.board_data,updated_by=EXCLUDED.updated_by,updated_at=pg_catalog.now()
 RETURNING * INTO saved;
 RETURN saved;
END;
$fn$;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;
COMMIT;
