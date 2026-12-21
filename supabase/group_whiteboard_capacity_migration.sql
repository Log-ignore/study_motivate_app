-- Study Motivate 共有ホワイトボード容量拡大
-- 既存の500,000バイト制約を2MiBへ拡大します。既存データは変更・削除しません。
BEGIN;
ALTER TABLE public.group_whiteboards
  DROP CONSTRAINT IF EXISTS group_whiteboards_board_data_check1;
ALTER TABLE public.group_whiteboards
  ADD CONSTRAINT group_whiteboards_board_data_check1
  CHECK (
    jsonb_typeof(board_data) = 'object'
    AND pg_column_size(board_data) <= 2097152
  );
COMMENT ON CONSTRAINT group_whiteboards_board_data_check1 ON public.group_whiteboards
  IS '共有ホワイトボードのJSONBデータは2MiB以下';
COMMIT;
