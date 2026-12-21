-- 管理者プロフィール閲覧用のサーバー専用関数
-- 管理者パスワードの再確認は username-auth Edge Function 側で必須とし、
-- この関数は service_role からのみ実行可能にします。
begin;
create or replace function public.get_admin_profile_data(p_admin_id uuid,p_user_id uuid)
returns jsonb language plpgsql stable security definer set search_path = ''
as $fn$
declare
 v_profile public.profiles%rowtype;
 v_stats_visible boolean:=false;
 v_total bigint:=0;
 v_week bigint:=0;
 v_daily jsonb:='[]'::jsonb;
 v_subjects jsonb:='{}'::jsonb;
begin
 if not exists(select 1 from public.app_users where id=p_admin_id and is_admin is true and is_disabled is false) then
  raise exception '管理者権限がありません';
 end if;
 select * into v_profile from public.profiles where id=p_user_id;
 if not found then raise exception 'プロフィールが見つかりません'; end if;
 v_stats_visible:=coalesce(v_profile.share_stats,false) and not exists(
  select 1 from public.blocks where (blocker_id=p_admin_id and blocked_id=p_user_id) or (blocker_id=p_user_id and blocked_id=p_admin_id)
 );
 if v_stats_visible then
  select coalesce(sum(total_seconds),0)::bigint into v_total from public.study_daily_stats where user_id=p_user_id;
  select coalesce(sum(total_seconds),0)::bigint into v_week from public.study_daily_stats where user_id=p_user_id and study_date>=((now() at time zone 'Asia/Tokyo')::date-6);
  select coalesce(jsonb_agg(jsonb_build_object('study_date',d.study_date,'total_seconds',d.total_seconds,'time_ranges',d.public_time_ranges) order by d.study_date),'[]'::jsonb)
  into v_daily from(
   select s.study_date,s.total_seconds,(
    select coalesce(jsonb_agg(case when jsonb_typeof(t.value)='object' then t.value-'note'-'session_id' else '{}'::jsonb end),'[]'::jsonb)
    from jsonb_array_elements(case when jsonb_typeof(s.time_ranges)='array' then s.time_ranges else '[]'::jsonb end) as t(value)
   ) as public_time_ranges
   from public.study_daily_stats s where s.user_id=p_user_id and s.study_date>=((now() at time zone 'Asia/Tokyo')::date-729)
   order by s.study_date
  ) d;
  select coalesce(jsonb_object_agg(subject_name,seconds),'{}'::jsonb) into v_subjects from(
   select e.key as subject_name,sum(e.value::bigint)::bigint as seconds
   from public.study_daily_stats s
   cross join lateral jsonb_each_text(case when jsonb_typeof(s.subject_seconds)='object' then s.subject_seconds else '{}'::jsonb end) e
   where s.user_id=p_user_id and s.study_date>=((now() at time zone 'Asia/Tokyo')::date-6)
   group by e.key
  ) x;
 end if;
 return jsonb_build_object('admin_view',true,'user_id',v_profile.id,'username',v_profile.username,'display_name',v_profile.display_name,'goal_statement',v_profile.goal_statement,'profile_comment',v_profile.profile_comment,'share_stats',v_profile.share_stats,'stats_visible',v_stats_visible,'total_seconds',v_total,'week_seconds',v_week,'daily_stats',v_daily,'subject_stats',v_subjects);
end;
$fn$;
revoke all on function public.get_admin_profile_data(uuid,uuid) from public,anon,authenticated;
grant execute on function public.get_admin_profile_data(uuid,uuid) to service_role;

-- refresh tokenの失効と新規発行を同一トランザクションで行う。
-- 途中のINSERT失敗時に旧セッションだけが失効する状態を防ぎ、
-- 同じrefresh tokenを使った並行更新は行ロックで一度だけ成功させる。
create or replace function public.rotate_username_auth_session(p_old_token_hash text,p_new_token_hash text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $fn$
declare
 v_session_id uuid;
 v_user_id uuid;
 v_is_disabled boolean;
begin
 if coalesce(p_old_token_hash,'') !~ '^[0-9a-f]{64}$' or coalesce(p_new_token_hash,'') !~ '^[0-9a-f]{64}$' or p_old_token_hash=p_new_token_hash then
  raise exception 'refresh token hash is invalid';
 end if;

 select s.id,s.user_id,u.is_disabled
 into v_session_id,v_user_id,v_is_disabled
 from public.auth_sessions s
 join public.app_users u on u.id=s.user_id
 where s.refresh_token_hash=p_old_token_hash
   and s.revoked_at is null
   and s.expires_at>now()
 for update of s;

 if not found then return false; end if;

 if v_is_disabled then
  update public.auth_sessions set revoked_at=now()
  where id=v_session_id and revoked_at is null;
  return false;
 end if;

 update public.auth_sessions set revoked_at=now()
 where id=v_session_id and revoked_at is null;
 if not found then return false; end if;

 insert into public.auth_sessions(user_id,refresh_token_hash,expires_at)
 values(v_user_id,p_new_token_hash,now()+interval '30 days');

 return true;
end;
$fn$;

revoke all on function public.rotate_username_auth_session(text,text) from public,anon,authenticated;
grant execute on function public.rotate_username_auth_session(text,text) to service_role;

commit;
