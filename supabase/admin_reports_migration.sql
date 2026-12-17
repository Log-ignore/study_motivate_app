-- 管理者への報告機能。Supabase SQL Editorで一度実行してください。
begin;
create table if not exists public.admin_reports(
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.app_users(id) on delete restrict,
  reporter_username text not null,
  category text not null check(category in ('bug','account','safety','request','other')),
  subject text not null check(char_length(subject) between 1 and 60),
  message text not null check(char_length(message) between 10 and 2000),
  status text not null default 'open' check(status in ('open','closed')),
  created_at timestamptz not null default now()
);
create index if not exists admin_reports_created_at_idx on public.admin_reports(created_at desc);
create index if not exists admin_reports_reporter_idx on public.admin_reports(reporter_id,created_at desc);
alter table public.admin_reports enable row level security;
revoke all on public.admin_reports from anon,authenticated,public;
grant all on public.admin_reports to service_role;
commit;
