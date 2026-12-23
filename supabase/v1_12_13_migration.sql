-- Study Motivate v1.12.13
-- 共有ホワイトボードのboard_data上限を、RPC・マージトリガーの上限2MiBに統一する。
-- 既存データは変更・削除しない。制約のみを500KBから2MiBへ拡張する。
BEGIN;

ALTER TABLE public.group_whiteboards
  DROP CONSTRAINT IF EXISTS group_whiteboards_board_data_check1;

ALTER TABLE public.group_whiteboards
  ADD CONSTRAINT group_whiteboards_board_data_check1
  CHECK (pg_column_size(board_data) <= 2097152);

COMMIT;
