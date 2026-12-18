-- v1.12.5: メンションPush Edge Functionのgroup_messages参照権限
-- push-notificationsはservice_roleで送信元メッセージを検証するため、SELECTのみ付与する。
-- 一般ユーザーの権限・RLSポリシーは変更しない。
GRANT SELECT ON TABLE public.group_messages TO service_role;
