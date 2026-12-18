-- 通知予約・グループホワイトボード
-- Supabase SQL Editorで全文を一度実行してください。
begin;

create table if not exists public.scheduled_push_notifications (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references public.app_users(id) on delete restrict,
  title text not null check(char_length(title) between 1 and 60),
  body text not null check(char_length(body) between 1 and 300),
  url text not null default './' check(url in ('./','/')),
  scheduled_at timestamptz not null,
  status text not null default 'scheduled' check(status in ('scheduled','sending','sent','failed','cancelled')),
  attempts integer not null default 0 check(attempts between 0 and 10),
  next_attempt_at timestamptz,
  last_error text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  sent_at timestamptz
);
create index if not exists scheduled_push_due_idx on public.scheduled_push_notifications(status,coalesce(next_attempt_at,scheduled_at));
alter table public.scheduled_push_notifications enable row level security;
revoke all on public.scheduled_push_notifications from public,anon,authenticated;
grant all on public.scheduled_push_notifications to service_role;

create table if not exists public.scheduled_push_deliveries (
 scheduled_push_id uuid not null references public.scheduled_push_notifications(id) on delete cascade,
 endpoint text not null,
 status text not null check(status in ('sent','failed','expired')),
 attempts integer not null default 0 check(attempts>=0),
 last_error text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 primary key(scheduled_push_id,endpoint)
);
create index if not exists scheduled_push_deliveries_status_idx on public.scheduled_push_deliveries(scheduled_push_id,status);
alter table public.scheduled_push_deliveries enable row level security;
revoke all on public.scheduled_push_deliveries from public,anon,authenticated;
grant all on public.scheduled_push_deliveries to service_role;

create or replace function public.claim_due_scheduled_push_notifications()
returns setof public.scheduled_push_notifications
language sql security definer set search_path = ''
as $fn$
  update public.scheduled_push_notifications
  set status='failed',last_error='送信処理がタイムアウトしました',updated_at=now()
  where status='sending' and updated_at<now()-interval '10 minutes' and attempts>=3;
  with due as (
    select id from public.scheduled_push_notifications
    where (status='scheduled' and coalesce(next_attempt_at,scheduled_at)<=now())
       or (status='sending' and updated_at<now()-interval '10 minutes' and attempts<3)
    order by coalesce(next_attempt_at,scheduled_at)
    for update skip locked limit 50
  )
  update public.scheduled_push_notifications s
  set status='sending',attempts=s.attempts+1,updated_at=now(),next_attempt_at=null
  from due where s.id=due.id returning s.*;
$fn$;
revoke all on function public.claim_due_scheduled_push_notifications() from public,anon,authenticated;
grant execute on function public.claim_due_scheduled_push_notifications() to service_role;

create or replace function public.complete_scheduled_push_notification(p_id uuid,p_success boolean,p_error text default null)
returns void language plpgsql security definer set search_path = ''
as $fn$
begin
  update public.scheduled_push_notifications
  set status=case when p_success then 'sent' when attempts>=3 then 'failed' else 'scheduled' end,
      sent_at=case when p_success then now() else sent_at end,
      next_attempt_at=case when not p_success and attempts<3 then now()+interval '5 minutes' else null end,
      last_error=case when p_success then null else left(coalesce(p_error,'送信に失敗しました'),500) end,
      updated_at=now()
  where id=p_id and status='sending';
end;
$fn$;
revoke all on function public.complete_scheduled_push_notification(uuid,boolean,text) from public,anon,authenticated;
grant execute on function public.complete_scheduled_push_notification(uuid,boolean,text) to service_role;

create table if not exists public.group_whiteboards (
  group_id uuid primary key references public.study_groups(id) on delete cascade,
  board_data jsonb not null default '{"notes":[],"strokes":[]}'::jsonb,
  updated_by uuid references public.app_users(id) on delete set null,
  updated_at timestamptz not null default now(),
  check(jsonb_typeof(board_data)='object'),
  check(pg_column_size(board_data)<=500000)
);
alter table public.group_whiteboards enable row level security;
revoke all on public.group_whiteboards from public,anon;
grant select,insert,update on public.group_whiteboards to authenticated;
drop policy if exists group_whiteboards_member_read on public.group_whiteboards;
create policy group_whiteboards_member_read on public.group_whiteboards for select to authenticated using(public.is_group_member(auth.uid(),group_id));
drop policy if exists group_whiteboards_member_insert on public.group_whiteboards;
create policy group_whiteboards_member_insert on public.group_whiteboards for insert to authenticated with check(public.is_group_member(auth.uid(),group_id) and updated_by=auth.uid());
drop policy if exists group_whiteboards_member_update on public.group_whiteboards;
create policy group_whiteboards_member_update on public.group_whiteboards for update to authenticated using(public.is_group_member(auth.uid(),group_id)) with check(public.is_group_member(auth.uid(),group_id) and updated_by=auth.uid());
create or replace function public.touch_group_whiteboard_updated_at()
returns trigger language plpgsql set search_path = ''
as $fn$ begin new.updated_at=now(); return new; end; $fn$;
drop trigger if exists group_whiteboards_touch_updated_at on public.group_whiteboards;
create trigger group_whiteboards_touch_updated_at before update on public.group_whiteboards
for each row execute function public.touch_group_whiteboard_updated_at();


create extension if not exists supabase_vault with schema vault;
create extension if not exists pg_cron with schema pg_catalog;
grant usage on schema cron to postgres;
grant all privileges on all tables in schema cron to postgres;
create extension if not exists pg_net with schema extensions;
do $$
begin
  if not exists(select 1 from vault.secrets where name='study_motivate_push_cron_secret') then
    perform vault.create_secret(replace(gen_random_uuid()::text,'-','') || replace(gen_random_uuid()::text,'-',''),'study_motivate_push_cron_secret','Authenticates scheduled Study Motivate push dispatch');
  end if;
end $$;

select cron.unschedule(jobid) from cron.job where jobname='study-motivate-push-dispatch';
select cron.schedule('study-motivate-push-dispatch','* * * * *',$cron$
  select net.http_post(
    url := 'https://yibfbtfmzhmfkdmnstoi.supabase.co/functions/v1/push-notifications',
    headers := jsonb_build_object(
      'Content-Type','application/json',
      'apikey','sb_publishable_KNbMKwNW4MGcQAJHBIbkmw_2Mw6py14',
      'x-cron-secret',(select decrypted_secret from vault.decrypted_secrets where name='study_motivate_push_cron_secret')
    ),
    body := '{"action":"dispatch_scheduled"}'::jsonb
  );
$cron$);
commit;

-- 結果に表示された値をSupabase Edge Function Secret PUSH_CRON_SECRETへ登録します。
select decrypted_secret as push_cron_secret from vault.decrypted_secrets where name='study_motivate_push_cron_secret';
