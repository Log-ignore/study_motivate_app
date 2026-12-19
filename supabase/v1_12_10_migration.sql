-- v1.12.10: グループメンション通知Edge Functionの参照権限を補完
-- service_role専用。authenticated / anon の権限とRLSポリシーは変更しない。
GRANT SELECT ON TABLE public.group_members, public.group_messages TO service_role;
