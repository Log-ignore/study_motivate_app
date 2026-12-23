-- v1.12.38: プロフィールの目標・ひとことコメント
-- 既存プロフィールを保持し、本人が編集できる2項目を追加します。
begin;
alter table public.profiles add column if not exists goal_statement text not null default '';
alter table public.profiles add column if not exists profile_comment text not null default '';
alter table public.profiles drop constraint if exists profiles_goal_statement_length;
alter table public.profiles add constraint profiles_goal_statement_length check(char_length(goal_statement)<=180);
alter table public.profiles drop constraint if exists profiles_profile_comment_length;
alter table public.profiles add constraint profiles_profile_comment_length check(char_length(profile_comment)<=240);
create or replace function public.get_public_profile(p_user_id uuid,p_group_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare v_profile public.profiles%rowtype;v_visible boolean;v_total bigint:=0;v_week bigint:=0;v_daily jsonb:='[]'::jsonb;v_subjects jsonb:='{}'::jsonb;v_stats_visible boolean:=false;
begin
 if auth.uid() is null then raise exception 'authentication required';end if;
 select * into v_profile from public.profiles where id=p_user_id;
 if not found then raise exception 'プロフィールが見つかりません';end if;
 v_visible:=p_user_id=auth.uid() or (not public.is_blocked_between(auth.uid(),p_user_id) and (
  exists(select 1 from public.friend_requests fr where fr.status in('accepted','pending') and ((fr.requester_id=auth.uid() and fr.recipient_id=p_user_id) or (fr.recipient_id=auth.uid() and fr.requester_id=p_user_id)))
  or exists(select 1 from public.group_members a join public.group_members b on b.group_id=a.group_id where a.user_id=auth.uid() and b.user_id=p_user_id)));
 if not v_visible then raise exception 'このプロフィールを閲覧する権限がありません';end if;
 if p_user_id=auth.uid() then v_stats_visible:=true;
 elsif p_group_id is not null then
  if not public.is_group_member(auth.uid(),p_group_id) then raise exception 'グループ参加者のみ利用できます';end if;
  select(coalesce(gm.share_stats_override,v_profile.share_stats) and not public.is_blocked_between(auth.uid(),p_user_id)) into v_stats_visible from public.group_members gm where gm.group_id=p_group_id and gm.user_id=p_user_id;
  if not found then raise exception '対象ユーザーはこのグループのメンバーではありません';end if;
 else v_stats_visible:=coalesce(v_profile.share_stats,false) and not public.is_blocked_between(auth.uid(),p_user_id);end if;
 if v_stats_visible then
  select coalesce(sum(total_seconds),0)::bigint into v_total from public.study_daily_stats where user_id=p_user_id;
  select coalesce(sum(total_seconds),0)::bigint into v_week from public.study_daily_stats where user_id=p_user_id and study_date>=((now() at time zone 'Asia/Tokyo')::date-6);
  select coalesce(jsonb_agg(jsonb_build_object('study_date',d.study_date,'total_seconds',d.total_seconds,'time_ranges',case when v_profile.share_stats then d.public_time_ranges else '[]'::jsonb end) order by d.study_date),'[]'::jsonb) into v_daily from(
   select s.study_date,s.total_seconds,(select coalesce(jsonb_agg(case when jsonb_typeof(t.value)='object' then t.value-'note'-'session_id' else '{}'::jsonb end),'[]'::jsonb) from jsonb_array_elements(case when jsonb_typeof(s.time_ranges)='array' then s.time_ranges else '[]'::jsonb end)t(value)) public_time_ranges
   from public.study_daily_stats s where s.user_id=p_user_id and s.study_date>=((now() at time zone 'Asia/Tokyo')::date-729) order by s.study_date)d;
  select coalesce(jsonb_object_agg(subject_name,seconds),'{}'::jsonb) into v_subjects from(select e.key subject_name,sum(e.value::bigint)::bigint seconds from public.study_daily_stats s cross join lateral jsonb_each_text(s.subject_seconds)e where s.user_id=p_user_id and s.study_date>=((now() at time zone 'Asia/Tokyo')::date-6)group by e.key)x;
 end if;
 return jsonb_build_object('user_id',v_profile.id,'username',v_profile.username,'display_name',v_profile.display_name,'goal_statement',v_profile.goal_statement,'profile_comment',v_profile.profile_comment,'share_stats',v_profile.share_stats,'stats_visible',v_stats_visible,'total_seconds',v_total,'week_seconds',v_week,'daily_stats',v_daily,'subject_stats',v_subjects);
end;$fn$;
revoke all on function public.get_public_profile(uuid,uuid) from public,anon;
grant execute on function public.get_public_profile(uuid,uuid) to authenticated;
create or replace function public.get_admin_profile_data(p_admin_id uuid,p_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path=''
as $fn$
declare v_profile public.profiles%rowtype;v_stats_visible boolean:=false;v_total bigint:=0;v_week bigint:=0;v_daily jsonb:='[]'::jsonb;v_subjects jsonb:='{}'::jsonb;
begin
 if not exists(select 1 from public.app_users where id=p_admin_id and is_admin is true and is_disabled is false) then raise exception '管理者権限がありません';end if;
 select * into v_profile from public.profiles where id=p_user_id;
 if not found then raise exception 'プロフィールが見つかりません';end if;
 v_stats_visible:=coalesce(v_profile.share_stats,false) and not exists(select 1 from public.blocks where(blocker_id=p_admin_id and blocked_id=p_user_id)or(blocker_id=p_user_id and blocked_id=p_admin_id));
 if v_stats_visible then
  select coalesce(sum(total_seconds),0)::bigint into v_total from public.study_daily_stats where user_id=p_user_id;
  select coalesce(sum(total_seconds),0)::bigint into v_week from public.study_daily_stats where user_id=p_user_id and study_date>=((now() at time zone 'Asia/Tokyo')::date-6);
  select coalesce(jsonb_agg(jsonb_build_object('study_date',d.study_date,'total_seconds',d.total_seconds,'time_ranges',d.public_time_ranges)order by d.study_date),'[]'::jsonb)into v_daily from(
   select s.study_date,s.total_seconds,(select coalesce(jsonb_agg(case when jsonb_typeof(t.value)='object'then t.value-'note'-'session_id'else'{}'::jsonb end),'[]'::jsonb)from jsonb_array_elements(case when jsonb_typeof(s.time_ranges)='array'then s.time_ranges else'[]'::jsonb end)t(value))public_time_ranges
   from public.study_daily_stats s where s.user_id=p_user_id and s.study_date>=((now()at time zone 'Asia/Tokyo')::date-729)order by s.study_date)d;
  select coalesce(jsonb_object_agg(subject_name,seconds),'{}'::jsonb)into v_subjects from(select e.key subject_name,sum(e.value::bigint)::bigint seconds from public.study_daily_stats s cross join lateral jsonb_each_text(case when jsonb_typeof(s.subject_seconds)='object'then s.subject_seconds else'{}'::jsonb end)e where s.user_id=p_user_id and s.study_date>=((now()at time zone 'Asia/Tokyo')::date-6)group by e.key)x;
 end if;
 return jsonb_build_object('admin_view',true,'user_id',v_profile.id,'username',v_profile.username,'display_name',v_profile.display_name,'goal_statement',v_profile.goal_statement,'profile_comment',v_profile.profile_comment,'share_stats',v_profile.share_stats,'stats_visible',v_stats_visible,'total_seconds',v_total,'week_seconds',v_week,'daily_stats',v_daily,'subject_stats',v_subjects);
end;$fn$;
revoke all on function public.get_admin_profile_data(uuid,uuid) from public,anon,authenticated;
grant execute on function public.get_admin_profile_data(uuid,uuid) to service_role;
commit;
