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


## ヒントページ・管理者報告・セキュリティ確認（2026-12-17）
- `index.html` に「ヒント」ページを追加。基本操作、主要機能、FAQ、管理者への報告フォームを掲載。
- 報告機能はログイン必須。`username-auth` Edge Function経由で送信し、DBの `admin_reports` に保存する。利用者は自分の報告一覧を直接読めず、管理者APIだけが一覧・状態更新できる。
- 報告は24時間あたり5件、件名60文字、本文10〜2000文字。SQLは `supabase/admin_reports_migration.sql` を一度実行する。
- 管理者一覧では自分自身と他の管理者の停止ボタンを表示しない。サーバー側の自己停止・管理者停止拒否も維持する。
- `username-auth/index.ts` のJWT検証を共通化。Edge Functionは `admin_reports` テーブルへのアクセスをservice_roleで行い、ブラウザにservice_role keyを渡さない。
- デプロイ順：`admin_reports_migration.sql` 実行後、最新版 `supabase/functions/username-auth/index.ts` をDashboardの `username-auth` に全置換してDeploy。続いてGitHub Pagesを再読み込み。
- ログインセッションは現在localStorageに保存される。XSSが成立するとrefresh token窃取につながるため、CSP強化とHttpOnly Cookie等の方式は将来の重要課題。ただし静的GitHub PagesだけではHttpOnly Cookieを自前発行できず、認証基盤の設計変更が必要。
- HTMLのCSPは `unsafe-inline` をscript/styleに許可している。単一HTML内のインラインコード維持のためだが、XSS耐性を弱める。nonce/hash化または外部JS/CSS分離が必要。
- 現行の公開Publishable keyはクライアント公開前提であり秘密情報ではない。Secret/service_role keyとJWT_PRIVATE_JWKはEdge Function Secrets以外へ出さない。
- DBの各ユーザーデータテーブルはRLSを使用。独自JWTの `sub` とPostgREST `auth.uid()` の整合は、フレンド・共有・クラウド保存の実アクセスで継続確認する。
- 追加監査候補：ユーザー入力JSONのサイズ上限、グループ招待コード参加の濫用対策、プロフィール検索の列挙対策、報告内容の個人情報取り扱い、管理者監査ログの閲覧・保管運用。


## フレンド・グループ画面の再構成（2026-12-17）
- フレンド申請カードは表示名とユーザーIDを併記する。プロフィール取得に失敗した場合は「ユーザー」とだけ表示せず、申請者ID末尾を表示して申請を区別できるようにする。
- supabase/group_social_details_migration.sql は、保留中の申請相手のプロフィール取得、グループ参加者によるメンバー名簿取得、グループ学習ランキングの修正を行う。プロフィール取得RPCは申請相手または同じグループの参加者に限定し、メール・学習メモ等は返さない。
- グループランキング旧関数は、グループメンバーであってもフレンド関係にないユーザーの学習時間を除外していた。新関数は同じグループのメンバーで、かつ学習時間共有を許可したユーザーを集計する。ブロック関係は引き続き除外する。
- グループカードから専用詳細ページへ移動できる。詳細ページはメンバー数、作成者、作成日、招待コード、メンバー一覧、役割、共有状態、直近7日/30日/累計ランキングを表示する。
- 「プロフィール・公開設定」「クラウドバックアップ」は「設定・データ管理」に移動。ログインしていない場合はログインページへの案内を表示する。フレンドページには申請・共有・グループ管理を残す。
- HTML変更のみならGitHub Pagesへの反映でよい。今回追加のRPCを有効化するには supabase/group_social_details_migration.sql をSupabase SQL Editorで一度実行する。Edge Functionの再Deployは不要。


## 目標カード・グループ共有管理（2026-12-17）
- ダッシュボードの「今日の目標」カードはクリック／Enter／Spaceで設定ページへ移動し、「学習目標」カードまでスクロールする。
- フレンド申請の受信・送信カードには表示名、ユーザーID、ユーザーID末尾を併記し、プロフィール取得に失敗した場合も申請者ID末尾で区別できる。
- 新規プロフィールの `share_stats` 初期値はオン。既存プロフィールの値は変更しない。既存ユーザーのオフ設定を本人の意思として保護するため。
- `supabase/group_share_controls_migration.sql` は `group_members.share_stats_override` を追加する。NULLは本人設定、TRUE/FALSEは当該グループ内のみのオーナー強制設定。
- 同SQLは `set_group_member_share_override` RPCを追加し、DB側でグループオーナー権限と対象メンバー所属を検証する。フロントエンドの表示制御だけに依存しない。
- `get_group_ranking` はグループ内の有効共有設定（override優先、NULLならprofiles.share_stats）を参照する。フレンド共有にはグループの上書き設定を適用しない。
- 強制オンにしたメンバーは本人の端末で「設定」→「学習時間を共有用に同期」を実行するとランキングに反映される。プロフィール共有がオフでもグループ内強制オンがある場合は同期を許可する。共有設定をオフにしても、強制オン中の共有集計は削除しない。
- 新しいSQL移行をSupabase SQL Editorで一度実行する必要がある。Edge Functionの変更はないため再Deploy不要。
