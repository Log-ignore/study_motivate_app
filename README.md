# Study Motivate

学習時間・学習内容・教材の進捗・学習計画を一元管理する、単一HTML形式の学習補助アプリです。

## 主な機能

### 学習記録
- ストップウォッチ／カウントダウン方式の学習タイマー
- 開始・一時停止・再開・終了時保存
- 教科、教材、ユニット、ページ範囲、メモを記録
- 日付をまたぐ計測は日本時間の日付単位に分割
- 一時停止中の時間は学習時間に含めない
- 学習履歴の蓄積と検索

### 継続記録・目標
- 1日30分以上を達成日として連続日数を計算
- 現在の連続日数と最長記録
- 日次・週次の学習目標と進捗
- 累計学習時間・実績マイルストーン

### 教材・進捗管理
- 教材名、教科、総ページ数、期限、メモを登録
- 章・節などのユニットを複数登録
- ページ単位の完了状態を管理
- 教材全体・ユニットごとの進捗率を表示
- タイマーで指定した学習範囲を教材進捗へ反映

### 学習計画
- 日付・期限・教科・教材・優先順位付きタスク
- 完了／未完了の管理
- タスク達成率の表示

### 学習分析
- 年間Contribution Graph形式カレンダー
- 教科別・教材別学習時間
- 月間・年間学習時間、学習日平均
- 日付・教科・キーワードによる履歴検索

### データ管理
- JSON形式のバックアップ・復元
- ブラウザ内（localStorage）への自動保存
- 旧版データ（studyMotivate.data.v1）の初回読み込みに対応
- 学習管理の基本機能は外部ライブラリ不要。オンライン機能はSupabase REST APIを利用

## 起動方法

GitHub Pagesではリポジトリ直下の index.html から起動します。アプリ本体は index.html に一本化しています。オンライン機能はHTTPSで公開したGitHub Pagesから開いてください。file:// で開いた場合、ブラウザの制約によりSupabaseへ接続できないことがあります。

## 保存・プライバシー上の注意

- 学習データは原則として、そのHTMLを開いたブラウザのlocalStorageに保存されます。ログイン後はクラウドバックアップを手動実行できます。
- ブラウザのデータ消去、プライベートブラウズ、端末故障などでデータが失われる可能性があります。定期的にJSONバックアップを取得してください。
- クラウドバックアップは手動保存・手動復元です。自動で端末間同期は行いません。
- オンライン機能はSupabaseを使用します。ユーザー名＋パスワード認証、フレンド申請、ブロック、学習時間共有、ランキング、グループ、リアクション、クラウドバックアップに対応します。

## 開発状況

- Phase 1：ローカルでの学習記録、連続記録、教材・ページ進捗、履歴、年間カレンダーを実装。
- Phase 2：学習タスク、目標、教科別・教材別分析を実装。
- Phase 3：Supabaseを用いた認証・フレンド・共有・グループ・ランキング・リアクションを実装。
- Phase 4：基本的なマイルストーン表示を実装。通知・月間レポートなどは未実装。

## ファイル構成

- index.html：GitHub Pagesのトップページ兼アプリ本体
- README.md：利用者向け説明
- version.md：バージョン情報・変更履歴
- supabase_setup.sql：Supabaseの基本テーブル・RLS・関数設定
- username_auth_migration.sql：ユーザー名認証用DBへの移行
- supabase/functions/username-auth/index.ts：登録・ログイン・セッション管理
- supabase/config.toml：Edge Function設定

保守・実装上の内部情報は公開リポジトリに含めず、開発用リポジトリの maintenance.md で管理します。


### テスト対策
- テスト名、実施日、種別（学校・塾・その他）、優先度（高・中・低）を登録
- テスト範囲の自由記述と、登録済み教材のページ範囲を複数管理
- 対策進捗（0〜100％）の記録、優先度・実施日順の一覧、編集・削除
- 既存の学習データと分離して保存し、JSONバックアップ・復元に対応


## Supabaseの初期設定（オンライン機能）

現在の認証方式はメールアドレス不要の「ユーザー名＋パスワード」です。Supabase Authの標準メールログインではなく、Edge Functionが認証し、Supabase JWT Signing Keysで署名したJWTを発行します。

### 既存プロジェクトの移行

1. SupabaseのSQL Editorで `username_auth_migration.sql` を一度だけ実行します。既存プロフィールのUUIDとフレンド・グループ・共有統計の関連付けを維持します。
2. 管理できる端末でSupabase CLIを用意し、`supabase gen signing-key --algorithm ES256` でES256署名鍵を生成します。秘密鍵JWKはリポジトリ外の安全な場所に保存します。
3. Supabase Dashboardの **Authentication → JWT Signing Keys** で新しい署名鍵を追加し、生成したJWKをインポートします。表示された `kid` を控え、**Rotate key** で有効化します。
4. `supabase/functions/username-auth/index.ts` をEdge Function `username-auth` としてデプロイします。例：`supabase functions deploy username-auth --project-ref yibfbtfmzhmfkdmnstoi`
5. Edge Function Secretsに以下を登録します。Supabaseが自動提供するProject URL・Publishable key・Secret keyはコード側で環境変数から取得するため、手動登録しません。
   - `JWT_KEY_ID`（登録した署名鍵のkid）
   - `JWT_PRIVATE_JWK`（秘密鍵JWKのJSON全文。GitHubには絶対に置かない）
6. `supabase/config.toml` の設定を反映します。未ログイン状態の登録・ログインを受け付けるため、この関数のJWT事前検証は無効にします。関数内でPublishable key照合と入力検証を実施します。
7. GitHub Pagesを再読み込みし、「フレンド」ページでユーザー名とパスワードを使って登録・ログインします。

### 新規プロジェクトの構築

1. `supabase_setup.sql` を実行します。
2. 続けて `username_auth_migration.sql` を実行します。
3. 上記のJWT署名鍵・Edge Function設定を行います。

アプリに設定済みのProject URLとPublishable keyは公開用です。Secret keyとJWT秘密鍵はGitHubへ登録しないでください。

### 旧メール認証アカウント

移行SQLは既存UUIDとプロフィールを保持しますが、旧パスワードのハッシュは移行できません。アプリの「旧メール認証アカウントの移行」から旧メールアドレス・旧パスワードで本人確認し、新しいパスワードを設定してください。これは移行時の一度だけ必要で、以後のログインにメールアドレスは使いません。移行対象者が残っている間はSupabaseのEmail Providerを有効にしておき、全員の移行完了後に不要なら無効化してください。

## セキュリティ

- Content Security Policy（CSP）で、スクリプト・スタイル・通信先などを制限しています。Supabase以外への外部通信は許可していません。
- Referrer Policyを設定し、外部サイトへの遷移時に送信する参照元情報を制限しています。
- Supabaseの公開用Publishable keyのみをブラウザで使用します。Secret key・service_role key・VAPID秘密鍵などをHTMLやGitHubに含めないでください。
- データベース側ではRLSを有効化し、ユーザー単位のアクセス制御を行います。
- CSPのインラインスクリプト許可は、単一HTML構成を維持するための互換設定です。CSPだけでXSSを完全に防げるわけではありません。入力値のエスケープ、SQL権限、RLS、SupabaseのAuth設定を併せて維持してください。
- パスワードはPBKDF2-SHA256でハッシュ化し、平文保存しません。アクセストークンは15分、更新セッションは30日です。
- 認証用テーブルはRLSを有効化し、anon/authenticatedから直接アクセスできないようにします。Edge FunctionのみがSecret keyで操作します。
- メールアドレスを使わないため、パスワードを忘れた場合のセルフサービス復旧はありません。
- 公開前にSupabaseのSecurity Advisorと複数アカウントでのアクセス制御を検証してください。

バージョン履歴は [version.md](version.md) を参照してください。
