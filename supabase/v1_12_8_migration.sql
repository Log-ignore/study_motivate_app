-- Study Motivate v1.12.8: 共有ホワイトボードのテーブル・RLS・RPCを統合
-- 既存データは保持。Supabase SQL Editorで一度実行してください。
BEGIN;

CREATE TABLE IF NOT EXISTS public.group_whiteboards (
  group_id uuid PRIMARY KEY REFERENCES public.study_groups(id) ON DELETE CASCADE,
  board_data jsonb NOT NULL DEFAULT '{"schemaVersion":2,"notes":[],"strokes":[],"resetAt":0,"resetUpdatedAt":0,"space":{"width":0,"height":0}}'::jsonb,
  updated_by uuid REFERENCES public.app_users(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT group_whiteboards_board_data_object CHECK (jsonb_typeof(board_data)='object')
);

ALTER TABLE public.group_whiteboards ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.group_whiteboards FROM PUBLIC,anon,authenticated;
GRANT SELECT ON TABLE public.group_whiteboards TO authenticated;
GRANT ALL ON TABLE public.group_whiteboards TO service_role;

-- 既存の許可的ポリシーが残っていても迂回できないよう、この専用テーブルのポリシーを再構成する。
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

-- 無効化済みユーザーは、access JWTの有効期限が残っていてもグループメンバーとして扱わない。
CREATE OR REPLACE FUNCTION public.is_group_member(p_user uuid,p_group uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
  SELECT auth.uid()=p_user AND EXISTS (
    SELECT 1
    FROM public.group_members gm
    JOIN public.app_users u ON u.id=gm.user_id
    WHERE gm.user_id=p_user
      AND gm.group_id=p_group
      AND u.is_disabled IS FALSE
  );
$fn$;

CREATE OR REPLACE FUNCTION public.merge_whiteboard_jsonb(a jsonb,b jsonb)
RETURNS jsonb
LANGUAGE plpgsql STABLE SET search_path=''
AS $fn$
DECLARE
 x jsonb:=CASE WHEN jsonb_typeof(a)='object' THEN a ELSE '{}'::jsonb END;
 y jsonb:=CASE WHEN jsonb_typeof(b)='object' THEN b ELSE '{}'::jsonb END;
 cap numeric:=extract(epoch from now())*1000+300000;
 xr numeric:=CASE WHEN COALESCE(x->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (x->>'resetUpdatedAt')::numeric<=cap THEN (x->>'resetUpdatedAt')::numeric ELSE 0 END ELSE 0 END;
 yr numeric:=CASE WHEN COALESCE(y->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (y->>'resetUpdatedAt')::numeric<=cap THEN (y->>'resetUpdatedAt')::numeric ELSE 0 END ELSE 0 END;
 xt numeric:=CASE WHEN COALESCE(x->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (x->>'resetAt')::numeric<=cap THEN (x->>'resetAt')::numeric ELSE 0 END ELSE 0 END;
 yt numeric:=CASE WHEN COALESCE(y->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (y->>'resetAt')::numeric<=cap THEN (y->>'resetAt')::numeric ELSE 0 END ELSE 0 END;
 rt numeric;rr numeric;nn jsonb;ss jsonb;
BEGIN
 IF COALESCE(x->>'schemaVersion','')<>'2' THEN
   RETURN jsonb_set(COALESCE(y,'{}'::jsonb),'{schemaVersion}','2'::jsonb,true);
 END IF;
 rr:=GREATEST(xr,yr);
 rt:=CASE WHEN xr>yr THEN xt WHEN yr>xr THEN yt ELSE GREATEST(xt,yt) END;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO nn
 FROM (
   SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item
   FROM (
     SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'notes')='array' THEN x->'notes' ELSE '[]'::jsonb END)
     UNION ALL
     SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'notes')='array' THEN y->'notes' ELSE '[]'::jsonb END)
   ) q
   WHERE jsonb_typeof(item)='object'
     AND (rt=0 OR (CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END ELSE 0 END)>rt)
   ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),
     CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END ELSE 0 END DESC,
     item::text DESC
 ) q;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO ss
 FROM (
   SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item
   FROM (
     SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'strokes')='array' THEN x->'strokes' ELSE '[]'::jsonb END)
     UNION ALL
     SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'strokes')='array' THEN y->'strokes' ELSE '[]'::jsonb END)
   ) q
   WHERE jsonb_typeof(item)='object'
     AND (rt=0 OR (CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END ELSE 0 END)>rt)
   ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),
     CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' THEN CASE WHEN (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END ELSE 0 END DESC,
     item::text DESC
 ) q;
 RETURN jsonb_build_object(
   'schemaVersion',2,'notes',nn,'strokes',ss,'resetAt',rt,'resetUpdatedAt',rr,
   'space',CASE WHEN jsonb_typeof(y->'space')='object' THEN y->'space'
     WHEN jsonb_typeof(x->'space')='object' THEN x->'space'
     ELSE jsonb_build_object('width',0,'height',0) END
 );
END;
$fn$;

CREATE OR REPLACE FUNCTION public.guard_group_whiteboard_merge()
RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
  NEW.board_data:=public.merge_whiteboard_jsonb(OLD.board_data,NEW.board_data);
  IF pg_column_size(NEW.board_data)>2097152 THEN
    RAISE EXCEPTION '共有ホワイトボードのデータが2MiBを超えています';
  END IF;
  RETURN NEW;
END;
$fn$;

DROP TRIGGER IF EXISTS group_whiteboards_merge_before_update ON public.group_whiteboards;
CREATE TRIGGER group_whiteboards_merge_before_update
BEFORE UPDATE OF board_data ON public.group_whiteboards
FOR EACH ROW EXECUTE FUNCTION public.guard_group_whiteboard_merge();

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

REVOKE ALL ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.guard_group_whiteboard_merge() FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;

COMMIT;
