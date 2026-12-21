-- v1.12.53: グループチャット投稿の削除権限
-- Supabase SQL Editorで一度実行してください。再実行可能です。
begin;
create or replace function public.delete_group_message(p_message_id uuid)
returns jsonb language plpgsql security definer set search_path = ''
as $fn$
declare
  v_actor uuid := auth.uid();
  v_message public.group_messages%rowtype;
  v_is_admin boolean := false;
  v_is_owner boolean := false;
begin
  if v_actor is null then raise exception 'ログインしてください'; end if;
  select * into v_message from public.group_messages where id=p_message_id for update;
  if not found then raise exception 'メッセージが見つからないか、すでに削除されています'; end if;
  select coalesce(u.is_admin,false) and not coalesce(u.is_disabled,false)
    into v_is_admin from public.app_users u where u.id=v_actor;
  v_is_admin:=coalesce(v_is_admin,false);
  select exists(select 1 from public.group_members gm where gm.group_id=v_message.group_id and gm.user_id=v_actor and gm.role='owner') into v_is_owner;
  if v_message.sender_id<>v_actor and not v_is_owner and not v_is_admin then raise exception 'このメッセージを削除する権限がありません'; end if;
  delete from public.group_messages where id=v_message.id;
  return jsonb_build_object('ok',true,'image_path',v_message.image_path);
end;
$fn$;
revoke all on function public.delete_group_message(uuid) from public,anon;
grant execute on function public.delete_group_message(uuid) to authenticated;
grant delete on table storage.objects to authenticated;
drop policy if exists group_chat_images_delete_author_owner_admin on storage.objects;
create policy group_chat_images_delete_author_owner_admin on storage.objects for delete to authenticated
using (
 bucket_id='group-chat-images' and (
  (storage.foldername(name))[2]=auth.uid()::text
  or exists(select 1 from public.group_members gm where gm.user_id=auth.uid() and gm.role='owner'
   and case when coalesce((storage.foldername(name))[1],'') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
   then gm.group_id=((storage.foldername(name))[1])::uuid else false end)
  or exists(select 1 from public.app_users u where u.id=auth.uid() and u.is_admin is true and u.is_disabled is false)
 )
);
commit;
