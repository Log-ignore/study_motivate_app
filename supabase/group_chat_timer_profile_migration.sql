-- グループ内チャット・共有タイマー・ユーザープロフィール画面用
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

-- 共有設定の前段移行が未実行でも動作するように必要な列・RPCを含める。
alter table public.group_members
  add column if not exists share_stats_override boolean;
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
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id=p_group_id and gm.user_id=auth.uid() and gm.role='owner'
  ) then raise exception 'グループオーナーのみ変更できます'; end if;
  if not exists (
    select 1 from public.group_members gm
    where gm.group_id=p_group_id and gm.user_id=p_user_id
  ) then raise exception '対象ユーザーはグループメンバーではありません'; end if;
  update public.group_members set share_stats_override=p_enabled
  where group_id=p_group_id and user_id=p_user_id;
end;
$fn$;

create or replace function public.get_group_ranking(
  p_group_id uuid,
  p_period_days integer default 7
)
returns table(user_id uuid,total_seconds bigint)
language plpgsql
stable
security definer
set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then
    raise exception 'グループ参加者のみ利用できます';
  end if;
  if p_period_days not in (0,7,30) then raise exception '集計期間が不正です'; end if;
  return query
    select s.user_id,sum(s.total_seconds)::bigint
    from public.study_daily_stats s
    join public.group_members gm on gm.group_id=p_group_id and gm.user_id=s.user_id
    left join public.profiles p on p.id=s.user_id
    where (s.user_id=auth.uid() or (
      coalesce(gm.share_stats_override,p.share_stats)=true
      and not public.is_blocked_between(auth.uid(),s.user_id)
    ))
    and (p_period_days=0 or s.study_date >= ((now() at time zone 'Asia/Tokyo')::date-(p_period_days-1)))
    group by s.user_id;
end;
$fn$;

revoke all on function public.set_group_member_share_override(uuid,uuid,boolean) from public,anon;
grant execute on function public.set_group_member_share_override(uuid,uuid,boolean) to authenticated;
revoke all on function public.get_group_ranking(uuid,integer) from public,anon;
grant execute on function public.get_group_ranking(uuid,integer) to authenticated;

create table if not exists public.group_messages (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.study_groups(id) on delete cascade,
  sender_id uuid not null references public.app_users(id) on delete restrict,
  message text not null check (char_length(message) between 1 and 2000),
  created_at timestamptz not null default now()
);
create index if not exists group_messages_group_created_idx
  on public.group_messages(group_id, created_at desc);

alter table public.group_messages enable row level security;
revoke all on public.group_messages from public, anon;
grant select, insert on public.group_messages to authenticated;

drop policy if exists group_messages_member_read on public.group_messages;
create policy group_messages_member_read on public.group_messages
  for select to authenticated
  using (public.is_group_member(auth.uid(), group_id));

drop policy if exists group_messages_member_insert on public.group_messages;
create policy group_messages_member_insert on public.group_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.is_group_member(auth.uid(), group_id)
    and char_length(message) between 1 and 2000
  );

create table if not exists public.group_shared_timers (
  group_id uuid primary key references public.study_groups(id) on delete cascade,
  status text not null default 'stopped' check(status in ('running','paused','stopped')),
  subject text not null default '自由学習' check(char_length(subject) between 1 and 40),
  started_at timestamptz,
  elapsed_seconds integer not null default 0 check(elapsed_seconds between 0 and 604800),
  updated_by uuid references public.app_users(id) on delete set null,
  updated_at timestamptz not null default now(),
  check ((status='running' and started_at is not null) or (status<>'running' and started_at is null))
);
alter table public.group_shared_timers enable row level security;
revoke all on public.group_shared_timers from public, anon;
grant select on public.group_shared_timers to authenticated;

drop policy if exists group_shared_timers_member_read on public.group_shared_timers;
create policy group_shared_timers_member_read on public.group_shared_timers
  for select to authenticated
  using (public.is_group_member(auth.uid(), group_id));

drop policy if exists group_shared_timers_member_insert on public.group_shared_timers;
drop policy if exists group_shared_timers_member_update on public.group_shared_timers;

create or replace function public.update_group_shared_timer(
  p_group_id uuid,
  p_action text,
  p_subject text default null
)
returns public.group_shared_timers
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_timer public.group_shared_timers%rowtype;
  v_subject text;
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then
    raise exception 'グループ参加者のみ操作できます';
  end if;
  if p_action is null or p_action not in ('start','pause','reset') then
    raise exception 'タイマー操作が不正です';
  end if;
  v_subject := coalesce(nullif(btrim(p_subject),''),'自由学習');
  if char_length(v_subject)>40 then raise exception '学習内容は40文字以内です'; end if;

  insert into public.group_shared_timers(group_id,status,subject,elapsed_seconds,updated_by)
  values(p_group_id,'stopped',v_subject,0,auth.uid())
  on conflict(group_id) do nothing;

  select * into v_timer
  from public.group_shared_timers
  where group_id=p_group_id
  for update;

  if p_action='start' then
    if v_timer.status<>'running' then
      update public.group_shared_timers
      set status='running',started_at=now(),subject=v_subject,updated_by=auth.uid(),updated_at=now()
      where group_id=p_group_id returning * into v_timer;
    end if;
  elsif p_action='pause' then
    if v_timer.status='running' then
      update public.group_shared_timers
      set status='paused',
          elapsed_seconds=least(604800,elapsed_seconds+greatest(0,floor(extract(epoch from (now()-started_at)))::integer)),
          started_at=null,updated_by=auth.uid(),updated_at=now()
      where group_id=p_group_id returning * into v_timer;
    end if;
  else
    update public.group_shared_timers
    set status='stopped',started_at=null,elapsed_seconds=0,subject=v_subject,
        updated_by=auth.uid(),updated_at=now()
    where group_id=p_group_id returning * into v_timer;
  end if;
  return v_timer;
end;
$fn$;

revoke all on function public.update_group_shared_timer(uuid,text,text) from public,anon;
grant execute on function public.update_group_shared_timer(uuid,text,text) to authenticated;

drop function if exists public.get_public_profile(uuid);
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
    or exists (
      select 1 from public.friend_requests fr
      where fr.status in ('accepted','pending')
        and ((fr.requester_id=auth.uid() and fr.recipient_id=p_user_id)
          or (fr.recipient_id=auth.uid() and fr.requester_id=p_user_id))
    )
    or exists (
      select 1 from public.group_members a
      join public.group_members b on b.group_id=a.group_id
      where a.user_id=auth.uid() and b.user_id=p_user_id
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

    select coalesce(jsonb_agg(jsonb_build_object('study_date',d.study_date,'total_seconds',d.total_seconds) order by d.study_date), '[]'::jsonb)
    into v_daily
    from (
      select study_date,total_seconds from public.study_daily_stats
      where user_id=p_user_id
        and study_date >= ((now() at time zone 'Asia/Tokyo')::date-6)
      order by study_date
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

revoke all on function public.get_public_profile(uuid,uuid) from public,anon;
grant execute on function public.get_public_profile(uuid,uuid) to authenticated;

commit;
