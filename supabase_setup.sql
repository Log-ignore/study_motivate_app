-- Study Motivate Supabase schema
-- Supabase Dashboard > SQL Editor で全体を実行してください。
-- このスクリプトは再実行可能な構成です。

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  display_name text not null default '',
  share_stats boolean not null default false,
  goal_statement text not null default '',
  profile_comment text not null default '',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_username_format check (username ~ '^[a-z0-9_]{3,20}$'),
  constraint profiles_display_name_length check (char_length(display_name) <= 40),
  constraint profiles_goal_statement_length check (char_length(goal_statement) <= 180),
  constraint profiles_profile_comment_length check (char_length(profile_comment) <= 240)
);

create table if not exists public.friend_requests (
  id uuid primary key default gen_random_uuid(),
  requester_id uuid not null references public.profiles(id) on delete cascade,
  recipient_id uuid not null references public.profiles(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','declined')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint friend_requests_not_self check (requester_id <> recipient_id),
  constraint friend_requests_unique_pair unique (requester_id, recipient_id)
);

create table if not exists public.blocks (
  blocker_id uuid not null references public.profiles(id) on delete cascade,
  blocked_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  constraint blocks_not_self check (blocker_id <> blocked_id)
);

create table if not exists public.user_data (
  user_id uuid primary key references auth.users(id) on delete cascade,
  data jsonb not null,
  updated_at timestamptz not null default now(),
  constraint user_data_object check (jsonb_typeof(data) = 'object')
);

create table if not exists public.study_daily_stats (
  user_id uuid not null references auth.users(id) on delete cascade,
  study_date date not null,
  total_seconds integer not null default 0 check (total_seconds >= 0 and total_seconds <= 86400),
  juku_seconds integer not null default 0 check (juku_seconds >= 0 and juku_seconds <= 86400),
  subject_seconds jsonb not null default '{}'::jsonb check (jsonb_typeof(subject_seconds) = 'object'),
  time_ranges jsonb not null default '[]'::jsonb check (jsonb_typeof(time_ranges) = 'array'),
  updated_at timestamptz not null default now(),
  primary key (user_id, study_date)
);

create table if not exists public.study_reactions (
  reactor_id uuid not null references auth.users(id) on delete cascade,
  target_user_id uuid not null references auth.users(id) on delete cascade,
  study_date date not null,
  emoji text not null check (emoji in ('👏','🔥','💪','⭐','📚')),
  created_at timestamptz not null default now(),
  primary key (reactor_id, target_user_id, study_date),
  constraint reactions_not_self check (reactor_id <> target_user_id)
);

create table if not exists public.study_groups (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 40),
  invite_code text not null unique,
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.group_members (
  group_id uuid not null references public.study_groups(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner','member')),
  share_stats_override boolean,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create or replace function public.prevent_friend_request_identity_change()
returns trigger language plpgsql set search_path = ''
as $fn$
begin
  if old.id <> new.id or old.requester_id <> new.requester_id or old.recipient_id <> new.recipient_id or old.created_at <> new.created_at then
    raise exception '申請者・宛先・作成日時は変更できません';
  end if;
  if old.status <> 'pending' or new.status not in ('accepted','declined') then
    raise exception '申請状態の変更が許可されていません';
  end if;
  return new;
end;
$fn$;

drop trigger if exists protect_friend_request_identity on public.friend_requests;
create trigger protect_friend_request_identity before update on public.friend_requests
for each row execute procedure public.prevent_friend_request_identity_change();
create unique index if not exists friend_requests_unordered_pair_idx on public.friend_requests (least(requester_id,recipient_id), greatest(requester_id,recipient_id));
create index if not exists friend_requests_recipient_status_idx on public.friend_requests(recipient_id, status);
create index if not exists friend_requests_requester_status_idx on public.friend_requests(requester_id, status);
create index if not exists study_daily_stats_date_idx on public.study_daily_stats(study_date desc);
create index if not exists group_members_user_idx on public.group_members(user_id);

create or replace function public.is_blocked_between(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select auth.uid() is not null and auth.uid() in (a,b) and exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$fn$;

create or replace function public.are_friends(a uuid, b uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and auth.uid() in (a,b) and a is not null and b is not null and a <> b
    and not public.is_blocked_between(a,b)
    and exists (
      select 1 from public.friend_requests
      where status = 'accepted'
        and ((requester_id = a and recipient_id = b)
          or (requester_id = b and recipient_id = a))
    );
$$;

create or replace function public.is_group_member(p_user uuid, p_group uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select auth.uid() = p_user and exists(select 1 from public.group_members where user_id=p_user and group_id=p_group);
$fn$;

create or replace function public.is_group_creator(p_user uuid, p_group uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select auth.uid() = p_user and exists(select 1 from public.study_groups where id=p_group and created_by=p_user);
$fn$;

create or replace function public.can_view_shared_stats(viewer uuid, owner_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $fn$
  select viewer = auth.uid() and viewer is not null and owner_id is not null
    and not public.is_blocked_between(viewer,owner_id) and (
    public.are_friends(viewer,owner_id)
    or exists(select 1 from public.group_members a join public.group_members b on b.group_id=a.group_id
              where a.user_id=viewer and b.user_id=owner_id)
  ) and exists(select 1 from public.profiles p where p.id=owner_id and p.share_stats=true);
$fn$;

create or replace function public.create_profile_for_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  requested_username text;
  requested_name text;
begin
  requested_username := lower(coalesce(new.raw_user_meta_data->>'username',''));
  if requested_username !~ '^[a-z0-9_]{3,20}$' then
    requested_username := 'user_' || substr(replace(new.id::text,'-',''),1,12);
  end if;
  requested_name := left(coalesce(new.raw_user_meta_data->>'display_name', requested_username),40);
  insert into public.profiles(id, username, display_name)
  values(new.id, requested_username, requested_name)
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_study_motivate on auth.users;
create trigger on_auth_user_created_study_motivate
after insert on auth.users
for each row execute procedure public.create_profile_for_user();

-- SQL適用前に作成済みのAuthユーザーにもプロフィールを用意する。
insert into public.profiles(id,username,display_name)
select u.id,'user_' || substr(replace(u.id::text,'-',''),1,12),
       left(coalesce(u.raw_user_meta_data->>'display_name',''),40)
from auth.users u
on conflict (id) do nothing;

create or replace function public.list_blocked_profiles()
returns table(id uuid, username text, display_name text)
language sql stable security definer set search_path = ''
as $fn$
  select p.id,p.username,p.display_name from public.blocks b
  join public.profiles p on p.id=b.blocked_id
  where b.blocker_id=auth.uid();
$fn$;
create or replace function public.search_profile_by_username(p_username text)
returns table(id uuid, username text, display_name text)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_username !~ '^[a-zA-Z0-9_]{3,20}$' then return; end if;
  return query
    select p.id, p.username, p.display_name
    from public.profiles p
    where p.username = lower(p_username)
      and p.id <> auth.uid()
      and not public.is_blocked_between(auth.uid(),p.id)
    limit 1;
end;
$$;


create or replace function public.create_study_group(p_name text, p_code text)
returns table(id uuid, name text, invite_code text, created_by uuid, created_at timestamptz)
language plpgsql security definer set search_path = ''
as $fn$
declare
  new_id uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if char_length(trim(p_name)) < 1 or char_length(trim(p_name)) > 40 then raise exception 'グループ名は1〜40文字で入力してください'; end if;
  if p_code !~ '^[A-Z0-9]{12}$' then raise exception '招待コードが不正です'; end if;
  insert into public.study_groups(name,invite_code,created_by) values(trim(p_name),p_code,auth.uid()) returning study_groups.id into new_id;
  insert into public.group_members(group_id,user_id,role) values(new_id,auth.uid(),'owner');
  return query select g.id,g.name,g.invite_code,g.created_by,g.created_at from public.study_groups g where g.id=new_id;
end;
$fn$;

create or replace function public.join_group_by_code(p_code text)
returns uuid language plpgsql security definer set search_path = ''
as $fn$
declare
  target_group uuid;
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_code !~ '^[A-Z0-9]{12}$' then raise exception '招待コードが不正です'; end if;
  select id into target_group from public.study_groups where invite_code = upper(trim(p_code));
  if target_group is null then raise exception 'グループコードが見つかりません'; end if;
  insert into public.group_members(group_id,user_id,role) values(target_group,auth.uid(),'member') on conflict(group_id,user_id) do nothing;
  return target_group;
end;
$fn$;
create or replace function public.get_friend_ranking(p_period_days integer default 7)
returns table(user_id uuid, total_seconds bigint)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null then raise exception 'authentication required'; end if;
  if p_period_days not in (0,7,30) then raise exception '集計期間が不正です'; end if;
  return query
    select s.user_id, sum(s.total_seconds)::bigint
    from public.study_daily_stats s
    where (s.user_id=auth.uid() or (public.are_friends(auth.uid(),s.user_id) and exists(select 1 from public.profiles p where p.id=s.user_id and p.share_stats=true)))
      and (p_period_days=0 or s.study_date >= ((now() at time zone 'Asia/Tokyo')::date - (p_period_days-1)))
    group by s.user_id;
end;
$fn$;

create or replace function public.get_group_ranking(p_group_id uuid, p_period_days integer default 7)
returns table(user_id uuid, total_seconds bigint)
language plpgsql stable security definer set search_path = ''
as $fn$
begin
  if auth.uid() is null or not public.is_group_member(auth.uid(),p_group_id) then raise exception 'グループ参加者のみ利用できます'; end if;
  if p_period_days not in (0,7,30) then raise exception '集計期間が不正です'; end if;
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
alter table public.profiles enable row level security;
alter table public.friend_requests enable row level security;
alter table public.blocks enable row level security;
alter table public.user_data enable row level security;
alter table public.study_daily_stats enable row level security;
alter table public.study_reactions enable row level security;
alter table public.study_groups enable row level security;
alter table public.group_members enable row level security;

drop policy if exists "profiles_read_self_or_friend" on public.profiles;
create policy "profiles_read_self_or_friend" on public.profiles for select to authenticated
using (profiles.id=(select auth.uid()) or (
  not public.is_blocked_between((select auth.uid()),profiles.id)
  and (
    public.are_friends((select auth.uid()),profiles.id)
    or public.can_view_shared_stats((select auth.uid()),profiles.id)
    or exists(select 1 from public.friend_requests fr
              where fr.status='pending' and
                ((fr.requester_id=(select auth.uid()) and fr.recipient_id=profiles.id)
                  or (fr.recipient_id=(select auth.uid()) and fr.requester_id=profiles.id)))
  )
));
drop policy if exists "profiles_update_self" on public.profiles;
create policy "profiles_update_self" on public.profiles for update to authenticated
using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "friend_requests_read_participant" on public.friend_requests;
create policy "friend_requests_read_participant" on public.friend_requests for select to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid());
drop policy if exists "friend_requests_create_self" on public.friend_requests;
create policy "friend_requests_create_self" on public.friend_requests for insert to authenticated
with check (requester_id = auth.uid() and recipient_id <> auth.uid() and status = 'pending'
  and not public.is_blocked_between(requester_id,recipient_id));
drop policy if exists "friend_requests_recipient_update" on public.friend_requests;
create policy "friend_requests_recipient_update" on public.friend_requests for update to authenticated
using (recipient_id = auth.uid() and status = 'pending')
with check (recipient_id = auth.uid() and status in ('accepted','declined'));
drop policy if exists "friend_requests_participant_delete" on public.friend_requests;
create policy "friend_requests_participant_delete" on public.friend_requests for delete to authenticated
using (requester_id = auth.uid() or recipient_id = auth.uid());

drop policy if exists "blocks_read_owner" on public.blocks;
create policy "blocks_read_owner" on public.blocks for select to authenticated using (blocker_id = auth.uid());
drop policy if exists "blocks_create_owner" on public.blocks;
create policy "blocks_create_owner" on public.blocks for insert to authenticated with check (blocker_id = auth.uid() and blocked_id <> auth.uid());
drop policy if exists "blocks_delete_owner" on public.blocks;
create policy "blocks_delete_owner" on public.blocks for delete to authenticated using (blocker_id = auth.uid());

drop policy if exists "user_data_owner_all" on public.user_data;
create policy "user_data_owner_all" on public.user_data for all to authenticated
using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "daily_stats_read_shared" on public.study_daily_stats;
create policy "daily_stats_read_shared" on public.study_daily_stats for select to authenticated
using (user_id = auth.uid() or public.can_view_shared_stats(auth.uid(),user_id));
drop policy if exists "daily_stats_owner_write" on public.study_daily_stats;
create policy "daily_stats_owner_write" on public.study_daily_stats for all to authenticated
using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "reactions_read_related" on public.study_reactions;
create policy "reactions_read_related" on public.study_reactions for select to authenticated
using (reactor_id = auth.uid() or target_user_id = auth.uid());
drop policy if exists "reactions_create_friend" on public.study_reactions;
create policy "reactions_create_friend" on public.study_reactions for insert to authenticated
with check (reactor_id = auth.uid() and target_user_id <> auth.uid() and public.are_friends(auth.uid(),target_user_id));
drop policy if exists "reactions_delete_self" on public.study_reactions;
create policy "reactions_delete_self" on public.study_reactions for delete to authenticated using (reactor_id = auth.uid());

drop policy if exists "groups_read_members" on public.study_groups;
create policy "groups_read_members" on public.study_groups for select to authenticated
using (public.is_group_member(auth.uid(),id));
drop policy if exists "groups_create_owner" on public.study_groups;
create policy "groups_create_owner" on public.study_groups for insert to authenticated
with check (created_by = auth.uid());
drop policy if exists "groups_update_owner" on public.study_groups;
create policy "groups_update_owner" on public.study_groups for update to authenticated
using (created_by = auth.uid()) with check (created_by = auth.uid());
drop policy if exists "groups_delete_owner" on public.study_groups;
create policy "groups_delete_owner" on public.study_groups for delete to authenticated using (created_by = auth.uid());

drop policy if exists "group_members_read_group" on public.group_members;
create policy "group_members_read_group" on public.group_members for select to authenticated
using (public.is_group_member(auth.uid(),group_id));
drop policy if exists "group_members_owner_add" on public.group_members;
create policy "group_members_owner_add" on public.group_members for insert to authenticated
with check (user_id = auth.uid() and role = 'owner' and public.is_group_creator(auth.uid(),group_id));
drop policy if exists "group_members_leave_self" on public.group_members;
create policy "group_members_leave_self" on public.group_members for delete to authenticated using (user_id = (select auth.uid()) and role <> 'owner');

grant usage on schema public to authenticated;
grant select, insert, update, delete on public.profiles, public.blocks, public.user_data, public.study_daily_stats, public.study_reactions, public.study_groups, public.group_members to authenticated;

-- Push通知Edge Function（service_role）がメンション処理で利用する最小権限
GRANT USAGE ON SCHEMA public TO service_role;
GRANT SELECT ON TABLE public.group_messages, public.group_members, public.profiles, public.study_groups, public.blocks, public.app_users, public.push_subscriptions TO service_role;
GRANT INSERT ON TABLE public.app_notices TO service_role;
GRANT SELECT, INSERT, DELETE ON TABLE public.group_mention_push_events TO service_role;
GRANT DELETE ON TABLE public.push_subscriptions TO service_role;
grant select, delete on public.friend_requests to authenticated;
grant insert (requester_id, recipient_id, status) on public.friend_requests to authenticated;
grant update (status, updated_at) on public.friend_requests to authenticated;
revoke all on public.profiles, public.friend_requests, public.blocks, public.user_data, public.study_daily_stats, public.study_reactions, public.study_groups, public.group_members from anon, public;

grant execute on function public.search_profile_by_username(text) to authenticated;
grant execute on function public.get_friend_ranking(integer) to authenticated;
grant execute on function public.get_group_ranking(uuid,integer) to authenticated;
grant execute on function public.list_blocked_profiles() to authenticated;
grant execute on function public.join_group_by_code(text) to authenticated;
grant execute on function public.create_study_group(text,text) to authenticated;
grant execute on function public.are_friends(uuid,uuid) to authenticated;
grant execute on function public.is_group_member(uuid,uuid) to authenticated;
grant execute on function public.is_group_creator(uuid,uuid) to authenticated;
grant execute on function public.can_view_shared_stats(uuid,uuid) to authenticated;
grant execute on function public.is_blocked_between(uuid,uuid) to authenticated;
revoke all on function public.search_profile_by_username(text) from public, anon;
revoke all on function public.get_friend_ranking(integer) from public, anon;
revoke all on function public.get_group_ranking(uuid,integer) from public, anon;
revoke all on function public.list_blocked_profiles() from public, anon;
revoke all on function public.prevent_friend_request_identity_change() from public, anon, authenticated;
revoke all on function public.create_profile_for_user() from public, anon, authenticated;
revoke all on function public.join_group_by_code(text) from public, anon;
revoke all on function public.create_study_group(text,text) from public, anon;
revoke all on function public.are_friends(uuid,uuid) from public, anon;
revoke all on function public.is_group_member(uuid,uuid) from public, anon;
revoke all on function public.is_group_creator(uuid,uuid) from public, anon;
revoke all on function public.is_blocked_between(uuid,uuid) from public, anon;
revoke all on function public.can_view_shared_stats(uuid,uuid) from public, anon;


-- v1.11.5: グループチャットの@メンションPush重複防止
CREATE TABLE IF NOT EXISTS public.group_mention_push_events (
 message_id uuid NOT NULL REFERENCES public.group_messages(id) ON DELETE CASCADE,
 recipient_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(message_id,recipient_id)
);
ALTER TABLE public.group_mention_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.group_mention_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.group_mention_push_events TO service_role;

-- v1.12.3: Push購読テーブルと登録RPC（Edge Function service_role専用）
CREATE TABLE IF NOT EXISTS public.push_subscriptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 user_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
 endpoint text NOT NULL UNIQUE,
 subscription jsonb NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS push_subscriptions_user_id_idx ON public.push_subscriptions(user_id);
ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_subscriptions FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.push_subscriptions TO service_role;
CREATE OR REPLACE FUNCTION public.claim_push_subscription(p_user_id uuid,p_endpoint text,p_subscription jsonb)
RETURNS boolean LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_claimed boolean;
BEGIN
 IF p_user_id IS NULL OR p_endpoint IS NULL OR p_endpoint='' OR p_subscription IS NULL OR jsonb_typeof(p_subscription)<>'object' THEN RETURN false; END IF;
 INSERT INTO public.push_subscriptions(user_id,endpoint,subscription,updated_at)
 VALUES(p_user_id,p_endpoint,p_subscription,pg_catalog.now())
 ON CONFLICT(endpoint) DO UPDATE SET subscription=EXCLUDED.subscription,updated_at=pg_catalog.now()
 WHERE public.push_subscriptions.user_id=EXCLUDED.user_id
 RETURNING true INTO v_claimed;
 RETURN COALESCE(v_claimed,false);
END;
$function$;
REVOKE ALL ON FUNCTION public.claim_push_subscription(uuid,text,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.claim_push_subscription(uuid,text,jsonb) TO service_role;


-- v1.12.5: メンションPush Edge Functionによるメッセージ参照（service_role専用）
GRANT SELECT ON TABLE public.group_members, public.group_messages TO service_role;
