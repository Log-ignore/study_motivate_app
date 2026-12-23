-- Study Motivate: 全体お知らせを一般ユーザーにも表示するための権限修正
-- 既存のユーザー別お知らせ・既読機能のポリシーは変更しません。
-- 再実行可能にするため、この移行で追加する2つのポリシーのみを作り直します。

DROP POLICY IF EXISTS app_notices_select_global_and_own ON public.app_notices;
CREATE POLICY app_notices_select_global_and_own
  ON public.app_notices
  FOR SELECT
  TO authenticated
  USING (user_id IS NULL OR user_id = auth.uid());

DROP POLICY IF EXISTS app_notices_select_global_anon ON public.app_notices;
CREATE POLICY app_notices_select_global_anon
  ON public.app_notices
  FOR SELECT
  TO anon
  USING (user_id IS NULL);

GRANT SELECT ON TABLE public.app_notices TO authenticated, anon;
