# 保守メモ

## 管理者アカウント管理（2026-12-17）
- `supabase/admin_management_migration.sql` をSupabase SQL Editorで一度実行し、`app_users.is_admin` / `is_disabled` と管理操作監査ログを追加する。
- 初回管理者はSQL Editorから既存ユーザーを指定して昇格する。ユーザー名を正確に指定し、更新対象が1件であることを先にSELECTで確認する。ブラウザ側から管理者権限を付与するAPIは設けない。
- Edge FunctionはSupabase Auth JWKSでBearer JWTを検証し、DB上の `is_admin=true` と `is_disabled=false` を毎回確認する。フロントエンドの表示制御は認可の代替ではない。
- パスワード再設定時はPBKDF2-SHA256でハッシュ化し、全refresh sessionを失効させる。既に発行済みのaccess JWTは最長15分有効なため、即時失効ではない。
- アカウント停止時はログイン・refreshを拒否し、refresh sessionも失効させる。既存access JWTは最長15分有効。管理者アカウントと自分自身は停止できない。
- 管理操作は `admin_audit_logs` に記録し、パスワードやトークンは記録しない。
- アカウント削除は関連データのcascade影響が大きいため未実装。停止／再開で対応する。
- Edge Functionの更新後はDashboardで `username-auth` を再Deployする。Verify JWTは従来どおりOFF（関数内でJWT検証）。JWT Signing KeysのRotateや削除は不要。
