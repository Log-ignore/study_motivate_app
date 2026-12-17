-- Study Motivate: 全体お知らせを一般ユーザーにも表示するための権限修正
-- 既存のユーザー別お知らせ・既読機能のポリシーは変更しません。

DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'app_notices'
      AND policyname = 'app_notices_select_global_and_own'
  ) THEN
    CREATE POLICY app_notices_select_global_and_own
      ON public.app_notices
      FOR SELECT
      TO authenticated
      USING (user_id IS NULL OR user_id = (SELECT auth.uid()));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'app_notices'
      AND policyname = 'app_notices_select_global_anon'
  ) THEN
    CREATE POLICY app_notices_select_global_anon
      ON public.app_notices
      FOR SELECT
      TO anon
      USING (user_id IS NULL);
  END IF;
END
$migration$;

GRANT SELECT ON TABLE public.app_notices TO authenticated, anon;
