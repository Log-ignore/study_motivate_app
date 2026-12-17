-- グループ直接招待・退出承認フロー
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;

alter table public.app_notices add column if not exists source_key text;

create table if not exists public.group_action_requests (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.study_groups(id) on delete cascade,
  action_type text not null check (action_type in ('invite','exit')),
  requester_id uuid not null references public.app_users(id) on delete cascade,
  recipient_id uuid not null references public.app_users(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending','accepted','rejected','cancelled')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  check (requester_id <> recipient_id)
);
create index if not exists group_action_requests_recipient_idx
  on public.group_action_requests(recipient_id,status,created_at desc);
create index if not exists group_action_requests_group_idx
  on public.group_action_requests(group_id,status,created_at desc);

-- 同時送信で同じ申請が重複しないよう、既存の重複pendingを整理して一意制約を追加する。
with ranked as (
  select id,row_number() over(partition by group_id,requester_id,recipient_id order by created_at,id) as rn
  from public.group_action_requests
  where action_type='invite' and status='pending'
)
update public.group_action_requests r
set status='cancelled',responded_at=now()
from ranked x where r.id=x.id and x.rn>1;

with ranked as (
  select id,row_number() over(partition by group_id,requester_id order by created_at,id) as rn
  from public.group_action_requests
  where action_type='exit' and status='pending'
)
update public.group_action_requests r
set status='cancelled',responded_at=now()
from ranked x where r.id=x.id and x.rn>1;

update public.app_notices n
set source_key='group-action-processed:'||r.id::text
from public.group_action_requests r
where r.status='cancelled'
  and n.source_key in ('group-action:invite:'||r.id::text,'group-action:exit:'||r.id::text);

create unique index if not exists group_action_requests_pending_invite_unique
  on public.group_action_requests(group_id,requester_id,recipient_id)
  where action_type='invite' and status='pending';
create unique index if not exists group_action_requests_pending_exit_unique
  on public.group_action_requests(group_id,requester_id)
  where action_type='exit' and status='pending';
alter table public.group_action_requests enable row level security;
revoke all on public.group_action_requests from public,anon,authenticated;

create table if not exists public.group_action_push_events (
  request_id uuid not null references public.group_action_requests(id) on delete cascade,
  stage text not null check (stage in ('created','response')),
  created_at timestamptz not null default now(),
  primary key(request_id,stage)
);
alter table public.group_action_push_events enable row level security;
revoke all on public.group_action_push_events from public,anon,authenticated;

-- メンバー自身による直接DELETEを禁止し、退出は承認RPC経由に限定する。
revoke delete on public.group_members from authenticated,anon;

create or replace function public.create_group_invite(
  p_group_id uuid,
  p_recipient_id uuid
) returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_actor uuid := auth.uid();
  v_id uuid;
begin
  if v_actor is null then raise exception 'ログインしてください'; end if;
  if p_recipient_id is null or p_recipient_id=v_actor then raise exception '招待先が不正です'; end if;
  if not exists(select 1 from public.group_members where group_id=p_group_id and user_id=v_actor) then
    raise exception 'グループメンバーのみ招待できます';
  end if;
  if exists(select 1 from public.group_members where group_id=p_group_id and user_id=p_recipient_id) then
    raise exception '相手はすでにグループメンバーです';
  end if;
  if not exists(
    select 1 from public.friend_requests fr
    where fr.status='accepted'
      and ((fr.requester_id=v_actor and fr.recipient_id=p_recipient_id)
        or (fr.recipient_id=v_actor and fr.requester_id=p_recipient_id))
  ) then raise exception 'フレンドに登録されている相手のみ招待できます'; end if;
  if public.is_blocked_between(v_actor,p_recipient_id) then raise exception 'ブロック中の相手は招待できません'; end if;
  if exists(select 1 from public.group_action_requests
    where group_id=p_group_id and action_type='invite'
      and requester_id=v_actor and recipient_id=p_recipient_id and status='pending') then
    raise exception 'この相手への招待はすでに送信されています';
  end if;
  insert into public.group_action_requests(group_id,action_type,requester_id,recipient_id)
  values(p_group_id,'invite',v_actor,p_recipient_id) returning id into v_id;
  insert into public.app_notices(user_id,title,body,notice_type,source_key)
  select p_recipient_id,'グループへの招待',
    coalesce(g.name,'グループ')||'に招待されました。お知らせから招待を承認または辞退できます。',
    'system','group-action:invite:'||v_id::text
  from public.study_groups g where g.id=p_group_id;
  return v_id;
end;
$fn$;

create or replace function public.request_group_exit(p_group_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_actor uuid := auth.uid();
  v_owner uuid;
  v_id uuid;
  v_requester_name text;
begin
  if v_actor is null then raise exception 'ログインしてください'; end if;
  select created_by into v_owner from public.study_groups where id=p_group_id;
  if not found then raise exception 'グループが見つかりません'; end if;
  if not exists(select 1 from public.group_members where group_id=p_group_id and user_id=v_actor) then
    raise exception 'このグループのメンバーではありません';
  end if;
  if v_owner=v_actor or exists(select 1 from public.group_members where group_id=p_group_id and user_id=v_actor and role='owner') then
    raise exception 'オーナーは退出申請できません。グループ削除を利用してください';
  end if;
  if exists(select 1 from public.group_action_requests
    where group_id=p_group_id and action_type='exit'
      and requester_id=v_actor and status='pending') then
    raise exception '退出申請はすでに送信されています';
  end if;
  select coalesce(nullif(display_name,''),nullif(username,''),'メンバー')
    into v_requester_name from public.profiles where id=v_actor;
  v_requester_name:=coalesce(v_requester_name,'メンバー');
  insert into public.group_action_requests(group_id,action_type,requester_id,recipient_id)
  values(p_group_id,'exit',v_actor,v_owner) returning id into v_id;
  insert into public.app_notices(user_id,title,body,notice_type,source_key)
  select v_owner,'グループ退出の承認依頼',
    coalesce(g.name,'グループ')||'から'||v_requester_name||'さんが退出を希望しています。お知らせから承認または却下してください。',
    'system','group-action:exit:'||v_id::text
  from public.study_groups g where g.id=p_group_id;
  return v_id;
end;
$fn$;

create or replace function public.respond_group_action(
  p_request_id uuid,
  p_approve boolean
) returns text
language plpgsql
security definer
set search_path = ''
as $fn$
declare
  v_req public.group_action_requests%rowtype;
  v_group_name text;
  v_status text;
  v_title text;
  v_body text;
begin
  if auth.uid() is null then raise exception 'ログインしてください'; end if;
  select * into v_req from public.group_action_requests where id=p_request_id for update;
  if not found then raise exception '申請が見つかりません'; end if;
  if v_req.recipient_id<>auth.uid() then raise exception 'この申請を処理する権限がありません'; end if;
  if v_req.status<>'pending' then raise exception 'この申請はすでに処理されています'; end if;
  select name into v_group_name from public.study_groups where id=v_req.group_id;
  if v_req.action_type='invite' then
    if p_approve then
      insert into public.group_members(group_id,user_id,role)
      values(v_req.group_id,v_req.recipient_id,'member')
      on conflict(group_id,user_id) do nothing;
    end if;
  elsif v_req.action_type='exit' then
    if p_approve then
      delete from public.group_members
      where group_id=v_req.group_id and user_id=v_req.requester_id and role<>'owner';
      if not found then raise exception '退出対象のメンバーが見つかりません'; end if;
    end if;
  else
    raise exception '申請種別が不正です';
  end if;
  v_status:=case when p_approve then 'accepted' else 'rejected' end;
  update public.group_action_requests set status=v_status,responded_at=now() where id=p_request_id;
  update public.app_notices set source_key='group-action-processed:'||p_request_id::text
  where user_id=auth.uid() and source_key in ('group-action:invite:'||p_request_id::text,'group-action:exit:'||p_request_id::text);
  if v_req.action_type='invite' then
    v_title:=case when p_approve then 'グループ招待を承認しました' else 'グループ招待を辞退しました' end;
    v_body:=coalesce(v_group_name,'グループ')||case when p_approve then 'への参加が完了しました。' else 'への招待を辞退しました。' end;
  else
    v_title:=case when p_approve then 'グループ退出が承認されました' else 'グループ退出が却下されました' end;
    v_body:=coalesce(v_group_name,'グループ')||case when p_approve then 'から退出しました。' else 'からの退出申請は却下されました。' end;
  end if;
  insert into public.app_notices(user_id,title,body,notice_type,source_key)
  values(v_req.requester_id,v_title,v_body,'system','group-action-result:'||p_request_id::text);
  return v_status;
end;
$fn$;

revoke all on function public.create_group_invite(uuid,uuid) from public,anon;
revoke all on function public.request_group_exit(uuid) from public,anon;
revoke all on function public.respond_group_action(uuid,boolean) from public,anon;
grant execute on function public.create_group_invite(uuid,uuid) to authenticated;
grant execute on function public.request_group_exit(uuid) to authenticated;
grant execute on function public.respond_group_action(uuid,boolean) to authenticated;


-- 既存の退出申請通知にも申請者名を反映する。
update public.app_notices n
set body=coalesce(g.name,'グループ')||'から'||coalesce(nullif(p.display_name,''),nullif(p.username,''),'メンバー')||'さんが退出を希望しています。お知らせから承認または却下してください。'
from public.group_action_requests r
join public.study_groups g on g.id=r.group_id
left join public.profiles p on p.id=r.requester_id
where n.source_key='group-action:exit:'||r.id::text
  and r.action_type='exit' and r.status='pending';

commit;
