-- Study Motivate 1.4.4: グループチャットPush通知の失敗再試行
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

alter table public.group_message_push_events
  add column if not exists status text not null default 'sent'
    check (status in ('sending','sent','failed')),
  add column if not exists attempts integer not null default 1
    check (attempts between 0 and 3),
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists last_error text;

create or replace function public.claim_group_message_push_event(p_message_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  claimed_id uuid;
begin
  insert into public.group_message_push_events(message_id,status,attempts,updated_at,last_error)
  values(p_message_id,'sending',1,now(),null)
  on conflict(message_id) do update
    set status='sending',
        attempts=public.group_message_push_events.attempts+1,
        updated_at=now(),
        last_error=null
    where public.group_message_push_events.status='failed'
      and public.group_message_push_events.attempts<3
  returning message_id into claimed_id;
  return claimed_id is not null;
end;
$$;

create or replace function public.complete_group_message_push_event(
  p_message_id uuid,
  p_success boolean,
  p_error text default null
)
returns void
language sql
security definer
set search_path = ''
as $$
  update public.group_message_push_events
  set status=case when p_success then 'sent'
                  when attempts>=3 then 'sent'
                  else 'failed' end,
      last_error=case when p_success then null else left(coalesce(p_error,'Push送信失敗'),500) end,
      updated_at=now()
  where message_id=p_message_id and status='sending';
$$;

revoke all on function public.claim_group_message_push_event(uuid) from public,anon,authenticated;
revoke all on function public.complete_group_message_push_event(uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.claim_group_message_push_event(uuid) to service_role;
grant execute on function public.complete_group_message_push_event(uuid,boolean,text) to service_role;

commit;
