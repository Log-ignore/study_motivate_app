-- Study Motivate 1.3.7: グループチャット通知の重複送信防止
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

create table if not exists public.group_message_push_events (
  message_id uuid primary key
    references public.group_messages(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.group_message_push_events enable row level security;
revoke all on public.group_message_push_events from public, anon, authenticated;
grant all on public.group_message_push_events to service_role;

commit;
