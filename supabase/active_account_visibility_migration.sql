-- v1.12.61: 停止・削除アカウントをフレンド/グループメンバー表示から除外
-- Supabase SQL Editorで一括実行してください。既存の申請・所属・投稿・学習データは削除しません。
BEGIN;

CREATE OR REPLACE FUNCTION public.get_active_social_profiles(p_user_ids uuid[])
RETURNS TABLE(id uuid, username text, display_name text, share_stats boolean)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'authentication required'; END IF;
  IF COALESCE(cardinality(p_user_ids),0)>100 THEN RAISE EXCEPTION 'too many profile ids'; END IF;
  RETURN QUERY
    SELECT p.id,p.username,p.display_name,p.share_stats
    FROM public.profiles p
    JOIN public.app_users au ON au.id=p.id AND au.is_disabled=false
    WHERE p.id=ANY(COALESCE(p_user_ids,'{}'::uuid[]))
      AND NOT public.is_blocked_between(auth.uid(),p.id)
      AND EXISTS (
        SELECT 1 FROM public.friend_requests fr
        WHERE fr.status IN ('accepted','pending')
          AND ((fr.requester_id=auth.uid() AND fr.recipient_id=p.id)
            OR (fr.recipient_id=auth.uid() AND fr.requester_id=p.id))
      );
END;
$fn$;
REVOKE ALL ON FUNCTION public.get_active_social_profiles(uuid[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_active_social_profiles(uuid[]) TO authenticated;

CREATE OR REPLACE FUNCTION public.get_group_member_profiles(p_group_id uuid)
RETURNS TABLE(id uuid, username text, display_name text, share_stats boolean, role text)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_group_member(auth.uid(),p_group_id) THEN
    RAISE EXCEPTION 'グループ参加者のみ利用できます';
  END IF;
  RETURN QUERY
    SELECT p.id,p.username,p.display_name,
      (COALESCE(gm.share_stats_override,p.share_stats) AND NOT public.is_blocked_between(auth.uid(),p.id)),
      gm.role::text
    FROM public.group_members gm
    JOIN public.profiles p ON p.id=gm.user_id
    JOIN public.app_users au ON au.id=gm.user_id AND au.is_disabled=false
    WHERE gm.group_id=p_group_id;
END;
$fn$;
REVOKE ALL ON FUNCTION public.get_group_member_profiles(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_group_member_profiles(uuid) TO authenticated;

COMMIT;
