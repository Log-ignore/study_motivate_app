-- Study Motivate 1.6.0: フレンド学習通知の設定・重複防止
-- Supabase SQL Editorで一度実行してください。
begin;

alter table public.profiles
  add column if not exists notify_friend_study boolean not null default false;

create table if not exists public.motivation_notification_events (
  sender_id uuid not null references public.app_users(id) on delete cascade,
  event_date date not null,
  event_type text not null check(event_type in ('friend_study_30m')),
  created_at timestamptz not null default now(),
  primary key(sender_id,event_date,event_type)
);
alter table public.motivation_notification_events enable row level security;
revoke all on public.motivation_notification_events from public,anon,authenticated;
grant all on public.motivation_notification_events to service_role;

create or replace function public.get_friend_study_notification_recipients(p_sender_id uuid)
returns table(user_id uuid,display_name text)
language sql
stable
security definer
set search_path = ''
as $fn$
  select distinct recipient.id,
    coalesce(nullif(recipient.display_name,''),recipient.username)
  from public.friend_requests fr
  join public.profiles sender on sender.id=p_sender_id and sender.share_stats=true
  join public.profiles recipient
    on recipient.id=case when fr.requester_id=p_sender_id then fr.recipient_id else fr.requester_id end
  where fr.status='accepted'
    and (fr.requester_id=p_sender_id or fr.recipient_id=p_sender_id)
    and recipient.notify_friend_study=true
    and recipient.id<>p_sender_id
    and not public.is_blocked_between(p_sender_id,recipient.id);
$fn$;
revoke all on function public.get_friend_study_notification_recipients(uuid) from public,anon,authenticated;
grant execute on function public.get_friend_study_notification_recipients(uuid) to service_role;

create or replace function public.claim_friend_study_notification(p_sender_id uuid,p_event_date date)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare claimed boolean;
begin
  if p_sender_id is null or p_event_date < ((now() at time zone 'Asia/Tokyo')::date-1)
     or p_event_date > ((now() at time zone 'Asia/Tokyo')::date) then
    raise exception 'invalid motivation notification event';
  end if;
  insert into public.motivation_notification_events(sender_id,event_date,event_type)
  values(p_sender_id,p_event_date,'friend_study_30m')
  on conflict(sender_id,event_date,event_type) do nothing
  returning true into claimed;
  return coalesce(claimed,false);
end;
$fn$;
revoke all on function public.claim_friend_study_notification(uuid,date) from public,anon,authenticated;
grant execute on function public.claim_friend_study_notification(uuid,date) to service_role;

commit;
