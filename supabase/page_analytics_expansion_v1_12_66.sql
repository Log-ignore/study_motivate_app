-- Study Motivate v1.12.66 ページアナリティクス拡張
-- Supabase SQL Editorで全文を一度実行してください。
-- 既存の訪問記録・アカウント情報は変更・削除せず、集計RPCのみを置き換えます。
begin;
create or replace function public.get_site_analytics()
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
declare
 t date := (now() at time zone 'Asia/Tokyo')::date;
 ms date := date_trunc('month',(now() at time zone 'Asia/Tokyo'))::date;
 ps date := (date_trunc('month',(now() at time zone 'Asia/Tokyo')-interval '1 month'))::date;
 pe date := least((date_trunc('month',(now() at time zone 'Asia/Tokyo'))-interval '1 day')::date,ps+((now() at time zone 'Asia/Tokyo')::date-ms));
 v_all bigint; pv_all bigint; v_now bigint; pv_now bigint; v_prev bigint; pv_prev bigint;
 reg_now bigint; reg_prev bigint; ac bigint; enabled bigint; active30 bigint; active7 bigint; inactive30 bigint; avgdays numeric;
 returning_m bigint; new_m bigint; repeat_m bigint; eligible7 bigint; retained7 bigint;
 eligible1 bigint; retained1 bigint; eligible30 bigint; retained30 bigint;
 visitors30 bigint; identified30 bigint; anonymous30 bigint; avgvisits numeric; peakvisitors bigint; peakdate date;
 daily jsonb; regs_daily jsonb; hours jsonb; engagement jsonb;
begin
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into v_all,pv_all from public.site_visits;
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into v_now,pv_now from public.site_visits where visit_date between ms and t;
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into v_prev,pv_prev from public.site_visits where visit_date between ps and pe;
 select count(*) into reg_now from public.app_users where created_at >= (ms::timestamp at time zone 'Asia/Tokyo') and created_at < ((date_trunc('month',(now() at time zone 'Asia/Tokyo'))+interval '1 month')::date::timestamp at time zone 'Asia/Tokyo');
 select count(*) into reg_prev from public.app_users where created_at >= (ps::timestamp at time zone 'Asia/Tokyo') and created_at < ((pe+1)::timestamp at time zone 'Asia/Tokyo');
 select count(*),count(*) filter(where is_disabled=false) into ac,enabled from public.app_users;
 select count(*),coalesce(avg(day_count),0) into active30,avgdays from (
  select v.user_id,count(distinct v.visit_date)::numeric day_count from public.site_visits v join public.app_users u on u.id=v.user_id and u.is_disabled=false
  where v.user_id is not null and v.visit_date between t-29 and t group by v.user_id
 ) a;
 select count(distinct v.user_id) into active7 from public.site_visits v join public.app_users u on u.id=v.user_id and u.is_disabled=false where v.user_id is not null and v.visit_date between t-6 and t;
 select count(*) into inactive30 from public.app_users u where u.is_disabled=false and not exists(select 1 from public.site_visits v where v.user_id=u.id and v.visit_date between t-29 and t);
 select count(distinct cur.visitor_hash) into returning_m from public.site_visits cur where cur.visit_date between ms and t and exists(select 1 from public.site_visits old where old.visitor_hash=cur.visitor_hash and old.visit_date<ms);
 new_m:=greatest(0,v_now-returning_m);
 select count(*) into repeat_m from (select visitor_hash from public.site_visits where visit_date between ms and t group by visitor_hash having count(distinct visit_date)>=2) q;
 select count(*) filter(where exists(select 1 from public.site_visits v where v.user_id=u.id and v.visit_date=(u.created_at at time zone 'Asia/Tokyo')::date+1)),count(*) into retained1,eligible1
 from public.app_users u where u.is_disabled=false and (u.created_at at time zone 'Asia/Tokyo')::date between t-31 and t-2;
 select count(*) filter(where exists(select 1 from public.site_visits v where v.user_id=u.id and v.visit_date between (u.created_at at time zone 'Asia/Tokyo')::date+1 and (u.created_at at time zone 'Asia/Tokyo')::date+7)),count(*) into retained7,eligible7
 from public.app_users u where u.is_disabled=false and (u.created_at at time zone 'Asia/Tokyo')::date between t-37 and t-7;
 select count(*) filter(where exists(select 1 from public.site_visits v where v.user_id=u.id and v.visit_date between (u.created_at at time zone 'Asia/Tokyo')::date+1 and (u.created_at at time zone 'Asia/Tokyo')::date+30)),count(*) into retained30,eligible30
 from public.app_users u where u.is_disabled=false and (u.created_at at time zone 'Asia/Tokyo')::date between t-60 and t-30;
 select count(*),count(*) filter(where has_user),count(*) filter(where not has_user),
 coalesce((select sum(visit_count)::numeric from public.site_visits where visit_date between t-29 and t)/nullif(count(*),0),0)
 into visitors30,identified30,anonymous30,avgvisits
 from (select visitor_hash,bool_or(user_id is not null) has_user from public.site_visits where visit_date between t-29 and t group by visitor_hash) v;
 select visit_date,visitors into peakdate,peakvisitors from (select visit_date,count(distinct visitor_hash)::bigint visitors from public.site_visits where visit_date between t-29 and t group by visit_date order by visitors desc,visit_date desc limit 1) p;
 select coalesce(jsonb_agg(jsonb_build_object('date',d.day,'visitors',coalesce(v.visitors,0),'pageviews',coalesce(v.pageviews,0),'registered_visitors',coalesce(v.registered_visitors,0),'anonymous_visitors',coalesce(v.anonymous_visitors,0),'registrations',coalesce(r.registrations,0)) order by d.day),'[]'::jsonb) into daily
 from generate_series(t-29,t,interval '1 day') d(day)
 left join (select visit_date,count(distinct visitor_hash)::bigint visitors,coalesce(sum(visit_count),0)::bigint pageviews,count(distinct visitor_hash) filter(where user_id is not null)::bigint registered_visitors,count(distinct visitor_hash) filter(where user_id is null)::bigint anonymous_visitors from public.site_visits where visit_date between t-29 and t group by visit_date) v on v.visit_date=d.day::date
 left join (select (created_at at time zone 'Asia/Tokyo')::date reg_date,count(*)::bigint registrations from public.app_users where created_at >= ((t-29)::timestamp at time zone 'Asia/Tokyo') and created_at < ((t+1)::timestamp at time zone 'Asia/Tokyo') group by 1) r on r.reg_date=d.day::date;
 select coalesce(jsonb_agg(jsonb_build_object('date',d.day,'registrations',coalesce(r.registrations,0)) order by d.day),'[]'::jsonb) into regs_daily
 from generate_series(t-29,t,interval '1 day') d(day)
 left join (select (created_at at time zone 'Asia/Tokyo')::date reg_date,count(*)::bigint registrations from public.app_users where created_at >= ((t-29)::timestamp at time zone 'Asia/Tokyo') and created_at < ((t+1)::timestamp at time zone 'Asia/Tokyo') group by 1) r on r.reg_date=d.day::date;
 select coalesce(jsonb_agg(jsonb_build_object('hour',h.hour,'visitors',coalesce(v.visitors,0)) order by h.hour),'[]'::jsonb) into hours
 from generate_series(0,23) h(hour)
 left join (select extract(hour from (first_seen_at at time zone 'Asia/Tokyo'))::integer as hour_of_day,count(distinct visitor_hash)::bigint as visitors from public.site_visits where visit_date between t-29 and t group by 1) v on v.hour_of_day=h.hour;
 select coalesce(jsonb_agg(jsonb_build_object('label',b.label,'users',coalesce(c.users,0)) order by b.n),'[]'::jsonb) into engagement
 from (values(1,'1日'),(2,'2〜3日'),(3,'4〜7日'),(4,'8日以上')) b(n,label)
 left join (select case when days=1 then 1 when days between 2 and 3 then 2 when days between 4 and 7 then 3 else 4 end bucket,count(*)::bigint users from (select v.user_id,count(distinct v.visit_date)::integer days from public.site_visits v join public.app_users u on u.id=v.user_id and u.is_disabled=false where v.user_id is not null and v.visit_date between t-29 and t group by v.user_id) a group by 1) c on c.bucket=b.n;
 return jsonb_build_object(
 'all_time_visitors',v_all,'all_time_pageviews',pv_all,'current_month_visitors',v_now,'previous_month_visitors',v_prev,
 'current_month_pageviews',pv_now,'previous_month_pageviews',pv_prev,'current_month_registrations',reg_now,'previous_month_registrations',reg_prev,
 'total_accounts',ac,'enabled_accounts',enabled,'active_users_30d',active30,'active_users_7d',active7,'inactive_users_30d',inactive30,
 'activity_rate',case when enabled=0 then 0 else round(active30::numeric/enabled*100,1) end,'avg_active_days_30d',round(avgdays,1),
 'new_visitors_month',new_m,'returning_visitors_month',returning_m,'repeat_visitors_month',repeat_m,
 'eligible_new_users_7d',eligible7,'retained_new_users_7d',retained7,'eligible_new_users_1d',eligible1,'retained_new_users_1d',retained1,
 'eligible_new_users_30d',eligible30,'retained_new_users_30d',retained30,'visitors_30d',visitors30,
 'identified_visitors_30d',identified30,'anonymous_visitors_30d',anonymous30,'avg_visits_per_visitor_30d',round(avgvisits,1),
 'peak_day_visitors',coalesce(peakvisitors,0),'peak_day_date',peakdate,'daily_visitors',daily,'daily_registrations',regs_daily,
 'hourly_first_visits',hours,'active_day_distribution',engagement,'as_of',now()
 );
end;
$fn$;
revoke all on function public.get_site_analytics() from public,anon,authenticated;
grant execute on function public.get_site_analytics() to service_role;
commit;
