-- 日別学習タイムライン共有用カラム
ALTER TABLE public.study_daily_stats
  ADD COLUMN IF NOT EXISTS time_ranges jsonb NOT NULL DEFAULT '[]'::jsonb;

-- 既存データのNULL・不正値を配列へ正規化
UPDATE public.study_daily_stats
SET time_ranges = '[]'::jsonb
WHERE time_ranges IS NULL OR jsonb_typeof(time_ranges) <> 'array';
