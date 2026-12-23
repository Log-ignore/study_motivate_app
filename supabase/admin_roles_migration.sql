-- 全管理者を同一権限に統一（オーナー階層・譲渡機能を廃止）
begin;
alter table public.app_users add column if not exists admin_role text;
drop index if exists public.app_users_single_admin_owner_idx;
update public.app_users set admin_role=case when coalesce(is_admin,false) then 'admin' else null end;
alter table public.app_users drop constraint if exists app_users_admin_role_check;
alter table public.app_users add constraint app_users_admin_role_check
 check ((is_admin is true and admin_role='admin') or (coalesce(is_admin,false) is false and admin_role is null));
create or replace function public.manage_admin_role(p_actor_id uuid,p_target_id uuid,p_action text)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare v_actor public.app_users%rowtype; v_target public.app_users%rowtype; v_active_admins integer;
begin
 perform pg_advisory_xact_lock(hashtextextended('study_motivate_admin_role_change',0));
 select * into v_actor from public.app_users where id=p_actor_id for update;
 if not found or v_actor.is_admin is not true or v_actor.is_disabled is true then raise exception '管理者権限が必要です'; end if;
 if p_target_id is null or p_target_id=p_actor_id then raise exception '自分自身の権限は変更できません'; end if;
 select * into v_target from public.app_users where id=p_target_id for update;
 if not found then raise exception '対象アカウントが見つかりません'; end if;
 if p_action='grant' then
  if v_target.is_disabled is true then raise exception '停止中のアカウントには権限を付与できません'; end if;
  if coalesce(v_target.is_admin,false) then raise exception '対象者は既に管理者です'; end if;
  update public.app_users set is_admin=true,admin_role='admin' where id=p_target_id and coalesce(is_admin,false)=false;
  if not found then raise exception '対象アカウントの状態が変わったため中止しました'; end if;
  return jsonb_build_object('ok',true,'role','admin');
 elsif p_action='revoke' then
  if v_target.is_admin is not true then raise exception '対象者は管理者ではありません'; end if;
  select count(*) into v_active_admins from public.app_users where is_admin is true and is_disabled is false;
  if v_active_admins<=1 and v_target.is_disabled is false then raise exception '有効な管理者が最低1人必要です'; end if;
  update public.app_users set is_admin=false,admin_role=null where id=p_target_id and is_admin is true;
  if not found then raise exception '対象アカウントの状態が変わったため中止しました'; end if;
  return jsonb_build_object('ok',true,'role',null);
 else raise exception '不正な権限操作です';
 end if;
end;
$fn$;
revoke all on function public.manage_admin_role(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.manage_admin_role(uuid,uuid,text) to service_role;
commit;
