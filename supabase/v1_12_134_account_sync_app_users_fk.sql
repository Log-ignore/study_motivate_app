-- Study Motivate v1.12.134
-- 独自認証のユーザーIDは public.app_users に存在するため、
-- 差分同期テーブルの外部キー参照先を auth.users から統一します。
-- 既存行は削除せず、NOT VALIDで制約を追加します。
-- v1.12.125_account_data_delta_sync.sql 実行後に実行してください。

BEGIN;

DO $$
BEGIN
  IF to_regclass('public.app_users') IS NULL THEN
    RAISE EXCEPTION 'public.app_users が存在しません。先にユーザー認証テーブルを確認してください。';
  END IF;
  IF to_regclass('public.account_sync_state') IS NULL
     OR to_regclass('public.account_sync_items') IS NULL THEN
    RAISE EXCEPTION '差分同期テーブルが存在しません。先にv1.12.125のSQLを実行してください。';
  END IF;
END;
$$;

ALTER TABLE public.account_sync_state
  DROP CONSTRAINT IF EXISTS account_sync_state_user_id_fkey;
ALTER TABLE public.account_sync_state
  ADD CONSTRAINT account_sync_state_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE NOT VALID;

ALTER TABLE public.account_sync_items
  DROP CONSTRAINT IF EXISTS account_sync_items_user_id_fkey;
ALTER TABLE public.account_sync_items
  ADD CONSTRAINT account_sync_items_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES public.app_users(id) ON DELETE CASCADE NOT VALID;

COMMIT;

-- 既存行に参照先のないユーザーが残っていないか確認します。
SELECT 'account_sync_state' AS table_name, count(*) AS orphan_rows
FROM public.account_sync_state s
LEFT JOIN public.app_users u ON u.id = s.user_id
WHERE u.id IS NULL
UNION ALL
SELECT 'account_sync_items' AS table_name, count(*) AS orphan_rows
FROM public.account_sync_items i
LEFT JOIN public.app_users u ON u.id = i.user_id
WHERE u.id IS NULL;

-- orphan_rows が両方0なら、必要に応じて以下を実行して制約を検証済みにできます。
-- ALTER TABLE public.account_sync_state VALIDATE CONSTRAINT account_sync_state_user_id_fkey;
-- ALTER TABLE public.account_sync_items VALIDATE CONSTRAINT account_sync_items_user_id_fkey;
