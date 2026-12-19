-- v1.12.20: 塾時間を学習記録本体と分離して保持する。
-- 設定をオンからオフへ戻した際、共有ランキングに塾時間だけが残る問題を防ぐ。
BEGIN;
ALTER TABLE public.study_daily_stats
  ADD COLUMN IF NOT EXISTS juku_seconds integer NOT NULL DEFAULT 0;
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
-- 旧形式の教科別「塾」時間を専用列へ移す。total_secondsはこの段階では変更せず、
-- 新クライアントの同期時に旧塾時間分を差し引いて再計算する。
UPDATE public.study_daily_stats
SET juku_seconds = LEAST(
  total_seconds, 86400,
  GREATEST(0, CASE
    WHEN subject_seconds ? '塾'
     AND (subject_seconds->>'塾') ~ '^[0-9]+([.][0-9]+)?$'
    THEN ROUND((subject_seconds->>'塾')::numeric)::integer
    ELSE 0
  END)
)
WHERE juku_seconds = 0
  AND jsonb_typeof(subject_seconds) = 'object'
  AND subject_seconds ? '塾';
COMMIT;
