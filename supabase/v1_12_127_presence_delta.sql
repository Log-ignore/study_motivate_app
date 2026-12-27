-- Study Motivate v1.12.127: 10-minute presence heartbeat and delta-only status responses
-- Run in Supabase SQL Editor after the existing presence migrations.

CREATE OR REPLACE FUNCTION public.get_visible_user_presence(p_user_ids uuid[])
RETURNS TABLE(user_id uuid, is_online boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  SELECT p.user_id, (p.last_seen_at >= now() - interval '720 seconds') AS is_online
  FROM public.user_presence p
  JOIN public.app_users target_user ON target_user.id = p.user_id AND target_user.is_disabled IS FALSE
  WHERE p.user_id = ANY(COALESCE(p_user_ids, '{}'::uuid[]))
    AND cardinality(COALESCE(p_user_ids, '{}'::uuid[])) <= 500
    AND EXISTS (SELECT 1 FROM public.app_users caller WHERE caller.id = auth.uid() AND caller.is_disabled IS FALSE)
    AND (
      p.user_id = auth.uid()
      OR EXISTS (SELECT 1 FROM public.app_users admin_user WHERE admin_user.id = auth.uid() AND admin_user.is_admin IS TRUE AND admin_user.is_disabled IS FALSE)
      OR (
        NOT public.is_blocked_between(auth.uid(), p.user_id)
        AND (
          EXISTS (SELECT 1 FROM public.friend_requests f WHERE f.status='accepted' AND ((f.requester_id=auth.uid() AND f.recipient_id=p.user_id) OR (f.recipient_id=auth.uid() AND f.requester_id=p.user_id)))
          OR EXISTS (SELECT 1 FROM public.group_members mine JOIN public.group_members other ON other.group_id=mine.group_id WHERE mine.user_id=auth.uid() AND other.user_id=p.user_id)
        )
      )
    );
$function$;

-- 初回はオンラインの利用者だけを返し、2回目以降は前回との差分だけを返す。
CREATE OR REPLACE FUNCTION public.get_visible_user_presence_changes(p_user_ids uuid[], p_known_online_ids uuid[])
RETURNS TABLE(user_id uuid, is_online boolean)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
  WITH requested AS (
    SELECT DISTINCT ids.user_id
    FROM unnest(COALESCE(p_user_ids, '{}'::uuid[])) AS ids(user_id)
    WHERE cardinality(COALESCE(p_user_ids, '{}'::uuid[])) <= 500
      AND cardinality(COALESCE(p_known_online_ids, '{}'::uuid[])) <= 500
  ),
  visible AS (
    SELECT r.user_id,
      (p.user_id IS NOT NULL AND p.last_seen_at >= now() - interval '720 seconds') AS is_online
    FROM requested r
    JOIN public.app_users target_user ON target_user.id = r.user_id AND target_user.is_disabled IS FALSE
    LEFT JOIN public.user_presence p ON p.user_id = r.user_id
    WHERE EXISTS (SELECT 1 FROM public.app_users caller WHERE caller.id = auth.uid() AND caller.is_disabled IS FALSE)
      AND (
        r.user_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.app_users admin_user WHERE admin_user.id = auth.uid() AND admin_user.is_admin IS TRUE AND admin_user.is_disabled IS FALSE)
        OR (
          NOT public.is_blocked_between(auth.uid(), r.user_id)
          AND (
            EXISTS (SELECT 1 FROM public.friend_requests f WHERE f.status='accepted' AND ((f.requester_id=auth.uid() AND f.recipient_id=r.user_id) OR (f.recipient_id=auth.uid() AND f.requester_id=r.user_id)))
            OR EXISTS (SELECT 1 FROM public.group_members mine JOIN public.group_members other ON other.group_id=mine.group_id WHERE mine.user_id=auth.uid() AND other.user_id=r.user_id)
          )
        )
      )
  )
  SELECT v.user_id, v.is_online
  FROM visible v
  WHERE v.is_online IS DISTINCT FROM (v.user_id = ANY(COALESCE(p_known_online_ids, '{}'::uuid[])));
$function$;

REVOKE ALL ON FUNCTION public.get_visible_user_presence_changes(uuid[], uuid[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_visible_user_presence_changes(uuid[], uuid[]) TO authenticated;
