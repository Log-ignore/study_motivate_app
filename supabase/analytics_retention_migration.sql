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
        and v.visit_date between (u.created_at at time zone 'Asia/Tokyo')::date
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
