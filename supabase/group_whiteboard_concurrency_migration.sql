-- Study Motivate 共有ホワイトボードの同時編集競合対策
-- Supabase SQL Editorで一度実行してください。
-- 既存のgroup_whiteboardsテーブル・RLSポリシーは維持し、保存をDB内で原子的に統合します。

CREATE OR REPLACE FUNCTION public.merge_whiteboard_jsonb(a jsonb, b jsonb)
RETURNS jsonb
LANGUAGE plpgsql
IMMUTABLE
SET search_path = public
AS $function$
DECLARE
  reset_time numeric;
  reset_revision numeric;
  merged_notes jsonb;
  merged_strokes jsonb;
BEGIN
  IF COALESCE(a->>'schemaVersion','') <> '2' THEN
    RETURN jsonb_set(COALESCE(b,'{}'::jsonb),'{schemaVersion}','2'::jsonb,true);
  END IF;

  reset_revision := GREATEST(COALESCE(NULLIF(a->>'resetUpdatedAt','')::numeric,0),COALESCE(NULLIF(b->>'resetUpdatedAt','')::numeric,0));
  IF COALESCE(NULLIF(a->>'resetUpdatedAt','')::numeric,0) >= COALESCE(NULLIF(b->>'resetUpdatedAt','')::numeric,0) THEN
    reset_time := COALESCE(NULLIF(a->>'resetAt','')::numeric,0);
  ELSE
    reset_time := COALESCE(NULLIF(b->>'resetAt','')::numeric,0);
  END IF;

  SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'), '[]'::jsonb)
    INTO merged_notes
  FROM (
    SELECT DISTINCT ON (COALESCE(item->>'id', md5(item::text)))
      item
    FROM (
      SELECT value AS item FROM jsonb_array_elements(COALESCE(a->'notes','[]'::jsonb))
      UNION ALL
      SELECT value AS item FROM jsonb_array_elements(COALESCE(b->'notes','[]'::jsonb))
    ) all_items
    WHERE reset_time = 0 OR COALESCE(NULLIF(item->>'updatedAt','')::numeric,0) > reset_time
    ORDER BY
      COALESCE(item->>'id', md5(item::text)),
      COALESCE(NULLIF(item->>'updatedAt','')::numeric,0) DESC
  ) picked;

  SELECT COALESCE(jsonb_agg(item ORDER BY item->>'id'), '[]'::jsonb)
    INTO merged_strokes
  FROM (
    SELECT DISTINCT ON (COALESCE(item->>'id', md5(item::text)))
      item
    FROM (
      SELECT value AS item FROM jsonb_array_elements(COALESCE(a->'strokes','[]'::jsonb))
      UNION ALL
      SELECT value AS item FROM jsonb_array_elements(COALESCE(b->'strokes','[]'::jsonb))
    ) all_items
    WHERE reset_time = 0 OR COALESCE(NULLIF(item->>'createdAt','')::numeric,0) > reset_time
    ORDER BY
      COALESCE(item->>'id', md5(item::text)),
      COALESCE(NULLIF(item->>'createdAt','')::numeric,0) DESC
  ) picked;

  RETURN jsonb_build_object(
    'notes', merged_notes,
    'strokes', merged_strokes,
    'resetAt', reset_time,
    'resetUpdatedAt', reset_revision,
    'space', COALESCE(b->'space', a->'space', jsonb_build_object('width',0,'height',0))
  );
END;
$function$;

-- 古いタブや旧バージョンから直接UPSERTされた場合も、既存データを丸ごと上書きしない。
CREATE OR REPLACE FUNCTION public.guard_group_whiteboard_merge()
RETURNS trigger
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $function$
BEGIN
  NEW.board_data := public.merge_whiteboard_jsonb(OLD.board_data, NEW.board_data);
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS group_whiteboards_merge_before_update ON public.group_whiteboards;
CREATE TRIGGER group_whiteboards_merge_before_update
BEFORE UPDATE OF board_data ON public.group_whiteboards
FOR EACH ROW
EXECUTE FUNCTION public.guard_group_whiteboard_merge();

CREATE OR REPLACE FUNCTION public.merge_group_whiteboard(
  p_group_id uuid,
  p_board_data jsonb,
  p_updated_by uuid
)
RETURNS public.group_whiteboards
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = public
AS $function$
DECLARE
  saved public.group_whiteboards;
BEGIN
  INSERT INTO public.group_whiteboards (group_id, board_data, updated_by)
  VALUES (p_group_id, COALESCE(p_board_data, '{}'::jsonb), p_updated_by)
  ON CONFLICT (group_id) DO UPDATE
    SET board_data = public.merge_whiteboard_jsonb(
          public.group_whiteboards.board_data,
          EXCLUDED.board_data
        ),
        updated_by = EXCLUDED.updated_by,
        updated_at = now()
  RETURNING * INTO saved;

  RETURN saved;
END;
$function$;

REVOKE ALL ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.merge_whiteboard_jsonb(jsonb,jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.merge_group_whiteboard(uuid,jsonb,uuid) TO authenticated;
