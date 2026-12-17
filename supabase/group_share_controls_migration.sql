-- グループオーナーによる学習記録共有の上書き設定
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

-- NULLは本人のプロフィール設定に従う。TRUE/FALSEはグループ内だけの強制設定。
alter table public.group_members
  add column if not exists share_stats_override boolean;

-- 新規プロフィールの共有初期値をオンにする。
-- 既存ユーザーの設定は変更しない（過去にオフを選んだ可能性があるため）。
alter table public.profiles
  alter column share_stats set default true;

create or replace function public.set_group_member_share_override(
  p_group_id uuid,
  p_user_id uuid,
  p_enabled boolean
)
returns void
language plpgsql
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null then
    raise exception 'authentication required';
  end if;

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = auth.uid()
      and gm.role = 'owner'
  ) then
    raise exception 'グループオーナーのみ変更できます';
  end if;

  if not exists (
    select 1
    from public.group_members gm
    where gm.group_id = p_group_id
      and gm.user_id = p_user_id
  ) then
    raise exception '対象ユーザーはグループメンバーではありません';
  end if;

  update public.group_members
  set share_stats_override = p_enabled
  where group_id = p_group_id
    and user_id = p_user_id;
end;
$fn$;

create or replace function public.get_group_ranking(
  p_group_id uuid,
  p_period_days integer default 7
)
returns table(user_id uuid, total_seconds bigint)
language plpgsql
stable
security definer
set search_path = ''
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
    join public.group_members gm
      on gm.group_id = p_group_id
     and gm.user_id = s.user_id
    left join public.profiles p on p.id = s.user_id
    where (
      s.user_id = auth.uid()
      or (
        coalesce(gm.share_stats_override,p.share_stats) = true
        and not public.is_blocked_between(auth.uid(),s.user_id)
      )
    )
    and (
      p_period_days = 0
      or s.study_date >= ((now() at time zone 'Asia/Tokyo')::date - (p_period_days-1))
    )
    group by s.user_id;
end;
$fn$;

revoke all on function public.set_group_member_share_override(uuid,uuid,boolean) from public,anon;
grant execute on function public.set_group_member_share_override(uuid,uuid,boolean) to authenticated;

revoke all on function public.get_group_ranking(uuid,integer) from public,anon;
grant execute on function public.get_group_ranking(uuid,integer) to authenticated;

commit;
