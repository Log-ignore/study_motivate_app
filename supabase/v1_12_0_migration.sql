-- Study Motivate v1.12.0 統合Supabase migration
-- グループメンション通知の配送履歴と、管理者によるアカウント完全削除を適用します。
-- Supabase Dashboard > SQL Editor で一度実行してください。再実行可能です。
-- 実行後、push-notifications と username-auth のEdge Functionを最新版へDeployしてください。
BEGIN;

-- v1.11.5 グループメンション通知の重複配送防止
ALTER TABLE public.app_notices ADD COLUMN IF NOT EXISTS source_key text;
CREATE UNIQUE INDEX IF NOT EXISTS app_notices_source_key_uidx
  ON public.app_notices(source_key) WHERE source_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS public.group_mention_push_events (
  message_id uuid NOT NULL REFERENCES public.group_messages(id) ON DELETE CASCADE,
  recipient_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
  created_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(message_id,recipient_id)
);
ALTER TABLE public.group_mention_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.group_mention_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.group_mention_push_events TO service_role;

-- v1.12.0 管理者アカウント完全削除


-- 削除済みユーザーの監査情報は残し、ユーザー行へのFKだけNULLにする。
ALTER TABLE public.admin_audit_logs
  ADD COLUMN IF NOT EXISTS target_username text;
ALTER TABLE public.admin_audit_logs
  ALTER COLUMN target_user_id DROP NOT NULL;
ALTER TABLE public.admin_audit_logs
  DROP CONSTRAINT IF EXISTS admin_audit_logs_target_user_id_fkey;
ALTER TABLE public.admin_audit_logs
  ADD CONSTRAINT admin_audit_logs_target_user_id_fkey
  FOREIGN KEY(target_user_id) REFERENCES public.app_users(id) ON DELETE SET NULL;

ALTER TABLE public.admin_audit_logs
  DROP CONSTRAINT IF EXISTS admin_audit_logs_action_check;
ALTER TABLE public.admin_audit_logs
  ADD CONSTRAINT admin_audit_logs_action_check
  CHECK(action IN ('password_reset','account_disabled','account_enabled','report_reply','notice_published','account_deleted'));

-- SECURITY DEFINER関数はservice_roleのみ実行可能。
-- Edge Function側で管理者の再認証と削除対象の検証を行う。
-- グループ作成者の削除前に、有効な残存メンバーへオーナーを移譲する。
CREATE OR REPLACE FUNCTION public.admin_delete_app_user(
  p_actor_id uuid,
  p_target_id uuid
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_target_username text;
  v_target_is_admin boolean;
  v_actor_is_admin boolean;
  v_group record;
  v_successor uuid;
  v_chat_group_ids uuid[] := ARRAY[]::uuid[];
BEGIN
  IF p_actor_id IS NULL OR p_target_id IS NULL OR p_actor_id=p_target_id THEN
    RAISE EXCEPTION '削除対象または管理者IDが不正です';
  END IF;

  SELECT is_admin INTO v_actor_is_admin
  FROM public.app_users
  WHERE id=p_actor_id AND is_disabled=false
  FOR UPDATE;
  IF NOT FOUND OR v_actor_is_admin IS DISTINCT FROM true THEN
    RAISE EXCEPTION '有効な管理者アカウントが必要です';
  END IF;

  SELECT username,is_admin INTO v_target_username,v_target_is_admin
  FROM public.app_users
  WHERE id=p_target_id
  FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION '削除対象アカウントが見つかりません'; END IF;
  IF v_target_is_admin THEN RAISE EXCEPTION '管理者アカウントは削除できません'; END IF;

  FOR v_group IN
    SELECT id FROM public.study_groups WHERE created_by=p_target_id FOR UPDATE
  LOOP
    SELECT gm.user_id INTO v_successor
    FROM public.group_members gm
    JOIN public.app_users u ON u.id=gm.user_id
    WHERE gm.group_id=v_group.id
      AND gm.user_id<>p_target_id
      AND u.is_disabled=false
    ORDER BY gm.joined_at ASC,gm.user_id ASC
    LIMIT 1
    FOR UPDATE OF gm,u;

    IF v_successor IS NOT NULL THEN
      UPDATE public.group_members
      SET role='member'
      WHERE group_id=v_group.id AND user_id=p_target_id;
      UPDATE public.group_members
      SET role='owner'
      WHERE group_id=v_group.id AND user_id=v_successor;
      UPDATE public.study_groups
      SET created_by=v_successor
      WHERE id=v_group.id;
    END IF;
    v_successor:=NULL;
  END LOOP;

  -- 過去に参加していたグループの画像もEdge Functionから削除できるようIDを返す。
  SELECT COALESCE(array_agg(DISTINCT group_id),ARRAY[]::uuid[])
  INTO v_chat_group_ids
  FROM public.group_messages
  WHERE sender_id=p_target_id;

  -- RESTRICT FKを持つユーザー報告・チャット投稿を先に削除。
  DELETE FROM public.admin_reports WHERE reporter_id=p_target_id;
  DELETE FROM public.group_messages WHERE sender_id=p_target_id;

  INSERT INTO public.admin_audit_logs(actor_user_id,target_user_id,target_username,action)
  VALUES(p_actor_id,p_target_id,v_target_username,'account_deleted');

  DELETE FROM public.app_users WHERE id=p_target_id;
  IF NOT FOUND THEN RAISE EXCEPTION 'アカウント削除に失敗しました'; END IF;

  RETURN jsonb_build_object(
    'ok',true,
    'username',v_target_username,
    'group_ids',to_jsonb(v_chat_group_ids)
  );
END;
$fn$;

REVOKE ALL ON FUNCTION public.admin_delete_app_user(uuid,uuid)
  FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_delete_app_user(uuid,uuid)
  TO service_role;

COMMIT;
