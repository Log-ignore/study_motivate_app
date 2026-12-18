-- Study Motivate v1.12.2 migration
-- Fix PostgREST upsert conflict inference for app_notices.source_key.
-- Safe to run after v1.12.0 migration and safe to rerun.
BEGIN;

-- A partial unique index (WHERE source_key IS NOT NULL) is not inferred by
-- ON CONFLICT (source_key) without a matching predicate. Postgres ordinary
-- UNIQUE indexes already allow multiple NULL values, so the predicate is
-- unnecessary and prevents mention/scheduled-notice upserts from working.
DROP INDEX IF EXISTS public.app_notices_source_key_uidx;
CREATE UNIQUE INDEX app_notices_source_key_uidx
  ON public.app_notices(source_key);

COMMIT;
