-- 既存Supabase Auth環境からユーザー名認証へ移行。SQL Editorで一度だけ実行。
-- 既存UUIDとプロフィール・共有データの紐付けは保持します。旧パスワードは移行UIで新規設定してください。
begin;
create table if not exists public.app_users(id uuid primary key default gen_random_uuid(),username text not null unique,password_hash text,display_name text not null default '',created_at timestamptz not null default now(),constraint app_users_username_format check(username ~ '^[a-z0-9_]{3,20}$'),constraint app_users_display_name_length check(char_length(display_name)<=40));
create table if not exists public.auth_sessions(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.app_users(id) on delete cascade,refresh_token_hash text not null unique,created_at timestamptz not null default now(),expires_at timestamptz not null,revoked_at timestamptz);
create index if not exists auth_sessions_user_idx on public.auth_sessions(user_id);
create table if not exists public.auth_login_attempts(bucket_key text primary key,window_started_at timestamptz not null default now(),attempts integer not null default 0);
insert into public.app_users(id,username,password_hash,display_name,created_at) select p.id,p.username,null,p.display_name,p.created_at from public.profiles p on conflict(id) do update set username=excluded.username,display_name=excluded.display_name;
alter table public.profiles drop constraint if exists profiles_id_fkey; alter table public.profiles add constraint profiles_id_fkey foreign key(id) references public.app_users(id) on delete cascade;
alter table public.user_data drop constraint if exists user_data_user_id_fkey; alter table public.user_data add constraint user_data_user_id_fkey foreign key(user_id) references public.app_users(id) on delete cascade;
alter table public.study_daily_stats drop constraint if exists study_daily_stats_user_id_fkey; alter table public.study_daily_stats add constraint study_daily_stats_user_id_fkey foreign key(user_id) references public.app_users(id) on delete cascade;
alter table public.study_reactions drop constraint if exists study_reactions_reactor_id_fkey; alter table public.study_reactions add constraint study_reactions_reactor_id_fkey foreign key(reactor_id) references public.app_users(id) on delete cascade;
alter table public.study_reactions drop constraint if exists study_reactions_target_user_id_fkey; alter table public.study_reactions add constraint study_reactions_target_user_id_fkey foreign key(target_user_id) references public.app_users(id) on delete cascade;
alter table public.study_groups drop constraint if exists study_groups_created_by_fkey; alter table public.study_groups add constraint study_groups_created_by_fkey foreign key(created_by) references public.app_users(id) on delete cascade;
alter table public.group_members drop constraint if exists group_members_user_id_fkey; alter table public.group_members add constraint group_members_user_id_fkey foreign key(user_id) references public.app_users(id) on delete cascade;
drop trigger if exists on_auth_user_created_study_motivate on auth.users; drop trigger if exists on_app_user_created_study_motivate on public.app_users;
create or replace function public.create_profile_for_app_user() returns trigger language plpgsql security definer set search_path='' as $fn$ begin insert into public.profiles(id,username,display_name) values(new.id,new.username,new.display_name) on conflict(id) do nothing; return new; end; $fn$;
create trigger on_app_user_created_study_motivate after insert on public.app_users for each row execute procedure public.create_profile_for_app_user();
-- プロフィール画面でユーザー名が変更された場合、ログイン名も同じ値へ同期する。
create or replace function public.sync_app_username_from_profile() returns trigger
language plpgsql security definer set search_path='' as $fn$
begin
  if new.username is distinct from old.username then
    update public.app_users set username=new.username where id=new.id;
  end if;
  return new;
end;
$fn$;
drop trigger if exists sync_app_username_from_profile_trigger on public.profiles;
create trigger sync_app_username_from_profile_trigger before update of username on public.profiles
for each row execute procedure public.sync_app_username_from_profile();

alter table public.app_users enable row level security; alter table public.auth_sessions enable row level security; alter table public.auth_login_attempts enable row level security;
revoke all on public.app_users,public.auth_sessions,public.auth_login_attempts from anon,authenticated,public; grant all on public.app_users,public.auth_sessions,public.auth_login_attempts to service_role;
create or replace function public.consume_username_auth_attempt(p_bucket_key text,p_limit integer default 8,p_window_seconds integer default 900) returns boolean language plpgsql security definer set search_path='' as $fn$ declare current_row public.auth_login_attempts%rowtype; begin if p_bucket_key !~ '^[a-f0-9]{64}$' or p_limit<1 or p_limit>20 or p_window_seconds<60 or p_window_seconds>3600 then raise exception 'invalid rate limit arguments'; end if; insert into public.auth_login_attempts(bucket_key,window_started_at,attempts) values(p_bucket_key,now(),1) on conflict(bucket_key) do update set window_started_at=case when public.auth_login_attempts.window_started_at<now()-make_interval(secs=>p_window_seconds) then now() else public.auth_login_attempts.window_started_at end,attempts=case when public.auth_login_attempts.window_started_at<now()-make_interval(secs=>p_window_seconds) then 1 else public.auth_login_attempts.attempts+1 end returning * into current_row; return current_row.attempts<=p_limit; end; $fn$;
revoke all on function public.consume_username_auth_attempt(text,integer,integer) from public,anon,authenticated; grant execute on function public.consume_username_auth_attempt(text,integer,integer) to service_role;
revoke all on function public.create_profile_for_app_user() from public, anon, authenticated;
revoke all on function public.sync_app_username_from_profile() from public, anon, authenticated;
commit;
