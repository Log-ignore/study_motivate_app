-- Study Motivate v1.12.106: presence heartbeat reliability
-- 既存のオンライン状態取得RPCの期限を、5分間隔のハートビートに合わせて調整します。
-- 既存の公開範囲・ブロック判定・無効アカウント除外は維持します。

create or replace function public.get_visible_user_presence(p_user_ids uuid[])
returns table(user_id uuid, is_online boolean)
language sql
stable
security definer
set search_path = ''
as $$
  select p.user_id, (p.last_seen_at >= now() - interval '420 seconds') as is_online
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

revoke all on function public.get_visible_user_presence(uuid[]) from public, anon;
grant execute on function public.get_visible_user_presence(uuid[]) to authenticated;
