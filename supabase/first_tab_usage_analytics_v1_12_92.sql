-- Study Motivate v1.12.92: 最初に開いたメインタブの集計
-- Supabase SQL Editorで全文を一度実行してください。再実行可能です。
begin;
create table if not exists public.first_tab_usage(
 user_id uuid not null references public.app_users(id) on delete cascade,
 session_id uuid not null,
 tab_key text not null check(tab_key in ('study','whiteboard','materials','management','friends','groups','notices','account','admin','settings')),
 created_at timestamptz not null default now(),
 primary key(user_id,session_id)
);
create index if not exists first_tab_usage_created_idx on public.first_tab_usage(created_at desc);
create index if not exists first_tab_usage_tab_created_idx on public.first_tab_usage(tab_key,created_at desc);
alter table public.first_tab_usage enable row level security;
revoke all on public.first_tab_usage from public,anon,authenticated;
grant all on public.first_tab_usage to service_role;
create or replace function public.record_first_tab_usage(p_session_id uuid,p_tab_key text)
returns boolean language plpgsql security definer set search_path=''
as $fn$
declare v_user_id uuid := auth.uid();
begin
 if v_user_id is null or p_session_id is null then return false; end if;
 if p_tab_key is null or p_tab_key not in ('study','whiteboard','materials','management','friends','groups','notices','account','admin','settings') then raise exception 'invalid tab key'; end if;
 if not exists(select 1 from public.app_users u where u.id=v_user_id and u.is_disabled=false) then return false; end if;
 insert into public.first_tab_usage(user_id,session_id,tab_key) values(v_user_id,p_session_id,p_tab_key) on conflict(user_id,session_id) do nothing;
 return found;
end;
$fn$;
revoke all on function public.record_first_tab_usage(uuid,text) from public,anon;
grant execute on function public.record_first_tab_usage(uuid,text) to authenticated;
create or replace function public.get_first_tab_usage_analytics()
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare v_user_id uuid := auth.uid(); v_result jsonb;
begin
 if v_user_id is null or not exists(select 1 from public.app_users u where u.id=v_user_id and u.is_admin=true and u.is_disabled=false) then raise exception 'admin access required'; end if;
 select jsonb_build_object(
  'all_time',coalesce((select jsonb_agg(jsonb_build_object('tab_key',x.tab_key,'sessions',x.sessions,'users',x.users) order by x.sessions desc,x.tab_key) from (select tab_key,count(*)::bigint sessions,count(distinct user_id)::bigint users from public.first_tab_usage group by tab_key) x),'[]'::jsonb),
  'last_30_days',coalesce((select jsonb_agg(jsonb_build_object('tab_key',x.tab_key,'sessions',x.sessions,'users',x.users) order by x.sessions desc,x.tab_key) from (select tab_key,count(*)::bigint sessions,count(distinct user_id)::bigint users from public.first_tab_usage where created_at>=now()-interval '30 days' group by tab_key) x),'[]'::jsonb)
 ) into v_result;
 return v_result;
end;
$fn$;
revoke all on function public.get_first_tab_usage_analytics() from public,anon;
grant execute on function public.get_first_tab_usage_analytics() to authenticated;
commit;
