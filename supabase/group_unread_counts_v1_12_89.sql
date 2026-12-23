-- Study Motivate v1.12.89: グループ未読件数の一括集計RPC
-- Supabase SQL Editorで全文を一度実行してください。再実行可能です。
begin;
create or replace function public.get_group_unread_counts()
returns table(group_id uuid, unread_count bigint)
language sql
stable
security definer
set search_path = ''
as $fn$
  select gm.group_id, count(m.id)::bigint as unread_count
  from public.group_members gm
  left join public.group_messages m
    on m.group_id = gm.group_id
   and m.sender_id <> auth.uid()
   and not exists (
     select 1 from public.group_message_reads r
     where r.message_id = m.id and r.user_id = auth.uid()
   )
  where auth.uid() is not null and gm.user_id = auth.uid()
  group by gm.group_id;
$fn$;
revoke all on function public.get_group_unread_counts() from public, anon;
grant execute on function public.get_group_unread_counts() to authenticated;
commit;
