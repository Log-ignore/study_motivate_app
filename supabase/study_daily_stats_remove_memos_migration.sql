-- 共有用学習タイムラインに保存済みの学習メモを削除します。
-- 新しいクライアントはメモを共有データへ送信しません。
-- 既存の共有データからもメモを除去し、日別・教科別の学習時間と時間帯だけを残します。

BEGIN;

UPDATE public.study_daily_stats AS stats
SET time_ranges = COALESCE((
  SELECT jsonb_agg(
    CASE
      WHEN jsonb_typeof(item.value->'ranges') = 'array' THEN
        jsonb_set(
          item.value - 'note',
          '{ranges}',
          COALESCE((
            SELECT jsonb_agg(range_item.value - 'note' ORDER BY range_item.ordinality)
            FROM jsonb_array_elements(item.value->'ranges')
              WITH ORDINALITY AS range_item(value, ordinality)
          ), '[]'::jsonb)
        )
      ELSE item.value - 'note'
    END
    ORDER BY item.ordinality
  )
  FROM jsonb_array_elements(stats.time_ranges)
    WITH ORDINALITY AS item(value, ordinality)
), '[]'::jsonb)
WHERE jsonb_typeof(stats.time_ranges) = 'array'
  AND EXISTS (
    SELECT 1
    FROM jsonb_array_elements(stats.time_ranges) AS item(value)
    WHERE item.value ? 'note'
       OR (
         jsonb_typeof(item.value->'ranges') = 'array'
         AND EXISTS (
           SELECT 1
           FROM jsonb_array_elements(item.value->'ranges') AS range_item(value)
           WHERE range_item.value ? 'note'
         )
       )
  );

COMMIT;
