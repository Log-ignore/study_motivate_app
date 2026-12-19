-- v1.12.11: グループメンション通知Edge Functionのservice_role権限を全面補完
-- Supabase Dashboard > SQL Editor で一度実行。GRANTのみのため再実行可能。
-- authenticated / anon の権限およびRLSポリシーは変更しない。
GRANT USAGE ON SCHEMA public TO service_role;

-- メンション送信元、グループ参加者、プロフィール、グループ、ブロック状態、アカウント状態、Push購読の参照
GRANT SELECT ON TABLE
  public.group_messages,
  public.group_members,
  public.profiles,
  public.study_groups,
  public.blocks,
  public.app_users,
  public.push_subscriptions
TO service_role;

-- メンション対象者へのアプリ内お知らせ
GRANT INSERT ON TABLE public.app_notices TO service_role;

-- メンション通知の重複送信防止と失敗時の再試行マーカー解除
GRANT SELECT, INSERT, DELETE ON TABLE public.group_mention_push_events TO service_role;

-- 期限切れPush購読のクリーンアップ
GRANT DELETE ON TABLE public.push_subscriptions TO service_role;
