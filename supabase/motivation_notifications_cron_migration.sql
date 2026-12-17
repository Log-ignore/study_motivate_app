-- Study Motivate 1.6.0: 連続記録リマインドの定期配信
-- 前日に30分以上学習し、当日20:30までに30分へ達していない利用者へ通知します。
-- Supabase SQL Editorで全文を一度実行してください。
begin;

alter table public.profiles
  add column if not exists notify_streak_risk boolean not null default true;

alter table public.motivation_notification_events
  drop constraint if exists motivation_notification_events_event_type_check;
alter table public.motivation_notification_events
  add constraint motivation_notification_events_event_type_check
  check(event_type in ('friend_study_30m','streak_risk'));

create or replace function public.claim_motivation_notification(
  p_user_id uuid,
  p_event_date date,
  p_event_type text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare claimed boolean;
begin
  if p_user_id is null
     or p_event_type not in ('friend_study_30m','streak_risk')
     or p_event_date < ((now() at time zone 'Asia/Tokyo')::date-1)
     or p_event_date > ((now() at time zone 'Asia/Tokyo')::date) then
    raise exception 'invalid motivation notification event';
  end if;
  insert into public.motivation_notification_events(sender_id,event_date,event_type)
  values(p_user_id,p_event_date,p_event_type)
  on conflict(sender_id,event_date,event_type) do nothing
  returning true into claimed;
  return coalesce(claimed,false);
end;
$fn$;
revoke all on function public.claim_motivation_notification(uuid,date,text) from public,anon,authenticated;
grant execute on function public.claim_motivation_notification(uuid,date,text) to service_role;

-- 20:30 JST（11:30 UTC）に毎日実行。既存のPush用Vault secretを再利用します。
create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
select cron.unschedule(jobid) from cron.job where jobname='study-motivate-streak-risk';
select cron.schedule('study-motivate-streak-risk','30 11 * * *',$cron$
  select net.http_post(
    url := 'https://yibfbtfmzhmfkdmnstoi.supabase.co/functions/v1/push-notifications',
    headers := jsonb_build_object(
      'Content-Type','application/json',
      'apikey','sb_publishable_KNbMKwNW4MGcQAJHBIbkmw_2Mw6py14',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='study_motivate_push_cron_secret')
    ),
    body := '{"action":"dispatch_streak_risk"}'::jsonb
  );
$cron$);

commit;
