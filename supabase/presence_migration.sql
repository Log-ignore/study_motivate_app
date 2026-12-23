-- Study Motivate 1.3.4: online presence
-- Regular users see self, accepted friends and group members. Admins may view all accounts.
-- Run after username_auth_migration.sql and the social/group migrations.
create table if not exists public.user_presence (
  user_id uuid primary key references public.app_users(id) on delete cascade,
  last_seen_at timestamptz not null default now()
);
create index if not exists user_presence_last_seen_idx on public.user_presence(last_seen_at);

alter table public.user_presence enable row level security;
revoke all on table public.user_presence from public, anon, authenticated;

create or replace function public.touch_user_presence()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '28000';
  end if;
  if not exists (select 1 from public.app_users u where u.id = v_user_id and u.is_disabled is false) then
    raise exception 'account disabled' using errcode = '42501';
  end if;
  insert into public.user_presence(user_id, last_seen_at)
  values (v_user_id, now())
  on conflict (user_id) do update set last_seen_at = excluded.last_seen_at;
end;
$$;

create or replace function public.clear_user_presence()
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := auth.uid();
begin
  if v_user_id is null then
    return;
  end if;
  delete from public.user_presence where user_id = v_user_id;
end;
$$;

create or replace function public.get_visible_user_presence(p_user_ids uuid[])
returns table(user_id uuid, is_online boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select p.user_id, (p.last_seen_at >= now() - interval '120 seconds') as is_online
  from public.user_presence p
  join public.app_users target_user on target_user.id = p.user_id and target_user.is_disabled is false
  where p.user_id = any(coalesce(p_user_ids, '{}'::uuid[]))
    and cardinality(coalesce(p_user_ids, '{}'::uuid[])) <= 500
    and exists (select 1 from public.app_users caller where caller.id = auth.uid() and caller.is_disabled is false)
    and (
      p.user_id = auth.uid()
      or exists (
        select 1 from public.app_users admin_user
        where admin_user.id = auth.uid() and admin_user.is_admin is true and admin_user.is_disabled is false
      )
      or (
        not public.is_blocked_between(auth.uid(),p.user_id)
        and (
          exists (
            select 1 from public.friend_requests f
            where f.status='accepted'
              and ((f.requester_id=auth.uid() and f.recipient_id=p.user_id)
                or (f.recipient_id=auth.uid() and f.requester_id=p.user_id))
          )
          or exists (
            select 1 from public.group_members mine
            join public.group_members other on other.group_id=mine.group_id
            where mine.user_id=auth.uid() and other.user_id=p.user_id
          )
        )
      )
    );
$$;

revoke all on function public.touch_user_presence() from public, anon;
revoke all on function public.clear_user_presence() from public, anon;
revoke all on function public.get_visible_user_presence(uuid[]) from public, anon;
grant execute on function public.touch_user_presence() to authenticated;
grant execute on function public.clear_user_presence() to authenticated;
grant execute on function public.get_visible_user_presence(uuid[]) to authenticated;
