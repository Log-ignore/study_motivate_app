-- Study Motivate 1.3.0: グループ画像・お知らせ返信・訪問分析
-- Supabase SQL Editorで全文を一度実行してください。再実行可能です。
begin;

alter table public.app_users add column if not exists is_admin boolean not null default false;
alter table public.app_users add column if not exists is_disabled boolean not null default false;
alter table public.group_members add column if not exists share_stats_override boolean;

create table if not exists public.admin_audit_logs(
 id uuid primary key default gen_random_uuid(),
 actor_user_id uuid not null references public.app_users(id) on delete restrict,
 target_user_id uuid not null references public.app_users(id) on delete restrict,
 action text not null,
 created_at timestamptz not null default now()
);
alter table public.admin_audit_logs enable row level security;
revoke all on public.admin_audit_logs from public,anon,authenticated;
grant all on public.admin_audit_logs to service_role;
alter table public.admin_audit_logs drop constraint if exists admin_audit_logs_action_check;
alter table public.admin_audit_logs add constraint admin_audit_logs_action_check
 check(action in ('password_reset','account_disabled','account_enabled','report_reply','notice_published'));

create table if not exists public.admin_reports(
 id uuid primary key default gen_random_uuid(),
 reporter_id uuid not null references public.app_users(id) on delete restrict,
 reporter_username text not null,
 category text not null check(category in ('bug','account','safety','request','other')),
 subject text not null check(char_length(subject) between 1 and 60),
 message text not null check(char_length(message) between 10 and 2000),
 status text not null default 'open' check(status in ('open','closed')),
 created_at timestamptz not null default now()
);
alter table public.admin_reports enable row level security;
revoke all on public.admin_reports from public,anon,authenticated;
grant all on public.admin_reports to service_role;

create table if not exists public.push_subscriptions(
 id uuid primary key default gen_random_uuid(),
 user_id uuid not null references public.app_users(id) on delete cascade,
 endpoint text not null unique,
 subscription jsonb not null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists push_subscriptions_user_id_idx on public.push_subscriptions(user_id);
alter table public.push_subscriptions enable row level security;
revoke all on public.push_subscriptions from public,anon,authenticated;
grant all on public.push_subscriptions to service_role;

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values('group-chat-images','group-chat-images',false,5242880,array['image/jpeg','image/png','image/webp','image/gif'])
on conflict(id) do update set public=false,file_size_limit=5242880,allowed_mime_types=excluded.allowed_mime_types;

alter table public.group_messages add column if not exists image_path text;
alter table public.group_messages alter column message drop not null;
alter table public.group_messages drop constraint if exists group_messages_message_check;
alter table public.group_messages drop constraint if exists group_messages_content_check;
alter table public.group_messages add constraint group_messages_content_check check(
  ((message is not null and char_length(message) between 1 and 2000) or image_path is not null)
  and (image_path is null or image_path like group_id::text || '/' || sender_id::text || '/%')
);
drop policy if exists group_messages_member_insert on public.group_messages;
create policy group_messages_member_insert on public.group_messages for insert to authenticated
with check(sender_id=auth.uid() and public.is_group_member(auth.uid(),group_id)
  and ((message is not null and char_length(message) between 1 and 2000) or image_path is not null)
  and (image_path is null or image_path like group_id::text || '/' || sender_id::text || '/%'));

drop policy if exists group_chat_images_member_read on storage.objects;
create policy group_chat_images_member_read on storage.objects for select to authenticated
using(case when bucket_id='group-chat-images' and split_part(name,'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  then public.is_group_member(auth.uid(),split_part(name,'/',1)::uuid) else false end);
drop policy if exists group_chat_images_member_insert on storage.objects;
create policy group_chat_images_member_insert on storage.objects for insert to authenticated
with check(case when bucket_id='group-chat-images'
  and split_part(name,'/',1) ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
  and split_part(name,'/',2)=auth.uid()::text
  and name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.](jpg|png|webp|gif)$'
  then public.is_group_member(auth.uid(),split_part(name,'/',1)::uuid) else false end);
drop policy if exists group_chat_images_owner_delete on storage.objects;
create policy group_chat_images_owner_delete on storage.objects for delete to authenticated
using(bucket_id='group-chat-images' and split_part(name,'/',2)=auth.uid()::text);

create or replace function public.claim_push_subscription(p_user_id uuid,p_endpoint text,p_subscription jsonb)
returns boolean language plpgsql security definer set search_path = '' as $fn$
declare claimed boolean;
begin
 if p_user_id is null or p_endpoint is null or char_length(p_endpoint)>2048 or p_subscription is null then raise exception 'invalid push subscription'; end if;
 insert into public.push_subscriptions(user_id,endpoint,subscription,updated_at)
 values(p_user_id,p_endpoint,p_subscription,now())
 on conflict(endpoint) do update set subscription=excluded.subscription,updated_at=now()
 where public.push_subscriptions.user_id=excluded.user_id
 returning true into claimed;
 return coalesce(claimed,false);
end;
$fn$;
revoke all on function public.claim_push_subscription(uuid,text,jsonb) from public,anon,authenticated;
grant execute on function public.claim_push_subscription(uuid,text,jsonb) to service_role;

create table if not exists public.app_notices(
 id uuid primary key default gen_random_uuid(),
 user_id uuid references public.app_users(id) on delete cascade,
 title text not null check(char_length(title) between 1 and 80),
 body text not null check(char_length(body) between 1 and 2000),
 notice_type text not null default 'announcement' check(notice_type in ('announcement','report_reply','system')),
 source_key text,
 related_report_id uuid references public.admin_reports(id) on delete set null,
 created_at timestamptz not null default now()
);
create index if not exists app_notices_created_idx on public.app_notices(created_at desc);
create unique index if not exists app_notices_source_key_uidx on public.app_notices(source_key);
create index if not exists app_notices_user_created_idx on public.app_notices(user_id,created_at desc);
alter table public.app_notices enable row level security;
revoke all on public.app_notices from public,anon,authenticated;
grant select on public.app_notices to anon,authenticated;
grant all on public.app_notices to service_role;
drop policy if exists app_notices_visible_read on public.app_notices;
create policy app_notices_visible_read on public.app_notices for select to anon,authenticated
using(user_id is null or user_id=auth.uid());

create table if not exists public.app_notice_reads(
 notice_id uuid not null references public.app_notices(id) on delete cascade,
 user_id uuid not null references public.app_users(id) on delete cascade,
 read_at timestamptz not null default now(),
 primary key(notice_id,user_id)
);
alter table public.app_notice_reads enable row level security;
revoke all on public.app_notice_reads from public,anon;
grant select,insert on public.app_notice_reads to authenticated;
grant all on public.app_notice_reads to service_role;
drop policy if exists app_notice_reads_own_select on public.app_notice_reads;
create policy app_notice_reads_own_select on public.app_notice_reads for select to authenticated using(user_id=auth.uid());
drop policy if exists app_notice_reads_own_insert on public.app_notice_reads;
create policy app_notice_reads_own_insert on public.app_notice_reads for insert to authenticated
with check(user_id=auth.uid() and exists(select 1 from public.app_notices n where n.id=notice_id and (n.user_id is null or n.user_id=auth.uid())));

alter table public.admin_reports add column if not exists admin_reply text;
alter table public.admin_reports add column if not exists replied_at timestamptz;
alter table public.admin_reports add column if not exists replied_by uuid references public.app_users(id) on delete set null;

create or replace function public.admin_reply_to_report(p_report_id uuid,p_reply text,p_actor_id uuid)
returns uuid language plpgsql security definer set search_path = '' as $fn$
declare v_report public.admin_reports%rowtype;
begin
 if p_actor_id is null or char_length(btrim(coalesce(p_reply,''))) not between 1 and 2000 then raise exception 'invalid report reply'; end if;
 select * into v_report from public.admin_reports where id=p_report_id for update;
 if not found then raise exception 'report not found'; end if;
 update public.admin_reports set admin_reply=btrim(p_reply),replied_at=now(),replied_by=p_actor_id where id=p_report_id;
 insert into public.app_notices(user_id,title,body,notice_type,related_report_id)
 values(v_report.reporter_id,'報告への返信：'||v_report.subject,btrim(p_reply),'report_reply',p_report_id);
 return v_report.reporter_id;
end;
$fn$;
revoke all on function public.admin_reply_to_report(uuid,text,uuid) from public,anon,authenticated;
grant execute on function public.admin_reply_to_report(uuid,text,uuid) to service_role;

create table if not exists public.site_visits(
 visitor_hash text not null check(visitor_hash ~ '^[0-9a-f]{64}$'),
 visit_date date not null,
 visit_count integer not null default 1 check(visit_count between 1 and 1000000),
 user_id uuid references public.app_users(id) on delete set null,
 first_seen_at timestamptz not null default now(),
 last_seen_at timestamptz not null default now(),
 primary key(visitor_hash,visit_date)
);
create index if not exists site_visits_date_idx on public.site_visits(visit_date);
create index if not exists site_visits_user_date_idx on public.site_visits(user_id,visit_date) where user_id is not null;
alter table public.site_visits enable row level security;
revoke all on public.site_visits from public,anon,authenticated;
grant all on public.site_visits to service_role;

create or replace function public.track_site_visit(p_visitor_hash text,p_visit_date date,p_user_id uuid default null)
returns void language plpgsql security definer set search_path = '' as $fn$
begin
 if p_visitor_hash !~ '^[0-9a-f]{64}$' or p_visit_date < ((now() at time zone 'Asia/Tokyo')::date-1) or p_visit_date > ((now() at time zone 'Asia/Tokyo')::date) then raise exception 'invalid visit'; end if;
 insert into public.site_visits(visitor_hash,visit_date,visit_count,user_id,first_seen_at,last_seen_at)
 values(p_visitor_hash,p_visit_date,1,p_user_id,now(),now())
 on conflict(visitor_hash,visit_date) do update set visit_count=least(1000000,site_visits.visit_count+1),user_id=coalesce(excluded.user_id,site_visits.user_id),last_seen_at=now();
end;
$fn$;
revoke all on function public.track_site_visit(text,date,uuid) from public,anon,authenticated;
grant execute on function public.track_site_visit(text,date,uuid) to service_role;

alter table public.group_members add column if not exists share_stats_override boolean;

create or replace function public.get_group_ranking(p_group_id uuid,p_period_days integer default 7)
returns table(user_id uuid,total_seconds bigint)
language plpgsql stable security definer set search_path = '' as $fn$
begin
 if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then raise exception 'グループ参加者のみ利用できます'; end if;
 if p_period_days not in (0,7,30) then raise exception '集計期間が不正です'; end if;
 return query select s.user_id,sum(s.total_seconds)::bigint
 from public.study_daily_stats s
 join public.group_members gm on gm.group_id=p_group_id and gm.user_id=s.user_id
 left join public.profiles p on p.id=s.user_id
 where (s.user_id=auth.uid() or (coalesce(gm.share_stats_override,p.share_stats)=true and not public.is_blocked_between(auth.uid(),s.user_id)))
 and (p_period_days=0 or s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-(p_period_days-1)))
 group by s.user_id;
end;
$fn$;
revoke all on function public.get_group_ranking(uuid,integer) from public,anon;
grant execute on function public.get_group_ranking(uuid,integer) to authenticated;

create or replace function public.get_site_analytics()
returns jsonb language plpgsql stable security definer set search_path = '' as $fn$
declare
 today_j date := (now() at time zone 'Asia/Tokyo')::date;
 month_start date := date_trunc('month',(now() at time zone 'Asia/Tokyo'))::date;
 prev_start date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))-interval '1 month')::date;
 next_start date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))+interval '1 month')::date;
 prev_end date := (date_trunc('month',(now() at time zone 'Asia/Tokyo'))-interval '1 day')::date;
 compare_days integer := today_j-month_start;
 prev_compare_end date;
 visitors_now bigint; visitors_prev bigint; views_now bigint; views_prev bigint; visitors_all bigint; views_all bigint;
 regs_now bigint; regs_prev bigint; accounts bigint; enabled_accounts bigint; active_users bigint; avg_days numeric;
begin
 prev_compare_end := least(prev_end,prev_start+compare_days);
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into visitors_all,views_all from public.site_visits;
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into visitors_now,views_now from public.site_visits where visit_date between month_start and today_j;
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into visitors_prev,views_prev from public.site_visits where visit_date between prev_start and prev_compare_end;
 select count(*) into regs_now from public.app_users where created_at >= (month_start::timestamp at time zone 'Asia/Tokyo') and created_at < (next_start::timestamp at time zone 'Asia/Tokyo');
 select count(*) into regs_prev from public.app_users where created_at >= (prev_start::timestamp at time zone 'Asia/Tokyo') and created_at < ((prev_compare_end+1)::timestamp at time zone 'Asia/Tokyo');
 select count(*),count(*) filter(where is_disabled=false) into accounts,enabled_accounts from public.app_users;
 select count(distinct user_id),coalesce(avg(day_count),0) into active_users,avg_days from (
   select v.user_id,count(distinct v.visit_date)::numeric as day_count from public.site_visits v join public.app_users u on u.id=v.user_id and u.is_disabled=false
   where v.user_id is not null and v.visit_date between today_j-29 and today_j group by v.user_id
 ) active;
 return jsonb_build_object('all_time_visitors',visitors_all,'all_time_pageviews',views_all,'current_month_visitors',visitors_now,'previous_month_visitors',visitors_prev,'current_month_pageviews',views_now,'previous_month_pageviews',views_prev,'current_month_registrations',regs_now,'previous_month_registrations',regs_prev,'total_accounts',accounts,'enabled_accounts',enabled_accounts,'active_users_30d',active_users,'activity_rate',case when enabled_accounts=0 then 0 else round(active_users::numeric/enabled_accounts*100,1) end,'avg_active_days_30d',round(avg_days,1),'comparison_period_days',compare_days+1,'as_of',now());
end;
$fn$;
revoke all on function public.get_site_analytics() from public,anon,authenticated;
grant execute on function public.get_site_analytics() to service_role;

commit;
