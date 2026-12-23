begin;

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
  v_joiner_name text;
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
      select coalesce(nullif(display_name,''),nullif(username,''),'メンバー')
        into v_joiner_name
      from public.profiles where id=v_req.recipient_id;
      v_joiner_name:=coalesce(v_joiner_name,'メンバー');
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
    v_body:=case
      when p_approve then coalesce(v_group_name,'グループ')||'に'||v_joiner_name||'さんが参加しました。'
      else coalesce(v_group_name,'グループ')||'への招待を辞退しました。'
    end;
  else
    v_title:=case when p_approve then 'グループ退出が承認されました' else 'グループ退出が却下されました' end;
    v_body:=coalesce(v_group_name,'グループ')||case when p_approve then 'から退出しました。' else 'からの退出申請は却下されました。' end;
  end if;
  insert into public.app_notices(user_id,title,body,notice_type,source_key)
  values(v_req.requester_id,v_title,v_body,'system','group-action-result:'||p_request_id::text);
  return v_status;
end;
$fn$;

revoke all on function public.respond_group_action(uuid,boolean) from public,anon;
grant execute on function public.respond_group_action(uuid,boolean) to authenticated;

-- 既存のグループ招待承認通知にも、参加者名を反映する。
update public.app_notices n
set body=coalesce(g.name,'グループ')||'に'||
  coalesce(nullif(p.display_name,''),nullif(p.username,''),'メンバー')||
  'さんが参加しました。'
from public.group_action_requests r
join public.study_groups g on g.id=r.group_id
left join public.profiles p on p.id=r.recipient_id
where n.source_key='group-action-result:'||r.id::text
  and n.title='グループ招待を承認しました'
  and r.action_type='invite'
  and r.status='accepted';

commit;
