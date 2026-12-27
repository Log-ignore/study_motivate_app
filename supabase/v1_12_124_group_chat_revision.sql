-- Study Motivate v1.12.124
-- グループチャットの変更番号を管理し、定期確認時は番号だけを取得できるようにします。
-- メッセージの追加・編集・削除で番号を増やします。既存メッセージは変更しません。

BEGIN;

CREATE TABLE IF NOT EXISTS public.group_chat_revisions (
  group_id uuid PRIMARY KEY,
  revision bigint NOT NULL DEFAULT 0 CHECK (revision >= 0)
);

ALTER TABLE public.group_chat_revisions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.group_chat_revisions FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.bump_group_chat_revision()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    INSERT INTO public.group_chat_revisions (group_id, revision)
    VALUES (NEW.group_id, 1)
    ON CONFLICT (group_id)
    DO UPDATE SET revision = public.group_chat_revisions.revision + 1;
    RETURN NEW;
  ELSIF TG_OP = 'DELETE' THEN
    INSERT INTO public.group_chat_revisions (group_id, revision)
    VALUES (OLD.group_id, 1)
    ON CONFLICT (group_id)
    DO UPDATE SET revision = public.group_chat_revisions.revision + 1;
    RETURN OLD;
  ELSE
    IF OLD.group_id IS DISTINCT FROM NEW.group_id THEN
      INSERT INTO public.group_chat_revisions (group_id, revision)
      VALUES (OLD.group_id, 1)
      ON CONFLICT (group_id)
      DO UPDATE SET revision = public.group_chat_revisions.revision + 1;
      INSERT INTO public.group_chat_revisions (group_id, revision)
      VALUES (NEW.group_id, 1)
      ON CONFLICT (group_id)
      DO UPDATE SET revision = public.group_chat_revisions.revision + 1;
    ELSE
      INSERT INTO public.group_chat_revisions (group_id, revision)
      VALUES (NEW.group_id, 1)
      ON CONFLICT (group_id)
      DO UPDATE SET revision = public.group_chat_revisions.revision + 1;
    END IF;
    RETURN NEW;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION public.bump_group_chat_revision() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS group_messages_bump_revision ON public.group_messages;
CREATE TRIGGER group_messages_bump_revision
AFTER INSERT OR UPDATE OR DELETE ON public.group_messages
FOR EACH ROW
EXECUTE FUNCTION public.bump_group_chat_revision();

CREATE OR REPLACE FUNCTION public.get_group_chat_revision(p_group_id uuid)
RETURNS bigint
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'ログインが必要です';
  END IF;
  IF NOT public.is_group_member(auth.uid(), p_group_id) THEN
    RAISE EXCEPTION 'グループへのアクセス権がありません';
  END IF;

  RETURN COALESCE(
    (SELECT revision
     FROM public.group_chat_revisions
     WHERE group_id = p_group_id),
    0
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_group_chat_revision(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_group_chat_revision(uuid) TO authenticated;

COMMIT;
