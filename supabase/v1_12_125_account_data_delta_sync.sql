-- v1.12.125: 端末間学習データの整数リビジョン・レコード差分同期
-- 旧 user_data.data は削除せず、初回移行・旧版からの更新取り込み・手動バックアップ互換に使用する。

BEGIN;

CREATE TABLE IF NOT EXISTS public.account_sync_state (
  user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  revision bigint NOT NULL DEFAULT 0 CHECK (revision >= 0),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.account_sync_state ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.account_sync_state FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.account_sync_items (
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  entity_type text NOT NULL CHECK (entity_type IN ('records','materials','tasks','tests','journals','settings')),
  entity_id text NOT NULL CHECK (length(entity_id) BETWEEN 1 AND 160),
  revision bigint NOT NULL CHECK (revision > 0),
  payload jsonb,
  deleted boolean NOT NULL DEFAULT false,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, entity_type, entity_id),
  CHECK ((deleted AND payload IS NULL) OR (NOT deleted AND jsonb_typeof(payload) = 'object'))
);
CREATE INDEX IF NOT EXISTS account_sync_items_revision_idx
  ON public.account_sync_items(user_id, revision);
ALTER TABLE public.account_sync_items ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.account_sync_items FROM PUBLIC, anon, authenticated;

-- 旧JSONBは新端末の初回ログイン時にアプリ側で一度だけ読み込み、差分項目へ移行する。

CREATE OR REPLACE FUNCTION public.get_account_sync_revision()
RETURNS bigint LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_revision bigint;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'ログインが必要です'; END IF;
  SELECT revision INTO v_revision FROM public.account_sync_state WHERE user_id=auth.uid();
  RETURN COALESCE(v_revision,0);
END;
$$;

CREATE OR REPLACE FUNCTION public.get_account_sync_changes(p_since_revision bigint, p_limit integer DEFAULT 500)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE v_revision bigint;
DECLARE v_changes jsonb;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'ログインが必要です'; END IF;
  IF p_since_revision IS NULL OR p_since_revision<0 OR p_limit IS NULL OR p_limit<1 OR p_limit>500 THEN
    RAISE EXCEPTION '同期カーソルまたは取得件数が不正です';
  END IF;
  SELECT revision INTO v_revision FROM public.account_sync_state WHERE user_id=auth.uid();
  v_revision:=COALESCE(v_revision,0);
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'entity_type',entity_type,'entity_id',entity_id,'revision',revision,
    'payload',payload,'deleted',deleted,'updated_at',updated_at
  ) ORDER BY revision),'[]'::jsonb)
  INTO v_changes
  FROM (
    SELECT entity_type,entity_id,revision,payload,deleted,updated_at
    FROM public.account_sync_items
    WHERE user_id=auth.uid() AND revision>p_since_revision
    ORDER BY revision
    LIMIT p_limit
  ) q;
  RETURN jsonb_build_object('revision',v_revision,'changes',v_changes);
END;
$$;

CREATE OR REPLACE FUNCTION public.apply_account_sync_changes(p_changes jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE item jsonb;
DECLARE v_type text;
DECLARE v_id text;
DECLARE v_payload jsonb;
DECLARE v_deleted boolean;
DECLARE v_updated timestamptz;
DECLARE v_revision bigint;
DECLARE v_applied integer:=0;
DECLARE current_updated timestamptz;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'ログインが必要です'; END IF;
  IF jsonb_typeof(p_changes) IS DISTINCT FROM 'array' THEN
    RAISE EXCEPTION '同期差分は配列で指定してください';
  END IF;
  IF jsonb_array_length(p_changes)>200 THEN
    RAISE EXCEPTION '同期差分は200件以内で指定してください';
  END IF;
  INSERT INTO public.account_sync_state(user_id) VALUES(auth.uid())
    ON CONFLICT(user_id) DO NOTHING;
  PERFORM 1 FROM public.account_sync_state WHERE user_id=auth.uid() FOR UPDATE;
  FOR item IN SELECT value FROM jsonb_array_elements(p_changes) LOOP
    v_type:=item->>'entity_type'; v_id:=item->>'entity_id';
    v_deleted:=COALESCE((item->>'deleted')::boolean,false);
    v_payload:=item->'payload';
    IF v_type IS NULL OR v_type NOT IN ('records','materials','tasks','tests','journals','settings')
       OR v_id IS NULL OR length(v_id)<1 OR length(v_id)>160
       OR (v_type='settings' AND v_id<>'main')
       OR (v_deleted AND v_payload IS NOT NULL AND v_payload<>'null'::jsonb)
       OR (NOT v_deleted AND jsonb_typeof(v_payload) IS DISTINCT FROM 'object')
       OR pg_column_size(COALESCE(v_payload,'null'::jsonb))>2097152 THEN
      RAISE EXCEPTION '同期差分の形式が不正です';
    END IF;
    v_updated:=COALESCE(NULLIF(item->>'updated_at','')::timestamptz,now());
    SELECT updated_at INTO current_updated
      FROM public.account_sync_items
      WHERE user_id=auth.uid() AND entity_type=v_type AND entity_id=v_id;
    IF FOUND AND current_updated>v_updated THEN
      -- 競合で古い変更を採用しない場合も現在値を新しいリビジョンで返し、送信側が必ず最新値を再取得できるようにする。
      UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
        WHERE user_id=auth.uid() RETURNING revision INTO v_revision;
      UPDATE public.account_sync_items SET revision=v_revision
        WHERE user_id=auth.uid() AND entity_type=v_type AND entity_id=v_id;
      CONTINUE;
    END IF;
    UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
      WHERE user_id=auth.uid() RETURNING revision INTO v_revision;
    INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
      VALUES(auth.uid(),v_type,v_id,v_revision,CASE WHEN v_deleted THEN NULL ELSE v_payload END,v_deleted,v_updated)
    ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
      revision=EXCLUDED.revision,payload=EXCLUDED.payload,deleted=EXCLUDED.deleted,updated_at=EXCLUDED.updated_at;
    v_applied:=v_applied+1;
  END LOOP;
  RETURN jsonb_build_object('revision',v_revision,'applied',v_applied);
END;
$$;

REVOKE ALL ON FUNCTION public.get_account_sync_revision() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_account_sync_changes(bigint,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.apply_account_sync_changes(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_account_sync_revision() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_account_sync_changes(bigint,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.apply_account_sync_changes(jsonb) TO authenticated;

-- 既存JSONBは各アカウントの初回同期時に一度だけ読み込み、差分項目へ移行する。

COMMIT;
