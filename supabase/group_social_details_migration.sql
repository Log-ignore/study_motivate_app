-- フレンド申請者・グループメンバーのプロフィール表示とグループ集計を修正する移行SQL
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

create or replace function public.get_friend_request_profiles(p_user_ids uuid[])
returns table(id uuid, username text, display_name text, share_stats boolean)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;
  if coalesce(cardinality(p_user_ids),0) > 100 then
    raise exception 'too many profile ids';
  end if;
  return query
    select p.id,p.username,p.display_name,p.share_stats
    from public.profiles p
    where p.id = any(coalesce(p_user_ids,'{}'::uuid[]))
      and not public.is_blocked_between(auth.uid(),p.id)
      and exists (
        select 1 from public.friend_requests fr
        where fr.status='pending'
          and ((fr.requester_id=auth.uid() and fr.recipient_id=p.id)
            or (fr.recipient_id=auth.uid() and fr.requester_id=p.id))
      );
end;
$fn$;

create or replace function public.get_group_member_profiles(p_group_id uuid)
returns table(id uuid, username text, display_name text, share_stats boolean, role text)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then
    raise exception 'グループ参加者のみ利用できます';
  end if;
  return query
    select p.id,p.username,p.display_name,(coalesce(gm.share_stats_override,p.share_stats) and not public.is_blocked_between(auth.uid(),p.id)),gm.role
    from public.group_members gm
    join public.profiles p on p.id=gm.user_id
    where gm.group_id=p_group_id
    order by case when gm.role='owner' then 0 else 1 end,p.username;
end;
$fn$;

create or replace function public.get_group_ranking(p_group_id uuid, p_period_days integer default 7)
returns table(user_id uuid, total_seconds bigint)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then
    raise exception 'グループ参加者のみ利用できます';
  end if;
  if p_period_days not in (0,7,30) then
    raise exception '集計期間が不正です';
  end if;
  return query
    select s.user_id, sum(s.total_seconds)::bigint
    from public.study_daily_stats s
    join public.group_members gm on gm.group_id=p_group_id and gm.user_id=s.user_id
    left join public.profiles p on p.id=s.user_id
    where (s.user_id=auth.uid() or (coalesce(gm.share_stats_override,p.share_stats)=true and not public.is_blocked_between(auth.uid(),s.user_id)))
      and (p_period_days=0 or s.study_date >= ((now() at time zone 'Asia/Tokyo')::date - (p_period_days-1)))
    group by s.user_id;
end;
$fn$;

revoke all on function public.get_friend_request_profiles(uuid[]) from public,anon;
revoke all on function public.get_group_member_profiles(uuid) from public,anon;
revoke all on function public.get_group_ranking(uuid,integer) from public,anon;
grant execute on function public.get_friend_request_profiles(uuid[]) to authenticated;
grant execute on function public.get_group_member_profiles(uuid) to authenticated;
grant execute on function public.get_group_ranking(uuid,integer) to authenticated;

commit;
