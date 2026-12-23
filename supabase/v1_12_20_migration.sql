-- v1.12.20: 塾時間を学習記録本体と分離して保持する。
-- 設定をオンからオフへ戻した際、共有ランキングに塾時間だけが残る問題を防ぐ。
BEGIN;
ALTER TABLE public.study_daily_stats
  ADD COLUMN IF NOT EXISTS juku_seconds integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS time_ranges jsonb NOT NULL DEFAULT '[]'::jsonb;
ALTER TABLE public.group_members
  ADD COLUMN IF NOT EXISTS share_stats_override boolean;
DO $migration$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conrelid = 'public.study_daily_stats'::regclass
      AND conname = 'study_daily_stats_juku_seconds_check'
  ) THEN
    ALTER TABLE public.study_daily_stats
      ADD CONSTRAINT study_daily_stats_juku_seconds_check
      CHECK (juku_seconds >= 0 AND juku_seconds <= 86400);
  END IF;
END
$migration$;
-- 本人共有が有効な旧行はtime_rangesのjuku区間から秒数を復元する。
-- グループ強制共有のみの旧行はtime_rangesが非公開なので、共有強制対象に限り
-- 旧subject_secondsの「塾」を移行値として扱う。通常の教科「塾」は誤認しない。
UPDATE public.study_daily_stats AS stats
SET juku_seconds = LEAST(
  stats.total_seconds, 86400,
  GREATEST(0, CASE
    WHEN EXISTS (
      SELECT 1
      FROM jsonb_array_elements(
        CASE WHEN jsonb_typeof(stats.time_ranges)='array' THEN stats.time_ranges ELSE '[]'::jsonb END
      ) AS item(value)
      WHERE item.value->>'kind'='juku'
    ) THEN (
      SELECT ROUND(COALESCE(SUM(GREATEST(0,EXTRACT(EPOCH FROM (
        (item.value->>'end_at')::timestamptz-(item.value->>'start_at')::timestamptz
      )))),0))::integer
      FROM jsonb_array_elements(
        CASE WHEN jsonb_typeof(stats.time_ranges)='array' THEN stats.time_ranges ELSE '[]'::jsonb END
      ) AS item(value)
      WHERE item.value->>'kind'='juku'
        AND item.value->>'start_at' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
        AND item.value->>'end_at' ~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T'
    )
    WHEN EXISTS (
      SELECT 1 FROM public.group_members gm
      WHERE gm.user_id=stats.user_id AND gm.share_stats_override IS TRUE
    )
     AND stats.subject_seconds ? '塾'
     AND (stats.subject_seconds->>'塾') ~ '^[0-9]+([.][0-9]+)?$'
    THEN ROUND((stats.subject_seconds->>'塾')::numeric)::integer
    ELSE 0
  END)
)
WHERE stats.juku_seconds=0;
COMMIT;
