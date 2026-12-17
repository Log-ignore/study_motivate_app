-- グループ内チャット・共有タイマー・ユーザープロフィール画面用
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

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
grant select, insert, update on public.group_shared_timers to authenticated;

drop policy if exists group_shared_timers_member_read on public.group_shared_timers;
create policy group_shared_timers_member_read on public.group_shared_timers
  for select to authenticated
  using (public.is_group_member(auth.uid(), group_id));

drop policy if exists group_shared_timers_member_insert on public.group_shared_timers;
create policy group_shared_timers_member_insert on public.group_shared_timers
  for insert to authenticated
  with check (public.is_group_member(auth.uid(), group_id) and updated_by=auth.uid());

drop policy if exists group_shared_timers_member_update on public.group_shared_timers;
create policy group_shared_timers_member_update on public.group_shared_timers
  for update to authenticated
  using (public.is_group_member(auth.uid(), group_id))
  with check (public.is_group_member(auth.uid(), group_id) and updated_by=auth.uid());

create or replace function public.get_public_profile(p_user_id uuid)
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
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  select * into v_profile from public.profiles where id=p_user_id;
  if not found then raise exception 'プロフィールが見つかりません'; end if;

  v_visible := p_user_id=auth.uid()
    or exists (
      select 1 from public.friend_requests fr
      where fr.status='accepted'
        and ((fr.requester_id=auth.uid() and fr.recipient_id=p_user_id)
          or (fr.recipient_id=auth.uid() and fr.requester_id=p_user_id))
    )
    or exists (
      select 1 from public.group_members a
      join public.group_members b on b.group_id=a.group_id
      where a.user_id=auth.uid() and b.user_id=p_user_id
    );
  if not v_visible then raise exception 'このプロフィールを閲覧する権限がありません'; end if;

  if p_user_id=auth.uid() or v_profile.share_stats then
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
    'stats_visible',(p_user_id=auth.uid() or v_profile.share_stats),
    'total_seconds',v_total,
    'week_seconds',v_week,
    'daily_stats',v_daily,
    'subject_stats',v_subjects
  );
end;
$fn$;

revoke all on function public.get_public_profile(uuid) from public,anon;
grant execute on function public.get_public_profile(uuid) to authenticated;

commit;
