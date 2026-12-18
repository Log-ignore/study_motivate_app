-- Study Motivate v1.11.3 安定性・共有データ保護 migration
-- 既存の初期スキーマ、group_whiteboards、scheduled_push_notificationsを前提とする。
BEGIN;
ALTER TABLE public.study_daily_stats ADD COLUMN IF NOT EXISTS time_ranges jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.app_notices ADD COLUMN IF NOT EXISTS source_key text;
CREATE UNIQUE INDEX IF NOT EXISTS app_notices_source_key_uidx ON public.app_notices(source_key);
CREATE TABLE IF NOT EXISTS public.scheduled_push_deliveries(
 scheduled_push_id uuid NOT NULL REFERENCES public.scheduled_push_notifications(id) ON DELETE CASCADE,
 endpoint text NOT NULL,status text NOT NULL CHECK(status IN('sent','failed','expired')),
 attempts integer NOT NULL DEFAULT 0 CHECK(attempts>=0),last_error text,
 created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(scheduled_push_id,endpoint));
CREATE INDEX IF NOT EXISTS scheduled_push_deliveries_status_idx ON public.scheduled_push_deliveries(scheduled_push_id,status);
ALTER TABLE public.scheduled_push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.scheduled_push_deliveries FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.scheduled_push_deliveries TO service_role;
CREATE OR REPLACE FUNCTION public.merge_whiteboard_jsonb(a jsonb,b jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path=''
AS $fn$
DECLARE x jsonb:=CASE WHEN jsonb_typeof(a)='object' THEN a ELSE '{}'::jsonb END;
 y jsonb:=CASE WHEN jsonb_typeof(b)='object' THEN b ELSE '{}'::jsonb END;
 cap numeric:=extract(epoch from now())*1000+300000;
 xr numeric:=CASE WHEN COALESCE(x->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (x->>'resetUpdatedAt')::numeric<=cap THEN (x->>'resetUpdatedAt')::numeric ELSE 0 END;
 yr numeric:=CASE WHEN COALESCE(y->>'resetUpdatedAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (y->>'resetUpdatedAt')::numeric<=cap THEN (y->>'resetUpdatedAt')::numeric ELSE 0 END;
 xt numeric:=CASE WHEN COALESCE(x->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (x->>'resetAt')::numeric<=cap THEN (x->>'resetAt')::numeric ELSE 0 END;
 yt numeric:=CASE WHEN COALESCE(y->>'resetAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (y->>'resetAt')::numeric<=cap THEN (y->>'resetAt')::numeric ELSE 0 END;
 rt numeric;rr numeric;nn jsonb;ss jsonb;
BEGIN
 rr:=GREATEST(xr,yr);rt:=CASE WHEN xr>yr THEN xt WHEN yr>xr THEN yt ELSE GREATEST(xt,yt) END;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO nn FROM(
  SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item FROM(
   SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'notes')='array' THEN x->'notes' ELSE '[]'::jsonb END)
   UNION ALL SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'notes')='array' THEN y->'notes' ELSE '[]'::jsonb END)
  ) q WHERE jsonb_typeof(item)='object' AND (rt=0 OR (CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END)>rt)
  ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),CASE WHEN COALESCE(item->>'updatedAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (item->>'updatedAt')::numeric<=cap THEN (item->>'updatedAt')::numeric ELSE 0 END DESC,item::text DESC
 ) q;
 SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'),'[]'::jsonb) INTO ss FROM(
  SELECT DISTINCT ON(COALESCE(NULLIF(item->>'id',''),md5(item::text))) item FROM(
   SELECT value item FROM jsonb_array_elements(CASE WHEN jsonb_typeof(x->'strokes')='array' THEN x->'strokes' ELSE '[]'::jsonb END)
   UNION ALL SELECT value FROM jsonb_array_elements(CASE WHEN jsonb_typeof(y->'strokes')='array' THEN y->'strokes' ELSE '[]'::jsonb END)
  ) q WHERE jsonb_typeof(item)='object' AND (rt=0 OR (CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END)>rt)
  ORDER BY COALESCE(NULLIF(item->>'id',''),md5(item::text)),CASE WHEN COALESCE(item->>'createdAt','') ~ '^[0-9]+([.][0-9]+)?$' AND (item->>'createdAt')::numeric<=cap THEN (item->>'createdAt')::numeric ELSE 0 END DESC,item::text DESC
 ) q;
 RETURN jsonb_build_object('schemaVersion',2,'notes',nn,'strokes',ss,'resetAt',rt,'resetUpdatedAt',rr,'space',CASE WHEN jsonb_typeof(y->'space')='object' THEN y->'space' WHEN jsonb_typeof(x->'space')='object' THEN x->'space' ELSE jsonb_build_object('width',0,'height',0) END);
END;
$fn$;
CREATE OR REPLACE FUNCTION public.guard_group_whiteboard_merge()
RETURNS trigger LANGUAGE plpgsql SECURITY INVOKER SET search_path=''
AS $fn$ BEGIN NEW.board_data:=public.merge_whiteboard_jsonb(OLD.board_data,NEW.board_data);RETURN NEW;END; $fn$;
DROP TRIGGER IF EXISTS group_whiteboards_merge_before_update ON public.group_whiteboards;
CREATE TRIGGER group_whiteboards_merge_before_update BEFORE UPDATE OF board_data ON public.group_whiteboards FOR EACH ROW EXECUTE FUNCTION public.guard_group_whiteboard_merge();
REVOKE ALL ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) TO authenticated;
COMMIT;
