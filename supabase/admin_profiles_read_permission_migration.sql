-- username-auth Edge Function が管理者アカウント一覧用に profiles を参照するための権限付与。
-- Supabase SQL Editorで一度実行してください。
grant select on table public.profiles to service_role;
