-- 管理者用アカウント管理機能の追加。Supabase SQL Editorで一度実行してください。
begin;
alter table public.app_users add column if not exists is_admin boolean not null default false;
alter table public.app_users add column if not exists is_disabled boolean not null default false;
create table if not exists public.admin_audit_logs(
  id uuid primary key default gen_random_uuid(),
  actor_user_id uuid not null references public.app_users(id) on delete restrict,
  target_user_id uuid not null references public.app_users(id) on delete restrict,
  action text not null check(action in ('password_reset','account_disabled','account_enabled')),
  created_at timestamptz not null default now()
);
create index if not exists admin_audit_logs_created_at_idx on public.admin_audit_logs(created_at desc);
create index if not exists admin_audit_logs_actor_idx on public.admin_audit_logs(actor_user_id,created_at desc);
alter table public.admin_audit_logs enable row level security;
revoke all on public.admin_audit_logs from anon,authenticated,public;
revoke all on public.app_users from anon,authenticated,public;
grant all on public.app_users,public.auth_sessions,public.admin_audit_logs to service_role;
commit;

-- 初回管理者の指定は、この移行SQLとは別にSQL Editorで実行してください。
-- 下記の username を自分の正確なユーザーIDに置き換えてください。
-- update public.app_users set is_admin=true where username='ここに自分のユーザーID';
-- 実行前に対象が1件であることを確認すること。
-- select id,username,is_admin from public.app_users where username='ここに自分のユーザーID';
