-- v1.12.18: グループ強制共有では集計値のみ公開し、学習時間帯は本人が共有を許可した場合だけ公開する。
BEGIN;
DO $preflight$
BEGIN
 IF to_regprocedure('public.sanitize_shared_time_ranges(jsonb)') IS NULL THEN
  RAISE EXCEPTION '先にsupabase/security_stability_hardening_migration.sqlを実行してください。';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='study_daily_stats' AND column_name='time_ranges') THEN
  RAISE EXCEPTION 'study_daily_stats.time_rangesがありません。先にsecurity_stability_hardening_migration.sqlを実行してください。';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='profiles' AND column_name='share_stats') THEN
  RAISE EXCEPTION 'profiles.share_statsがありません。先に初期構築SQLを実行してください。';
 END IF;
 IF NOT EXISTS(SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='group_members' AND column_name='share_stats_override') THEN
  RAISE EXCEPTION 'group_members.share_stats_overrideがありません。先にsupabase/group_share_controls_migration.sqlを実行してください。';
 END IF;
END;
$preflight$;
create or replace function public.get_public_profile(p_user_id uuid,p_group_id uuid default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $fn$
declare
  v_profile public.profiles%rowtype;
  v_visible boolean;
  v_total bigint := 0;
  v_week bigint := 0;
  v_daily jsonb := '[]'::jsonb;
  v_subjects jsonb := '{}'::jsonb;
  v_stats_visible boolean := false;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into v_profile from public.profiles where id=p_user_id;
  if not found then raise exception 'プロフィールが見つかりません'; end if;

  v_visible := p_user_id=auth.uid()
    or (
      not public.is_blocked_between(auth.uid(),p_user_id)
      and (
        exists (
          select 1 from public.friend_requests fr
          where fr.status in ('accepted','pending')
            and ((fr.requester_id=auth.uid() and fr.recipient_id=p_user_id)
              or (fr.recipient_id=auth.uid() and fr.requester_id=p_user_id))
        )
        or exists (
          select 1 from public.group_members a
          join public.group_members b on b.group_id=a.group_id
          where a.user_id=auth.uid() and b.user_id=p_user_id
        )
      )
    );
  if not v_visible then raise exception 'このプロフィールを閲覧する権限がありません'; end if;

  if p_user_id=auth.uid() then
    v_stats_visible := true;
  elsif p_group_id is not null then
    if not public.is_group_member(auth.uid(),p_group_id) then
      raise exception 'グループ参加者のみ利用できます';
    end if;
    select (coalesce(gm.share_stats_override,v_profile.share_stats)
      and not public.is_blocked_between(auth.uid(),p_user_id)) into v_stats_visible
    from public.group_members gm
    where gm.group_id=p_group_id and gm.user_id=p_user_id;
    if not found then raise exception '対象ユーザーはこのグループのメンバーではありません'; end if;
  else
    v_stats_visible := coalesce(v_profile.share_stats,false) and not public.is_blocked_between(auth.uid(),p_user_id);
  end if;

  if v_stats_visible then
    select coalesce(sum(total_seconds),0)::bigint into v_total
    from public.study_daily_stats where user_id=p_user_id;

    select coalesce(sum(total_seconds),0)::bigint into v_week
    from public.study_daily_stats
    where user_id=p_user_id
      and study_date >= ((now() at time zone 'Asia/Tokyo')::date-6);

    select coalesce(jsonb_agg(jsonb_build_object(
      'study_date',d.study_date,
      'total_seconds',d.total_seconds,
      'time_ranges',CASE WHEN v_profile.share_stats THEN d.public_time_ranges ELSE '[]'::jsonb END
    ) order by d.study_date), '[]'::jsonb)
    into v_daily
    from (
      select s.study_date,s.total_seconds,
        public.sanitize_shared_time_ranges(s.time_ranges) as public_time_ranges
      from public.study_daily_stats s
      where s.user_id=p_user_id
        and s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-729)
      order by s.study_date
    ) d;

    select coalesce(jsonb_object_agg(subject_name,seconds),'{}'::jsonb)
    into v_subjects
    from (
      select e.key as subject_name,sum((e.value)::bigint)::bigint as seconds
      from public.study_daily_stats s
      cross join lateral jsonb_each_text(s.subject_seconds) e
      where s.user_id=p_user_id
        and s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-6)
      group by e.key
    ) x;
  end if;

  return jsonb_build_object(
    'user_id',v_profile.id,
    'username',v_profile.username,
    'display_name',v_profile.display_name,
    'share_stats',v_profile.share_stats,
    'stats_visible',v_stats_visible,
    'total_seconds',v_total,
    'week_seconds',v_week,
    'daily_stats',v_daily,
    'subject_stats',v_subjects
  );
end;
$fn$;
REVOKE ALL ON FUNCTION public.get_public_profile(uuid,uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.get_public_profile(uuid,uuid) TO authenticated;
COMMIT;
