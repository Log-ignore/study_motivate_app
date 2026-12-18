-- Study Motivate v1.11.5 グループチャットのメンション通知配送履歴
BEGIN;
CREATE TABLE IF NOT EXISTS public.group_mention_push_events (
 message_id uuid NOT NULL REFERENCES public.group_messages(id) ON DELETE CASCADE,
 recipient_id uuid NOT NULL REFERENCES public.app_users(id) ON DELETE CASCADE,
 created_at timestamptz NOT NULL DEFAULT now(),
 PRIMARY KEY(message_id,recipient_id)
);
ALTER TABLE public.group_mention_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.group_mention_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.group_mention_push_events TO service_role;
COMMIT;
