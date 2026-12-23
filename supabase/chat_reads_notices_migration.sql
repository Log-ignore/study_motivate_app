-- Study Motivate 1.3.5: お知らせのリリース識別子・グループチャット既読状態
-- Supabase SQL Editorで全文を一度実行してください。再実行可能です。
begin;

alter table public.app_notices add column if not exists source_key text;
create unique index if not exists app_notices_source_key_uidx
  on public.app_notices(source_key) where source_key is not null;

create table if not exists public.group_message_reads (
  message_id uuid not null references public.group_messages(id) on delete cascade,
  user_id uuid not null references public.app_users(id) on delete cascade,
  read_at timestamptz not null default now(),
  primary key(message_id,user_id)
);
create index if not exists group_message_reads_user_idx
  on public.group_message_reads(user_id,message_id);

alter table public.group_message_reads enable row level security;
revoke all on public.group_message_reads from public,anon;
grant select,insert on public.group_message_reads to authenticated;

drop policy if exists group_message_reads_member_select on public.group_message_reads;
create policy group_message_reads_member_select
  on public.group_message_reads for select to authenticated
  using (
    exists (
      select 1 from public.group_messages m
      where m.id=message_id and public.is_group_member(auth.uid(),m.group_id)
    )
  );

drop policy if exists group_message_reads_member_insert on public.group_message_reads;
create policy group_message_reads_member_insert
  on public.group_message_reads for insert to authenticated
  with check (
    user_id=auth.uid()
    and exists (
      select 1 from public.group_messages m
      where m.id=message_id
        and m.sender_id<>auth.uid()
        and public.is_group_member(auth.uid(),m.group_id)
    )
  );

commit;
