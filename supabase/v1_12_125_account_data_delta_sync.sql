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

CREATE OR REPLACE FUNCTION public.account_sync_assert_owner(p_user_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF auth.uid() IS NULL OR auth.uid() IS DISTINCT FROM p_user_id THEN
    RAISE EXCEPTION 'アカウント同期へのアクセス権がありません' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.account_sync_assert_owner(uuid) FROM PUBLIC, anon, authenticated;

-- 旧形式 user_data.data を差分テーブルへ取り込む。削除も tombstone として記録する。
CREATE OR REPLACE FUNCTION public.account_sync_import_legacy(p_user_id uuid, p_data jsonb)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
DECLARE
  state_revision bigint;
  kind text;
  old_item jsonb;
  new_item jsonb;
  entity_key text;
  new_map jsonb;
  settings_payload jsonb;
BEGIN
  IF p_data IS NULL OR jsonb_typeof(p_data) <> 'object' THEN RETURN; END IF;
  INSERT INTO public.account_sync_state(user_id) VALUES (p_user_id)
    ON CONFLICT (user_id) DO NOTHING;
  PERFORM 1 FROM public.account_sync_state WHERE user_id = p_user_id FOR UPDATE;

  FOREACH kind IN ARRAY ARRAY['records','materials','tasks','tests'] LOOP
    new_map := '{}'::jsonb;
    IF kind IN ('records','materials','tasks','tests') THEN
      IF jsonb_typeof(p_data->kind) = 'array' THEN
        FOR new_item IN SELECT value FROM jsonb_array_elements(p_data->kind) LOOP
          entity_key := new_item->>'id';
          IF entity_key IS NOT NULL AND length(entity_key) BETWEEN 1 AND 160 THEN
            new_map := new_map || jsonb_build_object(entity_key, new_item);
          END IF;
        END LOOP;
      END IF;
    END IF;
    -- 既存の同期項目と比較することで旧版の削除も検出する。
    FOR entity_key, old_item IN
      SELECT entity_id, payload FROM public.account_sync_items
      WHERE user_id = p_user_id AND entity_type = kind AND NOT deleted
    LOOP
      IF NOT (new_map ? entity_key) THEN
        UPDATE public.account_sync_state SET revision = revision + 1, updated_at = now()
          WHERE user_id = p_user_id RETURNING revision INTO state_revision;
        INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
          VALUES(p_user_id,kind,entity_key,state_revision,NULL,true,now())
        ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
          revision=EXCLUDED.revision,payload=NULL,deleted=true,updated_at=now();
      END IF;
    END LOOP;
    FOR entity_key, new_item IN SELECT key, value FROM jsonb_each(new_map) LOOP
      IF NOT EXISTS (
        SELECT 1 FROM public.account_sync_items
        WHERE user_id=p_user_id AND entity_type=kind AND entity_id=entity_key
          AND NOT deleted AND payload=new_item
      ) THEN
        UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
          WHERE user_id=p_user_id RETURNING revision INTO state_revision;
        INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
          VALUES(p_user_id,kind,entity_key,state_revision,new_item,false,now())
        ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
          revision=EXCLUDED.revision,payload=EXCLUDED.payload,deleted=false,updated_at=now();
      END IF;
    END LOOP;
  END LOOP;

  -- journals は日付等のキー単位で管理する。
  new_map := CASE WHEN jsonb_typeof(p_data->'journals')='object' THEN p_data->'journals' ELSE '{}'::jsonb END;
  FOR entity_key, old_item IN
    SELECT entity_id,payload FROM public.account_sync_items
    WHERE user_id=p_user_id AND entity_type='journals' AND NOT deleted
  LOOP
    IF NOT (new_map ? entity_key) THEN
      UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
        WHERE user_id=p_user_id RETURNING revision INTO state_revision;
      INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
        VALUES(p_user_id,'journals',entity_key,state_revision,NULL,true,now())
      ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
        revision=EXCLUDED.revision,payload=NULL,deleted=true,updated_at=now();
    END IF;
  END LOOP;
  FOR entity_key,new_item IN SELECT key,value FROM jsonb_each(new_map) LOOP
    IF NOT EXISTS (SELECT 1 FROM public.account_sync_items WHERE user_id=p_user_id
      AND entity_type='journals' AND entity_id=entity_key AND NOT deleted AND payload=jsonb_build_object('value',new_item)) THEN
      UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
        WHERE user_id=p_user_id RETURNING revision INTO state_revision;
      INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
        VALUES(p_user_id,'journals',entity_key,state_revision,jsonb_build_object('value',new_item),false,now())
      ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
        revision=EXCLUDED.revision,payload=EXCLUDED.payload,deleted=false,updated_at=now();
    END IF;
  END LOOP;

  settings_payload := jsonb_build_object(
    'settings', COALESCE(p_data->'settings','{}'::jsonb),
    'subjects', COALESCE(p_data->'subjects','[]'::jsonb),
    'dailyGoal', COALESCE(p_data->'dailyGoal','60'::jsonb),
    'weeklyGoal', COALESCE(p_data->'weeklyGoal','10'::jsonb),
    'bestStreak', COALESCE(p_data->'bestStreak','0'::jsonb)
  );
  IF NOT EXISTS (SELECT 1 FROM public.account_sync_items WHERE user_id=p_user_id
    AND entity_type='settings' AND entity_id='main' AND NOT deleted AND payload=settings_payload) THEN
    UPDATE public.account_sync_state SET revision=revision+1,updated_at=now()
      WHERE user_id=p_user_id RETURNING revision INTO state_revision;
    INSERT INTO public.account_sync_items(user_id,entity_type,entity_id,revision,payload,deleted,updated_at)
      VALUES(p_user_id,'settings','main',state_revision,settings_payload,false,now())
    ON CONFLICT(user_id,entity_type,entity_id) DO UPDATE SET
      revision=EXCLUDED.revision,payload=EXCLUDED.payload,deleted=false,updated_at=now();
  END IF;
END;
$$;

CREATE OR REPLACE FUNCTION public.account_sync_legacy_trigger()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = public, pg_temp AS $$
BEGIN
  IF TG_OP='DELETE' THEN
    RETURN OLD;
  END IF;
  IF TG_OP='UPDATE' AND NEW.data IS NOT DISTINCT FROM OLD.data THEN
    RETURN NEW;
  END IF;
  PERFORM public.account_sync_import_legacy(NEW.user_id,NEW.data);
  RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS user_data_account_sync_import ON public.user_data;
CREATE TRIGGER user_data_account_sync_import
AFTER INSERT OR UPDATE OF data ON public.user_data
FOR EACH ROW EXECUTE FUNCTION public.account_sync_legacy_trigger();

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
  IF p_since_revision IS NULL OR p_since_revision<0 OR p_limit IS NULL OR p_limit<1 OR p_limit>200 THEN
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
DECLARE current_payload jsonb;
DECLARE current_deleted boolean;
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
    SELECT payload,deleted,updated_at INTO current_payload,current_deleted,current_updated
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

REVOKE ALL ON FUNCTION public.account_sync_import_legacy(uuid,jsonb) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.account_sync_legacy_trigger() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.get_account_sync_revision() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.get_account_sync_changes(bigint,integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.apply_account_sync_changes(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_account_sync_revision() TO authenticated;
GRANT EXECUTE ON FUNCTION public.get_account_sync_changes(bigint,integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.apply_account_sync_changes(jsonb) TO authenticated;

-- 既存クラウドデータを一度だけ同期項目へ移行する。既存行は変更・削除しない。
DO $$
DECLARE r record;
BEGIN
  FOR r IN SELECT user_id,data FROM public.user_data LOOP
    PERFORM public.account_sync_import_legacy(r.user_id,r.data);
  END LOOP;
END;
$$;

COMMIT;
