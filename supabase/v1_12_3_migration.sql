-- Study Motivate v1.12.3 migration
-- Restore the missing RPC used by push-notifications?action=subscribe.
-- Safe to run after existing push notification migrations and safe to rerun.
BEGIN;
CREATE TABLE IF NOT EXISTS public.push_subscriptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
 endpoint text NOT NULL UNIQUE,
 subscription jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS push_subscriptions_user_id_idx ON public.push_subscriptions(user_id);
ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_subscriptions FROM PUBLIC, anon, authenticated;
GRANT ALL ON public.push_subscriptions TO service_role;
CREATE OR REPLACE FUNCTION public.claim_push_subscription(p_user_id uuid,p_endpoint text,p_subscription jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_claimed boolean;
BEGIN
 IF p_user_id IS NULL OR p_endpoint IS NULL OR p_endpoint='' OR p_subscription IS NULL OR jsonb_typeof(p_subscription)<>'object' THEN RETURN false; END IF;
 INSERT INTO public.push_subscriptions(user_id,endpoint,subscription,updated_at)
 VALUES(p_user_id,p_endpoint,p_subscription,pg_catalog.now())
 ON CONFLICT(endpoint) DO UPDATE SET subscription=EXCLUDED.subscription,updated_at=pg_catalog.now()
 WHERE public.push_subscriptions.user_id=EXCLUDED.user_id
 RETURNING true INTO v_claimed;
 RETURN COALESCE(v_claimed,false);
END;
$function$;
REVOKE ALL ON FUNCTION public.claim_push_subscription(uuid,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_push_subscription(uuid,text,jsonb) TO service_role;
COMMIT;
