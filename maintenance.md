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


## グループチャット・共有タイマー・プロフィール・管理者再認証（2026-12-17）
- `supabase/group_chat_timer_profile_migration.sql` をSupabase SQL Editorで一度実行する。グループチャット、共有タイマー、プロフィール閲覧RPCを作成する。共有上書き列・RPC・ランキング関数も冪等に含めているため、先行の `group_share_controls_migration.sql` が未実行でもこの移行で補完される。
- `group_messages` はグループメンバーのみSELECT/INSERT可能。送信者IDはログインユーザーと一致する必要があり、メッセージは2000文字以内。表示時はHTMLエスケープする。
- `group_shared_timers` はグループごとに1行。状態遷移は `update_group_shared_timer` RPC内で行ロック（SELECT FOR UPDATE）して処理し、複数メンバーの同時操作による経過時間の上書きを防ぐ。クライアントからの直接INSERT/UPDATE権限は付与しない。画面は5秒ごとにサーバー状態を取得し、表示は毎秒更新する。
- グループ詳細ページにチャットと共有タイマーを配置。グループ画面を離れたらポーリング用intervalを解除し、画面滞在中だけ更新する。
- `get_public_profile(uuid,uuid)` は本人・承認済みフレンド・同一グループのメンバーに限定してプロフィールを返す。学習統計は本人設定を基本とし、グループ経由の閲覧ではそのグループの `share_stats_override` を優先する。教材名・学習メモ・ページ範囲は返さない。
- 受信・送信フレンド申請カード、フレンドカード、グループメンバーカード、グループチャットの送信者名からプロフィール画面へ移動可能。プロフィールは累計・直近7日・日別・教科別のダッシュボード表示。共有OFF時は統計を表示しない。戻る操作は元のフレンド／グループ画面へ戻す。
- ダッシュボードに所属グループ一覧を追加。フレンドページでは「グループの追加・招待」と「所属グループ一覧」を別カードに分離。
- 管理者アカウント管理と管理者向け報告一覧を設定ページへ移動。管理者一覧取得・報告一覧取得・報告状態変更・アカウント停止／再開・パスワード再設定は、Edge Functionの `admin_confirm_password` で管理者パスワードを再確認して発行する5分有効の専用トークンが必要。トークンはメモリ内だけに保持し、localStorageへ保存しない。
- Edge Function最新版は `supabase/functions/username-auth/index.ts`。この更新は必ずSupabase Dashboardの `username-auth` に全置換して再Deployする。Verify JWTはOFFのまま。JWT鍵やSecretsの変更は不要。
- デプロイ前のHTMLだけではチャット・タイマー・プロフィールRPCは動作しない。SQL実行後にEdge Function再Deployを行い、GitHub Pagesを再読み込みする。
- 実環境の複数ユーザー同時操作、RLS、プロフィールの共有ON/OFF、管理者パスワード再確認の動作試験は未完了。テストアカウント2つ以上で確認する。

## 2026-12-17 UI・通知機能拡張（v1.2.0）

- ヘッダーに日本時間の現在時刻（HH:MM:SS）を1秒間隔で表示。
- タスクに `scope`（学習範囲）を追加。旧タスクは未設定として扱い、教材名と範囲を一覧・ダッシュボードへ表示。
- 優先度バッジを色・サイズ・太字で強調。
- モバイル幅でヘッダー、ナビ、タスク、フォーム、カレンダーを再配置。
- 教材に `type: "paper" | "digital"` を追加。デジタル教材は総ページ数を0としてページ範囲入力を無効化し、ユニット名と `doneUnits` で進捗を管理する。既存教材は紙教材として扱う。
- 表示テーマは `data.settings.theme` に `light` / `dark` / `device` を保存。deviceはprefers-color-schemeに追従。
- 学習カレンダーは年別ヒートマップと月別7列表示を切り替える。日付クリックの詳細表示は両方で共通。
- 教科配列の先頭に「全教科」を補完。旧v1・v2データとクラウド復元データにも補完する。
- `app-status.json` を45秒ごとに確認し、メンテナンス中または新バージョン公開をアプリ内バナーで通知。公開時はversionをAPP_VERSIONと合わせ、メンテナンス時はmaintenance=true/messageを設定する。
- `sw.js` はアプリ配下のService Worker。キャッシュ名はstudy-motivate-で始まるものに限定して削除し、同一オリジン上の他GitHub Pagesアプリのキャッシュを消さないこと。
- Push APIは `supabase/functions/push-notifications/index.ts`。購読情報は `push_subscriptions` に保存し、service_roleのみアクセス可能。送信は管理者パスワード再確認トークン必須。期限切れ購読(404/410)は自動削除。
- VAPID秘密鍵はEdge Function Secretsのみ。GitHubへコミットしない。公開鍵・秘密鍵は `vapid_keygen.html` でブラウザ内生成する。
- Push導入には `supabase/push_notifications_migration.sql` の実行、Edge Function `push-notifications` のデプロイ、Secrets `VAPID_PUBLIC_KEY` / `VAPID_PRIVATE_KEY` / `VAPID_SUBJECT` の設定が必要。
- Edge FunctionのVerify JWTはOFF。関数内でSupabase JWKSを用いて通常JWTと5分有効のadmin-step-up JWTを検証する。
- GitHub PagesはHTTPSが必要。iOSは対応OS・ブラウザのPWAインストール要件を満たす必要がある。通知許可はユーザー操作で取得する。

### 保守上の注意
- `app-status.json` のversionはindex.html内APP_VERSIONと一致させる。次回リリースでは両方を更新する。
- メンテナンス告知を出すときはapp-status.jsonのmaintenance=trueとmessageを設定し、作業完了後にfalseへ戻す。
- Push通知はユーザーが端末ごとに有効化した購読者にのみ届く。アプリ内更新バナーはログイン不要。
- VAPID鍵を再生成すると既存購読が無効になるため、鍵の再生成は避ける。


## アカウント画面再構成・学習時間自動同期（2026-12-17 / v1.2.1）
- サイドナビの「プロフィール」を「アカウント」に変更。未ログイン時はアカウント画面で新規登録・ログイン、ログイン時はプロフィール編集と共有設定を表示する。
- 新規登録フォームとログインフォームは独立させ、ユーザーID・パスワード入力欄を分離。新規登録のユーザーID欄には入力中の形式案内を表示する。
- ユーザーIDの有効形式は既存認証仕様どおり半角英小文字・数字・アンダースコアの3〜20文字。アンダースコアは使用可能だが必須ではない。大文字入力は登録時に小文字へ正規化する。
- フレンド画面から新規登録・ログインフォームを撤去。未ログイン時はアカウント画面への案内のみ表示する。
- 学習記録の保存・削除・インポート・クラウド復元などでローカル保存が成功すると、ログイン中かつ共有許可が有効な場合に共有用の日別・教科別学習集計を自動同期する。ログイン直後と共有設定をONにした直後も同期する。
- 自動同期は約1.8秒のデバウンスを設け、連続保存による過剰リクエストを抑制。同期中に追加更新があった場合は終了後に再同期する。同期失敗はコンソールに記録し、学習記録のローカル保存を巻き戻さない。
- 学習データ全体のクラウドバックアップ／復元は引き続き設定画面から手動実行。自動同期の対象はフレンド・グループ向けの学習時間集計であり、教材・メモ等の個人データは自動アップロードしない。
- 今回はHTML/ドキュメントのみ。Supabase SQL・Edge Functionの追加変更や再Deployは不要。
- 静的確認：JavaScript構文OK、HTML内ID重複なし、静的なDOM参照の未定義IDなし。ログイン・実機での同期完了はブラウザから要確認。


## 管理者タブ・登録時Push購読・自動通知（2026-12-17 / v1.2.2）
- 管理者専用ナビゲーション `adminNav` と `page-admin` を追加。`admin_status` のサーバー応答で管理者と確認できた場合のみ表示し、`showPage('admin')` 側でも非管理者の遷移を拒否する。既存の `adminPanel` を設定ページから移動し、アカウント管理・報告一覧・手動Push送信をまとめる。
- 新規登録フォームに `signupEnablePush` を追加。選択時は登録ボタンのユーザー操作中に `Notification.requestPermission()` を要求し、アカウント登録成功後にService Worker Push購読を登録する。通知許可拒否や購読失敗でアカウント登録自体を取り消さない。
- `enablePushNotifications(requestPermission=true)` とし、登録時は許可取得済み状態で呼び出す。既存ユーザー向け設定タブの手動有効化・解除UIは維持。
- カウントダウンタイマーは残り5分、1分、終了を一度ずつ `timer_event` としてEdge Functionへ送る。通知済み状態はタイマーセッション中に保持し、モード変更・リセット・新規計測時に初期化。Push購読がなければ許可済みService Workerのローカル通知へフォールバック。
- `timer_event` はログインJWTを検証し、対象ユーザー自身の `push_subscriptions` にのみ送信。イベント名は許可リストで固定し、クライアント任意の通知本文を受け付けない。タイマーはクライアント実行のため、ページ/ブラウザを完全終了した状態での発火は保証しない。
- `automation_broadcast` は `PUSH_AUTOMATION_SECRET` ヘッダー一致時のみ実行し、Web Push購読者全員へ送信。通常の利用者JWTだけでは呼び出せない。
- `.github/workflows/push-update-notifications.yml` は `app-status.json` の変更を監視。メンテナンス開始、メンテナンス終了、バージョン変更時にEdge Functionへ通知を依頼する。GitHub Actions Secret `PUSH_AUTOMATION_SECRET` とSupabase Edge Function Secret `PUSH_AUTOMATION_SECRET` の一致が必要。
- 今回のSupabase変更は既存 `push_subscriptions` テーブルを利用するためSQL追加なし。`push-notifications` Edge Functionの再DeployとSecret追加が必要。
- アップデート中通知の運用：作業開始時に `app-status.json` の `maintenance:true` をコミット。作業完了時に `maintenance:false` と新バージョンをコミット。開始・完了の各状態遷移を自動通知する。


## 通知予約・テンプレート・ホワイトボード（2026-12-17 / v1.2.3）
- 「送信テスト」テンプレートは管理者本人の購読端末だけに送信し、全利用者への誤送信を防止。予約通知では送信テストテンプレートを適用不可。
- 管理者一斉通知に定型テンプレート（リリース、メンテナンス開始、完了、送信テスト）と端末保存の独自テンプレートを追加。テンプレートは入力欄へ反映するだけで、送信前確認は従来どおり維持。
- 通知予約：'scheduled_push_notifications'をservice_role専用で管理。管理者step-up JWTで作成・一覧・取消を認証。予約日時は1分後〜365日、タイトル60文字、本文300文字。
- 'pg_cron'を毎分実行し、'pg_net'でEdge Function 'dispatch_scheduled'を呼び出す。Cron用秘密値はVaultで生成し、SQL結果をEdge Function Secret 'PUSH_CRON_SECRET'へ設定。Edge Functionは'claim_due_scheduled_push_notifications'の'FOR UPDATE SKIP LOCKED'により同時実行での二重取得を防止。送信失敗は5分後に最大3回まで再試行。
- 個人用ホワイトボードはlocalStorage保存、オフライン対応。グループ用は'group_whiteboards'とRLSでメンバー限定共有。10秒間隔で更新確認、オフライン編集は端末キャッシュに保留。DBトリガーで更新時刻をサーバー側設定。
- ホワイトボードは手描きストロークと付箋メモ（追加・ドラッグ移動・ダブルクリック編集・削除）、Undo、全消去を実装。ボードは最大100メモ・250ストローク・1ストローク2000点を目安に制限。
- オフライン状態表示をヘッダーに追加。Service Workerの既存ネットワーク優先・キャッシュフォールバックを利用。
- 学習タイマーは教科のみで開始可能。教材・ユニット・ページ範囲・メモは任意。ページを指定する場合のみ紙教材と開始／終了ページの入力を検証。
- 今回追加SQL：'supabase/whiteboard_scheduled_push_migration.sql'。既存'push_notifications_migration.sql'は再実行不要。Edge Function 'push-notifications'は最新版へ再Deployし、'PUSH_CRON_SECRET'を登録する。
- 静的検査：HTML内JS構文OK、ID重複なし、静的DOM参照の未定義なし。Supabase SQL・Cron・Push実配信・グループRLS・オフライン実機動作は未実行のため、SQL適用後に実機確認が必要。


## 1.3.0 追加仕様（2026-12-17）
- グループチャット画像はprivate Storage bucket `group-chat-images` に保存。5MB以下のJPEG/PNG/WebP/GIFのみ、グループ参加者のみ読み取り可能。署名URLは短期発行し、URL自体をDBへ保存しない。
- `app_notices` は全体向け告知（user_id NULL）と利用者個別通知を保持。管理者の報告返信は対象ユーザーの個別通知へ追加。
- `site_visits` はブラウザ生成のランダムIDをEdge FunctionでSHA-256化して保存。IPアドレスや生IDは保存しない。
- 活用度は直近30日以内にログイン訪問した利用者数÷登録アカウント総数。学習記録の共有設定に依存しない。
- 導入SQL: `supabase/social_notices_analytics_images_migration.sql`。Edge Function `username-auth` は最新版へ再Deployが必要。


## 1.3.1 全文監査・修正記録（2026-12-17）

### 修正
- `supabase/social_notices_analytics_images_migration.sql` のStorage INSERTポリシーで、ファイル名のドットを `[.]` で判定するよう変更。SQL文字列のバックスラッシュ解釈に依存せず、UUIDファイル名と許可拡張子（jpg/png/webp/gif）を検証する。
- `finishLogin()` 内の `trackSiteVisit()` を削除。直後の `showPage('account')` が同じ計測を行うため、ログイン1回で訪問回数が二重加算される状態を解消。
- `APP_VERSION`、`app-status.json`、`version.md`、Service Workerのキャッシュ名を1.3.1へ統一し、旧キャッシュを更新時に整理する。

### 既存機能の確認
- グループ画像：private Storage、5MB上限、JPEG/PNG/WebP/GIF限定、グループメンバー読取、短期署名URL、送信失敗時の画像削除を確認。
- 署名URLはSupabaseの `signedURL`／`signedUrl` の両形式と、絶対URL／相対パスを処理する。絶対URL判定の正規表現をNode.jsで個別検証済み。
- お知らせ：全体告知とユーザー個別通知を分離し、未ログイン時は全体告知のみ取得。既読情報はログイン時DB、ゲスト時localStorage。
- 報告返信：管理者step-up認証を要求し、返信を報告者本人の `app_notices` へ登録するRPCをservice_role経由で呼ぶ。
- アナリティクス：訪問者IDはブラウザ内ランダムUUIDをEdge FunctionでSHA-256化。IPはレート制限用にのみ利用し、訪問テーブルには保存しない。管理者分析RPCはservice_role専用。
- レスポンシブ：900px/760px/600px/480px/380pxのブレークポイント、グループチャットとタイマーの縦積み、タスク名・教科の横並びを確認。
- HTMLのID重複なし、静的な `$('<id>')` 参照の未定義なしを確認。

### 適用・実機確認が必要な事項
- 1.3.0のSQLをすでに実行していても、Storageポリシーを更新するため `supabase/social_notices_analytics_images_migration.sql` を再実行する。
- Supabaseの `username-auth` と `push-notifications` Edge Functionに現行GitHub版がDeployされていることを確認する。特に `push-notifications` は `claim_push_subscription` RPCを使う版が必要。GitHub更新だけではEdge Functionは更新されない。新SQLは既存の認証・管理者・グループ・通知・共有制御・ホワイトボード関連SQLの後に実行する。
- この環境からSupabase実DB・Storage・ブラウザ複数端末での動作は実行できていない。画像アップロード、メンバー外アクセス拒否、報告返信通知、分析値、スマートフォン表示は実機確認が必要。

## 1.3.0 セキュリティ・導入上の注意
- 新規SQL `supabase/social_notices_analytics_images_migration.sql` は、既存の認証・管理者・グループ・プッシュ通知・グループ詳細・共有制御・ホワイトボード関連SQLを適用した後に実行する。特にこのSQLは `get_group_ranking` を最終定義し、`share_stats_override` を反映する。これより後に古い `group_social_details_migration.sql` を再実行すると古いランキング関数に戻るため、再実行しない。
- 新SQLは管理者監査ログの操作種別を拡張し、報告返信・お知らせ公開を許可する。返信のDB更新と個人宛てお知らせ作成は `admin_reply_to_report` RPC内で同一トランザクションとして実行する。
- プッシュ購読の所有者確認は `claim_push_subscription` RPCで原子的に実行する。別アカウントが登録済みのendpointを上書きできない。
- `site_visits` はlocalStorageのランダムIDをEdge FunctionでSHA-256化して日別集計する。IPアドレス・生IDは保存しない。訪問者数はブラウザ単位の概算で、ストレージ消去や別ブラウザは別訪問者として数える。活用度は停止アカウントを除く登録者のうち、直近30日にログイン状態で訪問した割合。
- `username-auth` と `push-notifications` のEdge Functionは最新版へ再Deployする。どちらもDashboardのVerify JWTをOFFにし、関数内部で独自JWT/管理者step-upまたは専用秘密ヘッダーを検証する。リポジトリの `supabase/config.toml` にも両設定を記録。
- グループ画像は非公開Storage bucket `group-chat-images` に保存し、UUIDパス・メンバーRLS・MIME/5MB制限を適用。署名URLは10分で失効。SVG/HTMLは許可しない。
- JSON/クラウド復元ではネストした教材・ユニット・タスク・記録・テスト範囲を検証し、5MBを超えるJSONは拒否する。HTMLへ出力するユーザー由来文字列は `esc()` でエスケープする。
- Edge FunctionのJSON本文は16KB上限。訪問計測はIPハッシュ単位で15分20回に制限する。
- 静的監査ではHTML ID重複、静的DOM参照漏れ、JS構文エラーは検出されなかった。Supabase実環境のSQL適用・Storage RLS・Edge Function配信・Cron/通知配信は別途実機確認が必要。


## 1.3.3 実装・監査記録（2026-12-17）

### UI・機能
- 通知テンプレートは release / complete / test の3種類。maintenance-startは削除。release本文は `APP_VERSION` から `ver.1.3.3` 形式で生成。
- グループ作成・招待・一覧を独立した `page-groups` に移動し、フレンド画面はフレンド機能に限定。
- ログイン状態に応じてフレンド／グループのゲスト案内と本体を切替。ログイン済みでフレンド案内が残らないことを確認。
- 共有範囲の説明を新規登録画面と設定画面へ配置し、フレンド画面から削除。
- ダッシュボードの今日の学習時間と目標カードの説明重複を解消し、「今日の予定」を「学習計画」に統一。
- ホワイトボードは最大82vh/960px（モバイルは75vh/70vh）、coalesced pointer eventsとquadraticCurveToで線を平滑化。ストローク上限2000点は維持。
- ファビコンは `fa/favion_new.png` を参照。

### Presence・プライバシー
- 新規SQL `supabase/presence_migration.sql` は `user_presence` を作成し、直接のテーブル権限を `anon` / `authenticated` から剥奪。書込み・読取りはSecurity Definer RPCのみ。
- `touch_user_presence` と `clear_user_presence` は `auth.uid()` の本人行だけを操作。
- `get_visible_user_presence` は本人、承認済みフレンド、同一グループメンバーに状態を返す。管理者は管理者アカウント一覧の用途に限り全ユーザーの状態を取得できる。照会ID数は最大500件。
- ブラウザは45秒ごと、タブ復帰時、ネットワーク復帰時に更新。120秒以内のheartbeatをオンラインと判定。ログアウト時は自分の行を削除。
- ブラウザを強制終了した場合は削除できないため、120秒後に自動的にオフライン扱いになる。

### 適用
- Supabase SQL Editorで `supabase/presence_migration.sql` を一度実行。
- Edge Functionの変更は不要。既存の独自JWTに含まれる `sub` を `auth.uid()` として利用する。
- ファビコンは `fa/favion_new.png` を使用。`APP_VERSION` / `app-status.json` / `version.md` / Service Workerを1.3.4に統一。


## 1.3.4 UI・通知・オンライン表示修正（2026-12-17）
- `index.html` の通知テンプレートはリリース／メンテナンス終了／送信テストの3種類に統一。メンテナンス開始テンプレートを選択肢から除去。送信テストは既存の管理者本人向け送信制御を維持。
- サイドバーは主要機能を常時表示し、テスト対策・学習分析・ヘルプ・設定を「その他の機能」に格納。グループは独立タブとして維持。
- ダッシュボードの目標カードを「目標達成率」に変更し、学習時間合計と目標進捗の役割を明確化。
- 学習状況共有の説明文をアカウント新規登録画面と設定画面で統一。フレンド画面には共有説明を置かない。
- ホワイトボードを画面幅に合わせて拡張し、高さを増加。ポインター移動の間引き閾値を下げ、細かな入力を保持しやすくした。
- フレンド・グループのオンライン表示を維持し、管理者アカウント一覧にもオンライン状態を表示するため、管理者が全アカウントのpresenceを取得できるSQL更新を追加。
- ファビコンを `fa/favion_new.png` に統一。Service Workerキャッシュ名・`APP_VERSION`・`app-status.json`・`version.md` を1.3.4へ同期。
- Supabase SQL: `supabase/presence_migration.sql` を再実行し、管理者による全アカウントのオンライン状態取得を反映する。
- Supabase Edge Functionの変更なし。再Deploy不要。
- Supabase実環境、複数アカウントでのオンライン表示、Push実配信、ホワイトボードの実機描画は未実行。GitHub Pagesでの動作確認が必要。


### Presence SQLの最終仕様
- `supabase/presence_migration.sql` は管理者による全アカウント状態の照会を許可し、一般利用者は本人・承認済みフレンド・同一グループメンバーのみ照会可能。
- `p_user_ids` は最大500件に制限。テーブルへの直接アクセス権は付与せず、Security Definer RPC経由に限定。
- 無効化された利用者はPresence更新・照会の両方を拒否し、オンライン表示対象から除外。
- 1.3.3版のSQLを適用済みの場合も、1.3.4版を再実行して関数定義を更新する。


## 1.3.5 報告・通知・チャット・ホワイトボード修正（2026-12-17）
- 管理者の受信報告を未対応／対応済みで切替表示。対応済みから未対応へ戻す操作も追加。報告データ自体は変更・削除せず状態のみ更新。
- `app_notices.source_key` と一意インデックスを追加し、`release:<version>` で同一バージョンのお知らせ重複登録を防止。管理者アカウントでログインすると、その時点の `APP_VERSION` をリリースお知らせとして自動登録する。新バージョン公開後、管理者がアプリへログインすれば一度だけ登録される。
- Push一斉送信・管理者テスト送信・予約通知実行・自動一斉通知のタイトル／本文を `app_notices` に保存。テスト通知は管理者本人向け、その他は全利用者向け。
- `group_message_reads` を追加。グループメンバーだけが同じグループの既読状態を閲覧でき、本人が他メンバーのメッセージを閲覧した場合のみ自分の既読レコードを追加できる。送信者本人の既読レコードは作成しない。
- グループチャットを吹き出しUIに変更。吹き出し下に送信者名・時刻・既読／未読を表示。既読数は自分以外のメンバーが読んだ数。
- ホワイトボードは画面全体幅を基準にした配置を廃止し、親カードの幅100%に制限。モバイルでも同様に親要素内へ収める。
- Supabase SQL Editorで `supabase/chat_reads_notices_migration.sql` を一度実行。
- Supabase Edge Function `username-auth` と `push-notifications` を最新版へ再Deployする。既存の環境変数・JWT設定は変更不要。
- Supabase実環境でのRLS、既読反映、通知配信、複数端末表示は未検証。適用後の実機確認が必要。


## PageSpeed Insights対応（2026-12-17）
- `index.html` の「その他の機能」を折りたたみ式から通常表示へ変更。モバイルでもナビゲーション内に常時表示する。
- 見出し構造を整理し、ページ内セクション見出しのh3をh2へ変更。ページタイトルh1の直後に見出しレベルの飛び越しがないようにする。
- ラベル、注釈、日付・状態表示のコントラストをライト／ダーク両テーマで改善。
- `meta description` を追加。
- お知らせと既読情報の取得をPromise.allで並列化。逐次待機を解消し、表示までのネットワーク待ち時間を短縮。
- 強制リフローの指摘について、現行コードには `offsetWidth` / `offsetHeight` の参照はなく、該当する同期レイアウト計測を追加しない。描画サイズ取得はホワイトボードのリサイズ・ポインター座標処理に限定。
- CSPは単一HTML内のインラインJavaScript/CSSを維持するため`unsafe-inline`が残る。GitHub Pagesでは任意のHTTPレスポンスヘッダーを設定できず、meta CSPでは`frame-ancestors`等を適用できない。HSTS、COOP、X-Frame-Options等のHTTPヘッダー強化は、Cloudflare等のヘッダー設定可能な配信基盤へ移行しない限り実施不可。CSPの`unsafe-inline`除去はスクリプト・スタイルの外部化またはhash/nonce設計が必要であり、今回の単一HTML構成を壊す変更は行わない。


## 管理者・グループチャット通知と共有機能の遅延改善（v1.3.7 / 2026-12-17）
- 管理者画面に端末ごとのPush購読設定を追加。管理者も全体一斉通知・予約通知の購読対象である。管理者が別アカウントへ切り替えた端末では、管理者アカウントでログイン後に改めて購読登録する必要がある。ブラウザの通知許可は利用者の操作が必要。
- グループチャット通知は `push-notifications` の `group_message_event` actionで送信する。JWTユーザーとメッセージ送信者の一致、グループ所属をサーバー側で検証し、同じグループの他メンバーの購読端末だけへ送る。管理者でも当該グループのメンバーでなければチャット通知を受け取らない（グループのプライバシー保護）。
- `supabase/group_message_push_migration.sql` をSQL Editorで一度実行し、`group_message_push_events` を作成する。メッセージIDを主キーとして通知の重複送信を防止する。
- `supabase/functions/push-notifications/index.ts` をSupabase Dashboardの `push-notifications` に全置換して再Deploy。SecretsやVAPID鍵の変更は不要。Verify JWTはOFFのまま（関数内でJWT検証）。
- チャットと共有タイマーはグループ詳細表示中2.5秒間隔、共有ボードは表示中3秒間隔で確認する。ブラウザタブが非表示のときはグループ詳細のポーリングを停止する。
- チャットはメッセージとメンバープロフィールを並列取得し、プロフィールをグループ単位でメモリキャッシュする。既読登録は表示更新を待たずに非同期実行する。
- グループ詳細初期表示ではグループ・メンバー、プロフィール・オンライン状態、ランキング・チャット・タイマーをそれぞれ並列取得する。
- 共有ボードは更新日時の軽量問い合わせを先に行い、変更があった場合だけJSON本体を取得する。保存処理にロックを設け、保存中に追加された編集を再保存する。
- 実際の複数端末同時編集・Push配信はSupabase SQL適用とEdge Function再Deploy後に確認する。ポーリング方式のため、更新反映には最大約2.5〜3秒程度の待ち時間が残る。


## グループチャットのお知らせ配信（v1.3.8 / 2026-12-17）
- グループチャット送信時、送信者以外の全グループメンバーへ `app_notices` の個別お知らせを登録する。通知購読の有無にかかわらず「お知らせ」タブに表示する。
- お知らせタイトルは「グループチャットに返信があります」。本文はグループ名・送信者名を含む新着案内とし、チャット本文や画像はお知らせへ転載しない。
- `source_key` にメッセージIDと受信者IDを含め、同じメッセージのお知らせ重複登録を防ぐ。既存の `app_notices.source_key` 一意インデックスを利用するため、新規SQLは不要。
- `push-notifications` の `group_message_event` は、お知らせ登録後にPush購読端末へ送信する。Push購読がない場合やVAPID鍵未設定の場合も、お知らせ登録は成立する。
- お知らせの既読管理は既存の `app_notice_reads` を利用する。通知対象は当該グループのメンバーに限定し、送信者本人・グループ外ユーザーには登録しない。
- `supabase/functions/push-notifications/index.ts` をSupabase Dashboardの `push-notifications` に全置換して再Deployする。SQL追加実行は不要（`app_notices.source_key` を含む1.3.5以降のSQL適用が前提）。
- GitHub Pages側はv1.3.8へ更新。既存の通知・既読データや購読設定に変更はない。


## ホワイトボード操作・無限キャンバス（v1.3.9 / 2026-12-17）
- Ctrl+Z / Cmd+Zで元に戻す、Ctrl+Shift+Z / Cmd+Shift+ZおよびCtrl+Yでやり直し。入力欄にフォーカス中はショートカットを横取りしない。
- ツールバーにUndo/Redoを設置。履歴がない側はdisabledと半透明表示。履歴は最大100操作。
- 個別の描画ストローク、メモ追加・移動・編集・削除、全消去を履歴対象にする。Undo/Redoは同期保存も実施。
- キャンバスはワールド座標＋カメラ変換方式に変更。表示範囲外も座標上は制限せず、メモ・線を無限平面に配置できる。ズーム範囲は0.15〜6倍。
- タッチ二本指ドラッグでパン、二本指ピンチで拡大縮小。ホイールでカーソル位置を中心にズーム。中ボタンドラッグでパン。
- 旧形式の0〜1正規化座標は初回ロード時に現在のキャンバス寸法を使ってワールド座標へ移行し、space情報を保存する。既存データのnotes/strokes構造を維持。
- カメラ位置・ズームは端末内の表示状態であり、グループ共有データには含めない。データ内容のみ従来どおり同期。
- 複数端末での同時編集は引き続き最終保存優先。無限キャンバスは描画領域の座標制限をなくすもので、保存データ容量はブラウザ・Supabaseの制限に従う。


## 共有ホワイトボードの同時編集競合対策（v1.4.0 / 2026-12-17）
- 全体上書き保存を廃止し、`merge_group_whiteboard` RPCでDB内の原子的な統合保存を行う。さらにDBトリガーでも旧バージョンからの直接UPSERTを統合し、古いタブによる全体上書きを抑止する。
- 描画は一意IDで統合。メモはID・更新時刻で最新状態を選び、削除は tombstone として同期。
- 全消去は`resetAt`を用い、それ以前の内容を無効化。消去後の新規編集は保持。
- 既存データには安定IDを補完し、従来の内容を引き継ぐ。
- `supabase/group_whiteboard_concurrency_migration.sql` をSupabase SQL Editorで一度実行。Edge Functionの変更・再Deployは不要。
- DB保存はRPC内で直列化。画面への反映は従来どおり約3秒間隔のポーリング。
- 実Supabase環境でのSQL実行・複数アカウント同時描画テストは未実施。SQL適用後に実機検証が必要。

## 2026-12-18 管理者画面・訪問推移・アカウント名の修正
- 管理者機能のアカウント一覧を独立した画面へ分離し、管理者機能ページから遷移する構成に変更。
- アカウント一覧は `profiles.username` / `profiles.display_name` を正として取得し、`app_users` 側に古いユーザー名が残っていても最新のプロフィール名を表示・検索するよう修正。
- 直近30日の訪問推移はカード幅に収まるよう30列を縮小し、日付ラベルを日だけの表示に変更。
- 管理者認証の期限切れ・ロック時はアカウント一覧画面から管理者機能ページへ戻す。
- 今回の変更でヒントタブの説明と機能の不一致は発生しないため、内容変更なし。
