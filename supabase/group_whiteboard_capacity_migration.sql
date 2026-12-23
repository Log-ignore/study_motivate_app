-- Study Motivate 共有ホワイトボード容量拡大
-- 既存の500,000バイト制約を8MiBへ拡大します。既存データは変更・削除しません。
BEGIN;
ALTER TABLE public.group_whiteboards
  DROP CONSTRAINT IF EXISTS group_whiteboards_board_data_check1;
ALTER TABLE public.group_whiteboards
  ADD CONSTRAINT group_whiteboards_board_data_check1
  CHECK (
    jsonb_typeof(board_data) = 'object'
    AND pg_column_size(board_data) <= 8388608
  );
COMMENT ON CONSTRAINT group_whiteboards_board_data_check1 ON public.group_whiteboards
  IS '共有ホワイトボードのJSONBデータは8MiB以下';
COMMIT;
