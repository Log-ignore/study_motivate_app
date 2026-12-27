-- Study Motivate v1.12.124: 共有ホワイトボード容量制約の整合
-- アプリ側の上限および merge_group_whiteboard RPC と同じ8MiBに統一します。
-- 既存のboard_dataは変更・削除しません。
BEGIN;

ALTER TABLE public.group_whiteboards
  DROP CONSTRAINT IF EXISTS group_whiteboards_board_data_check1;

ALTER TABLE public.group_whiteboards
  ADD CONSTRAINT group_whiteboards_board_data_check1
  CHECK (
    jsonb_typeof(board_data) = 'object'
    AND pg_column_size(board_data) <= 8388608
  );

COMMENT ON CONSTRAINT group_whiteboards_board_data_check1
  ON public.group_whiteboards
  IS '共有ホワイトボードのJSONBデータは8MiB以下';

COMMIT;
