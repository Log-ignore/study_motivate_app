-- Study Motivate 1.3.0: グループ画像・お知らせ返信・訪問分析
-- Supabase SQL Editorで全文を一度実行してください。再実行可能です。
begin;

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
using(case when bucket_id='group-chat-images' and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  then public.is_group_member(auth.uid(),split_part(name,'/',1)::uuid) else false end);
drop policy if exists group_chat_images_member_insert on storage.objects;
create policy group_chat_images_member_insert on storage.objects for insert to authenticated
with check(case when bucket_id='group-chat-images'
  and split_part(name,'/',1) ~* '^[0-9a-f-]{36}$'
  and split_part(name,'/',2)=auth.uid()::text
  and name ~* '^[0-9a-f-]{36}/[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|png|webp|gif)$'
  then public.is_group_member(auth.uid(),split_part(name,'/',1)::uuid) else false end);
drop policy if exists group_chat_images_owner_delete on storage.objects;
create policy group_chat_images_owner_delete on storage.objects for delete to authenticated
using(bucket_id='group-chat-images' and split_part(name,'/',2)=auth.uid()::text);

create table if not exists public.app_notices(
 id uuid primary key default gen_random_uuid(),
 user_id uuid references public.app_users(id) on delete cascade,
 title text not null check(char_length(title) between 1 and 80),
 body text not null check(char_length(body) between 1 and 2000),
 notice_type text not null default 'announcement' check(notice_type in ('announcement','report_reply','system')),
 related_report_id uuid references public.admin_reports(id) on delete set null,
 created_at timestamptz not null default now()
);
create index if not exists app_notices_created_idx on public.app_notices(created_at desc);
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
 visitors_now bigint; visitors_prev bigint; views_now bigint; views_prev bigint;
 regs_now bigint; regs_prev bigint; accounts bigint; active_users bigint; avg_days numeric;
begin
 prev_compare_end := least(prev_end,prev_start+compare_days);
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into visitors_now,views_now from public.site_visits where visit_date between month_start and today_j;
 select count(distinct visitor_hash),coalesce(sum(visit_count),0) into visitors_prev,views_prev from public.site_visits where visit_date between prev_start and prev_compare_end;
 select count(*) into regs_now from public.app_users where created_at >= month_start::timestamptz and created_at < next_start::timestamptz;
 select count(*) into regs_prev from public.app_users where created_at >= prev_start::timestamptz and created_at < (prev_compare_end+1)::timestamptz;
 select count(*) into accounts from public.app_users;
 select count(distinct user_id),coalesce(avg(day_count),0) into active_users,avg_days from (
   select user_id,count(distinct visit_date)::numeric as day_count from public.site_visits
   where user_id is not null and visit_date between today_j-29 and today_j group by user_id
 ) active;
 return jsonb_build_object('current_month_visitors',visitors_now,'previous_month_visitors',visitors_prev,'current_month_pageviews',views_now,'previous_month_pageviews',views_prev,'current_month_registrations',regs_now,'previous_month_registrations',regs_prev,'total_accounts',accounts,'active_users_30d',active_users,'activity_rate',case when accounts=0 then 0 else round(active_users::numeric/accounts*100,1) end,'avg_active_days_30d',round(avg_days,1),'comparison_period_days',compare_days+1,'as_of',now());
end;
$fn$;
revoke all on function public.get_site_analytics() from public,anon,authenticated;
grant execute on function public.get_site_analytics() to service_role;

commit;
