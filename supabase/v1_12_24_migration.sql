-- Study Motivate v1.12.24: 共有ホワイトボードのRPC・権限を安全な仕様へ統一
-- 既存データは保持します。Supabase SQL Editorで全文を一度実行してください。
BEGIN;

ALTER TABLE public.group_whiteboards ENABLE ROW LEVEL SECURITY;

ALTER TABLE public.group_whiteboards
  DROP CONSTRAINT IF EXISTS group_whiteboards_board_data_check1;
ALTER TABLE public.group_whiteboards
  ADD CONSTRAINT group_whiteboards_board_data_check1
  CHECK (pg_column_size(board_data) <= 2097152);
REVOKE ALL ON TABLE public.group_whiteboards FROM PUBLIC,anon,authenticated;
GRANT SELECT ON TABLE public.group_whiteboards TO authenticated;
GRANT ALL ON TABLE public.group_whiteboards TO service_role;

DO $policies$
DECLARE p record;
BEGIN
  FOR p IN
    SELECT policyname FROM pg_policies
    WHERE schemaname='public' AND tablename='group_whiteboards'
  LOOP
    EXECUTE format('DROP POLICY %I ON public.group_whiteboards',p.policyname);
  END LOOP;
END;
$policies$;

CREATE POLICY group_whiteboards_member_read
ON public.group_whiteboards FOR SELECT TO authenticated
USING (public.is_group_member((SELECT auth.uid()),group_id));

CREATE OR REPLACE FUNCTION public.merge_group_whiteboard(
  p_group_id uuid,
  p_board_data jsonb,
  p_updated_by uuid
)
RETURNS public.group_whiteboards
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
DECLARE saved public.group_whiteboards;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'authentication required';
  END IF;
  IF p_updated_by IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION '更新者IDがログインユーザーと一致しません';
  END IF;
  IF NOT public.is_group_member(auth.uid(),p_group_id) THEN
    RAISE EXCEPTION 'グループ参加者のみ共有ボードを編集できます';
  END IF;
  IF p_board_data IS NULL OR jsonb_typeof(p_board_data)<>'object' THEN
    RAISE EXCEPTION '共有ボードのデータ形式が不正です';
  END IF;
  IF pg_column_size(p_board_data)>2097152 THEN
    RAISE EXCEPTION '共有ホワイトボードのデータは2MiB以下にしてください';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(
       CASE WHEN jsonb_typeof(p_board_data->'notes')='array'
         THEN p_board_data->'notes' ELSE '[]'::jsonb END
     )) > 500 THEN
    RAISE EXCEPTION 'メモは500件までです';
  END IF;
  IF (SELECT count(*) FROM jsonb_array_elements(
       CASE WHEN jsonb_typeof(p_board_data->'strokes')='array'
         THEN p_board_data->'strokes' ELSE '[]'::jsonb END
     )) > 3000 THEN
    RAISE EXCEPTION 'ストロークは3000件までです';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(CASE WHEN jsonb_typeof(p_board_data->'strokes')='array' THEN p_board_data->'strokes' ELSE '[]'::jsonb END) st
    WHERE CASE WHEN jsonb_typeof(st.value->'points')='array'
      THEN jsonb_array_length(st.value->'points')>5000 ELSE false END
  ) THEN
    RAISE EXCEPTION '1ストロークあたりの点は5000件までです';
  END IF;
  INSERT INTO public.group_whiteboards(group_id,board_data,updated_by)
  VALUES(p_group_id,p_board_data,p_updated_by)
  ON CONFLICT(group_id) DO UPDATE
  SET board_data=public.merge_whiteboard_jsonb(public.group_whiteboards.board_data,EXCLUDED.board_data),
      updated_by=EXCLUDED.updated_by,
      updated_at=pg_catalog.now()
  RETURNING * INTO saved;
  RETURN saved;
END;
$fn$;

REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;

COMMIT;
