-- 管理者ロール（owner/admin）を導入し、複数管理者と安全なオーナー譲渡に対応
begin;
alter table public.app_users add column if not exists admin_role text;
update public.app_users set admin_role=case when coalesce(is_admin,false) then coalesce(nullif(admin_role,''),'admin') else null end;
do $$
declare v_owner uuid;
begin
 if not exists(select 1 from public.app_users where admin_role='owner') then
  select id into v_owner from public.app_users where is_admin is true and is_disabled is false order by created_at asc,id asc limit 1;
  if v_owner is not null then update public.app_users set admin_role='owner' where id=v_owner; end if;
 end if;
end $$;
alter table public.app_users drop constraint if exists app_users_admin_role_check;
alter table public.app_users add constraint app_users_admin_role_check check ((is_admin is true and admin_role is not null and admin_role in ('owner','admin')) or (coalesce(is_admin,false) is false and admin_role is null));
create unique index if not exists app_users_single_admin_owner_idx on public.app_users ((admin_role)) where admin_role='owner';
create or replace function public.manage_admin_role(p_actor_id uuid,p_target_id uuid,p_action text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_actor public.app_users%rowtype; v_target public.app_users%rowtype;
begin
 perform pg_advisory_xact_lock(hashtextextended('study_motivate_admin_role_change',0));
 select * into v_actor from public.app_users where id=p_actor_id for update;
 if not found or v_actor.is_admin is not true or v_actor.admin_role<>'owner' or v_actor.is_disabled is true then raise exception 'オーナー権限が必要です'; end if;
 if p_target_id is null or p_target_id=p_actor_id then raise exception '自分自身への権限変更はできません'; end if;
 select * into v_target from public.app_users where id=p_target_id for update;
 if not found then raise exception '対象アカウントが見つかりません'; end if;
 if v_target.is_disabled is true and p_action in ('grant','transfer') then raise exception '停止中のアカウントには権限を付与・譲渡できません'; end if;
 if p_action='grant' then
  if coalesce(v_target.is_admin,false) or v_target.admin_role is not null then raise exception '対象者は既に管理者です'; end if;
  update public.app_users set is_admin=true,admin_role='admin' where id=p_target_id;
  return jsonb_build_object('ok',true,'role','admin');
 elsif p_action='revoke' then
  if v_target.admin_role<>'admin' or v_target.is_admin is not true then raise exception '解除できる通常管理者ではありません'; end if;
  update public.app_users set is_admin=false,admin_role=null where id=p_target_id;
  return jsonb_build_object('ok',true,'role',null);
 elsif p_action='transfer' then
  if v_target.admin_role<>'admin' or v_target.is_admin is not true then raise exception '譲渡先は有効な通常管理者にしてください'; end if;
  update public.app_users set admin_role='admin' where id=p_actor_id and admin_role='owner';
  update public.app_users set admin_role='owner' where id=p_target_id and is_admin is true and is_disabled is false;
  if not found then raise exception '譲渡先の状態が変更されたため譲渡を中止しました'; end if;
  return jsonb_build_object('ok',true,'role','owner');
 else raise exception '不正な権限操作です';
 end if;
end;
$fn$;
revoke all on function public.manage_admin_role(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.manage_admin_role(uuid,uuid,text) to service_role;
commit;
