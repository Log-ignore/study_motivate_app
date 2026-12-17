-- Study Motivate 1.6.0 統合移行SQL
-- このファイルだけをSupabase SQL Editorで全文実行してください。
-- pg_cron / pg_net は事前にSupabase Dashboardで有効化してください。
-- Vaultの study_motivate_push_cron_secret と Edge Function の PUSH_CRON_SECRET は同じ値にしてください。

begin;

do $preflight$
begin
  if not exists (
    select 1 from pg_catalog.pg_extension where extname = 'pg_cron'
  ) then
    raise exception 'pg_cronが未有効です。Supabase DashboardのIntegrations -> Cronから有効化してください。';
  end if;

  if not exists (
    select 1 from pg_catalog.pg_extension where extname = 'pg_net'
  ) then
    raise exception 'pg_netが未有効です。Supabase DashboardのDatabase -> Extensionsから有効化してください。';
  end if;

  if to_regclass('vault.decrypted_secrets') is null then
    raise exception 'Vaultのdecrypted_secretsが見つかりません。Supabase Vaultを確認してください。';
  end if;

  if not exists (
    select 1
    from vault.decrypted_secrets
    where name = 'study_motivate_push_cron_secret'
      and decrypted_secret is not null
      and decrypted_secret <> ''
  ) then
    raise exception 'Vaultに study_motivate_push_cron_secret がありません。Edge FunctionのPUSH_CRON_SECRETと同じ値を登録してください。';
  end if;
end;
$preflight$;

-- Study Motivate 1.6.0 統合移行SQL
-- アナリティクス拡張、フレンド学習通知、連続記録通知の定期配信をまとめて適用します。
-- Supabase SQL Editorで全文を一度実行してください。

-- Study Motivate 1.6.0: 再訪問・継続率・離脱傾向の分析項目を追加
-- Supabase SQL Editorで全文を一度実行してください。既存の訪問記録は保持されます。
create or replace function public.get_site_analytics()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  today_j date := (now() at time zone 'Asia/Tokyo')::date;
  month_start date := date_trunc('month',(now() at time zone 'Asia/Tokyo'))::date;
  prev_start date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))-interval '1 month')::date;
  next_start date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))+interval '1 month')::date;
  prev_end date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))-interval '1 day')::date;
  compare_days integer := today_j-month_start;
  prev_compare_end date;
  visitors_now bigint; visitors_prev bigint; views_now bigint; views_prev bigint; visitors_all bigint; views_all bigint;
  regs_now bigint; regs_prev bigint; accounts bigint; enabled_accounts bigint; active_users bigint; active_users_7d bigint;
  avg_days numeric; new_visitors bigint; returning_visitors bigint; repeat_visitors bigint;
  inactive_users bigint; eligible_new_users bigint; retained_new_users bigint; daily jsonb;
begin
  prev_compare_end := least(prev_end,prev_start+compare_days);

  select count(distinct visitor_hash),coalesce(sum(visit_count),0)
    into visitors_all,views_all from public.site_visits;
  select count(distinct visitor_hash),coalesce(sum(visit_count),0)
    into visitors_now,views_now from public.site_visits
    where visit_date between month_start and today_j;
  select count(distinct visitor_hash),coalesce(sum(visit_count),0)
    into visitors_prev,views_prev from public.site_visits
    where visit_date between prev_start and prev_compare_end;

  select count(*) into regs_now from public.app_users
    where created_at >= (month_start::timestamp at time zone 'Asia/Tokyo')
      and created_at < (next_start::timestamp at time zone 'Asia/Tokyo');
  select count(*) into regs_prev from public.app_users
    where created_at >= (prev_start::timestamp at time zone 'Asia/Tokyo')
      and created_at < ((prev_compare_end+1)::timestamp at time zone 'Asia/Tokyo');

  select count(*),count(*) filter(where is_disabled=false)
    into accounts,enabled_accounts from public.app_users;

  select count(distinct v.user_id),coalesce(avg(day_count),0)
    into active_users,avg_days
    from (
      select v.user_id,count(distinct v.visit_date)::numeric as day_count
      from public.site_visits v
      join public.app_users u on u.id=v.user_id and u.is_disabled=false
      where v.user_id is not null and v.visit_date between today_j-29 and today_j
      group by v.user_id
    ) active;

  select count(distinct v.user_id) into active_users_7d
    from public.site_visits v
    join public.app_users u on u.id=v.user_id and u.is_disabled=false
    where v.user_id is not null and v.visit_date between today_j-6 and today_j;

  select count(distinct cur.visitor_hash) into returning_visitors
    from public.site_visits cur
    where cur.visit_date between month_start and today_j
      and exists(select 1 from public.site_visits old
        where old.visitor_hash=cur.visitor_hash and old.visit_date<month_start);

  new_visitors := greatest(0,visitors_now-returning_visitors);

  select count(*) into repeat_visitors from (
    select visitor_hash from public.site_visits
    where visit_date between month_start and today_j
    group by visitor_hash having count(distinct visit_date)>=2
  ) repeats;

  select count(*) into inactive_users
    from public.app_users u
    where u.is_disabled=false
      and not exists(select 1 from public.site_visits v
        where v.user_id=u.id and v.visit_date between today_j-29 and today_j);

  select count(*),count(*) filter(where exists(
      select 1 from public.site_visits v
      where v.user_id=u.id
        and v.visit_date between (u.created_at at time zone 'Asia/Tokyo')::date+1
                             and (u.created_at at time zone 'Asia/Tokyo')::date+7
    ))
    into eligible_new_users,retained_new_users
    from public.app_users u
    where u.is_disabled=false
      and (u.created_at at time zone 'Asia/Tokyo')::date between today_j-37 and today_j-7;

  select coalesce(jsonb_agg(jsonb_build_object('date',d.day,'visitors',coalesce(v.visitors,0))
      order by d.day),'[]'::jsonb)
    into daily
    from generate_series(today_j-29,today_j,interval '1 day') as d(day)
    left join (
      select visit_date,count(distinct visitor_hash)::bigint as visitors
      from public.site_visits
      where visit_date between today_j-29 and today_j
      group by visit_date
    ) v on v.visit_date=d.day::date;

  return jsonb_build_object(
    'all_time_visitors',visitors_all,
    'all_time_pageviews',views_all,
    'current_month_visitors',visitors_now,
    'previous_month_visitors',visitors_prev,
    'current_month_pageviews',views_now,
    'previous_month_pageviews',views_prev,
    'current_month_registrations',regs_now,
    'previous_month_registrations',regs_prev,
    'total_accounts',accounts,
    'enabled_accounts',enabled_accounts,
    'active_users_30d',active_users,
    'active_users_7d',active_users_7d,
    'inactive_users_30d',inactive_users,
    'activity_rate',case when enabled_accounts=0 then 0 else round(active_users::numeric/enabled_accounts*100,1) end,
    'avg_active_days_30d',round(avg_days,1),
    'new_visitors_month',new_visitors,
    'returning_visitors_month',returning_visitors,
    'repeat_visitors_month',repeat_visitors,
    'eligible_new_users_7d',eligible_new_users,
    'retained_new_users_7d',retained_new_users,
    'daily_visitors',daily,
    'comparison_period_days',compare_days+1,
    'as_of',now()
  );
end;
$fn$;

revoke all on function public.get_site_analytics() from public,anon,authenticated;
grant execute on function public.get_site_analytics() to service_role;


-- Study Motivate 1.6.0: フレンド学習通知の設定・重複防止
-- Supabase SQL Editorで一度実行してください。

-- 拡張機能の有効化はSQL内で行わず、Supabase DashboardのIntegrationsから行ってください。
-- pg_cron: Integrations -> Cron で有効化
-- pg_net: Database -> Extensions で有効化
do $preflight$
begin
  if not exists(select 1 from pg_catalog.pg_extension where extname='pg_cron') then
    raise exception 'pg_cronが未有効です。Supabase DashboardのIntegrations -> Cronから有効化してから再実行してください。';
  end if;
  if not exists(select 1 from pg_catalog.pg_extension where extname='pg_net') then
    raise exception 'pg_netが未有効です。Supabase DashboardのDatabase -> Extensionsから有効化してから再実行してください。';
  end if;
end;
$preflight$;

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


-- Study Motivate 1.6.0: 連続記録リマインドの定期配信
-- 前日に30分以上学習し、当日20:30までに30分へ達していない利用者へ通知します。
-- Supabase SQL Editorで全文を一度実行してください。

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
