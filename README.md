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
- username_auth_migration.sql：ユーザー名認証用テーブルへの移行
- keygen.html：CLI不要のJWT署名鍵生成ツール（ブラウザ内で鍵を生成し、外部送信しません）
- supabase/functions/username-auth/index.ts：登録・ログイン・セッション管理
- supabase/config.toml：Edge Function設定

保守・実装上の内部情報は公開リポジトリに含めず、開発用リポジトリの maintenance.md で管理します。


### テスト対策
- テスト名、実施日、種別（学校・塾・その他）、優先度（高・中・低）を登録
- テスト範囲の自由記述と、登録済み教材のページ範囲を複数管理
- 対策進捗（0〜100％）の記録、優先度・実施日順の一覧、編集・削除
- 既存の学習データと分離して保存し、JSONバックアップ・復元に対応


## Supabaseの初期設定（オンライン機能）

オンライン認証はメールアドレスを使わない「ユーザー名＋パスワード」方式です。Supabase Authのメールログインは使用せず、Edge FunctionがパスワードをPBKDF2-SHA256（310,000回）でハッシュ化し、JWTと更新セッションを発行します。

### CLIを使わない初回設定

アカウントがまだ存在しない新規環境を前提とします。Supabase Dashboardとブラウザだけで設定できます。

1. Supabase Dashboardで対象プロジェクトを開き、**SQL Editor → New query** を選択します。
2. GitHubの `supabase_setup.sql` の全文を貼り付けて実行します。
3. 続けて `username_auth_migration.sql` の全文を別のNew queryに貼り付けて実行します。新規環境では必ずこの順番で一度ずつ実行してください。
4. GitHub Pagesで [鍵生成ツール](keygen.html) を開き、「ES256鍵を生成」を押します。鍵はブラウザ内で生成され、外部へ送信されません。秘密鍵JSONをダウンロードし、GitHubにはアップロードしないでください。
5. Supabase Dashboardの **Authentication → JWT Signing Keys** を開き、新しいES256署名鍵を追加します。鍵生成ツールが出力した秘密鍵JWK JSONをインポートし、登録した鍵の `kid` がツールの表示と一致することを確認します。その後、その鍵を有効化（Rotate key）します。既存の鍵を不用意に削除・失効させないでください。
6. Supabase Dashboardの **Edge Functions** で `username-auth` という関数を作成します。**Via Editor** を選び、GitHubの `supabase/functions/username-auth/index.ts` の全文を貼り付けてDeployします。
7. `username-auth` の **Verify JWT** をOFFにします。未ログイン状態の新規登録・ログインを受け付けるためです。関数内ではPublishable key照合、入力検証、レート制限を行います。
8. Dashboardの **Edge Functions → Secrets** に次の2項目を登録します。
   - `JWT_KEY_ID`：鍵生成ツールに表示された `kid`
   - `JWT_PRIVATE_JWK`：ダウンロードした秘密鍵JSONの全文
   秘密鍵はEdge Function Secretsにのみ登録し、GitHubや公開ファイルに含めないでください。
9. GitHub Pagesを再読み込みし、「フレンド」ページでユーザー名とパスワードを使って新規登録します。

### Supabase設定の補足

- `SUPABASE_URL`、`SUPABASE_PUBLISHABLE_KEYS`、`SUPABASE_SECRET_KEYS` はSupabase Edge Functionsに自動提供されます。Secret keyはEdge Function内だけで使われ、ブラウザへ送信しません。
- Supabaseの **Authentication → Providers → Email** はこの方式では使用しません。メール登録を有効にする必要はありません。
- `supabase/config.toml` は `verify_jwt = false` を指定しています。Dashboardから直接作成した場合も、関数のVerify JWTをOFFにしてください。
- 関数コードを更新した場合は、Dashboardの関数エディターに新しい全文を貼り付けて再Deployします。
- 秘密鍵を紛失した場合は新しい鍵を生成してDashboardへ追加し、Edge Function Secretsの2項目を更新してから鍵を切り替えます。秘密鍵をGitHubへ置いて復旧しようとしないでください。

### アカウント仕様と注意

- ユーザー名は半角英小文字・数字・アンダースコアの3〜20文字です。
- パスワードは10〜128文字です。平文では保存せず、サーバー側でPBKDF2-SHA256によりハッシュ化します。
- アクセストークンは15分、更新セッションは30日です。
- ログイン・登録試行はユーザー名と接続元IPの組み合わせで15分あたり8回に制限します。
- メールアドレスや電話番号を登録しないため、一般ユーザー向けのセルフサービス復旧はありません。管理者がいる場合は管理画面からパスワードを再設定できます。管理者がいない場合はSupabase SQL Editorでの復旧作業が必要です。
- 内部IDはUUIDで発行し、フレンド関係・学習データの関連付けに使います。通常の画面では公開しません。

### セキュリティ確認

- 認証用テーブルはRLSを有効にし、anon/authenticatedから直接アクセスできないようにします。Edge FunctionだけがSecret keyで操作します。
- 公開用Publishable keyだけをHTMLで使用します。Secret key・JWT秘密鍵をHTMLやGitHubに含めないでください。
- 初回登録後、別のユーザー名でもう1アカウント作成し、フレンド検索・申請・承認・ブロック・共有・ランキング・グループ・クラウドバックアップを確認してください。
- SupabaseのSecurity Advisorを確認し、他人の非公開データを読み書きできないことを検証してから一般公開してください。

バージョン履歴は [version.md](version.md) を参照してください。


### ヒント・管理者への報告
- 「ヒント」ページに基本操作、機能説明、FAQ、管理者への報告フォームを追加しました。
- 報告機能はログイン後に利用できます。報告内容は管理者のみ閲覧でき、管理者は対応済みに変更できます。
- 初回利用前にSupabase SQL Editorで `supabase/admin_reports_migration.sql` を実行し、Edge Function `username-auth` を最新版に再Deployしてください。


## フレンド・グループ機能
- フレンド申請では相手の表示名とユーザーIDを確認できます。
- グループは招待コードで参加する学習コミュニティです。参加メンバー、役割、作成情報、学習時間ランキングをグループ専用ページで確認できます。
- グループ内で共有されるのは、共有を許可したメンバーの学習時間集計です。学習記録のメモや教材名などは公開されません。
- プロフィール・公開設定とクラウドバックアップは設定タブに集約しています。

- 新規登録時の学習時間共有は初期状態でオンです。本人は設定からオフにできます。
- グループオーナーはグループ詳細ページでメンバーごとの共有を「強制オン」「強制オフ」「本人設定に従う」に設定できます。これはそのグループ内だけに適用されます。
- オーナーが強制オンにしたメンバーは、自分の端末で「学習時間を共有用に同期」するとグループランキングへ反映されます。
- ダッシュボードの「今日の目標」カードから学習目標設定へ直接移動できます。
- フレンド申請カードには表示名・ユーザーID・識別用ID末尾を表示します。

グループ共有のオーナー制御を有効にするには、Supabase SQL Editorで [group_share_controls_migration.sql](supabase/group_share_controls_migration.sql) を一度実行してください。


### グループでの学習
- グループ詳細ページにメンバー専用チャットと共有タイマーを搭載
- 共有タイマーはメンバー全員の画面で同じ経過時間を表示
- グループメンバーのカードからプロフィールダッシュボードを閲覧
- ダッシュボードにも所属グループ一覧を表示
- グループの追加・招待と、所属グループ一覧を別々に表示

### ユーザープロフィール
- 承認済みフレンドまたは同じグループのメンバーのプロフィールを閲覧可能
- 累計学習時間、直近7日、日別・教科別の学習時間を表示
- 学習時間の共有がオフの場合は統計を非表示
- グループ内では、そのグループのオーナーによる共有設定を優先

### 管理者操作の保護
- 管理者アカウント管理は設定ページへ移動
- アカウント管理・報告確認などの管理操作には管理者パスワードの再確認が必要
- 確認トークンは5分間のみ有効で、ブラウザの永続ストレージには保存しません

これらの機能を有効にするには、Supabase SQL Editorで [group_chat_timer_profile_migration.sql](supabase/group_chat_timer_profile_migration.sql) を一度実行し、Edge Function `username-auth` を最新版へ再Deployしてください。

## 表示・学習計画の拡張（1.2.0）

- ヘッダー右上に現在時刻をHH:MM:SSで表示。
- タスクに教材と学習範囲を紐づけ、優先度を視認しやすく表示。
- モバイル画面に対応。
- 紙教材に加え、ページ数を持たないデジタル教材を登録可能。デジタル教材はユニット単位で完了を管理。
- ライト／ダーク／デバイス設定連動のテーマ切り替え。
- 学習カレンダーを年別・月別で切り替え。
- 教科管理に「全教科」を標準追加し、並べ替えに対応。
- 更新中・新バージョン公開時にアプリ内通知を表示。
- Service WorkerとWeb Push APIに対応。通知は端末ごとに有効化でき、管理者は認証後に購読者へ一斉通知できる。

### プッシュ通知の初期設定
1. [VAPID鍵生成ツール](vapid_keygen.html)をHTTPSで開き、鍵ペアを生成する。
2. Supabase Dashboard → Edge Functions → Secretsへ `VAPID_PUBLIC_KEY`、`VAPID_PRIVATE_KEY`、`VAPID_SUBJECT=https://log-ignore.github.io/study_motivate_app/` を登録する。秘密鍵はGitHubへ保存しない。
3. SQL Editorで [push_notifications_migration.sql](supabase/push_notifications_migration.sql) を一度実行する。
4. Edge Functionsに `push-notifications` を作成し、[index.ts](supabase/functions/push-notifications/index.ts) の全文を貼り付けてDeployする。Verify JWTはOFFにする（関数内でJWT検証）。
5. アプリの設定 → プッシュ通知から、ログイン状態で端末ごとに通知を有効化する。
6. 管理者は管理者パスワード確認後、「利用者へのプッシュ通知」から購読者へ通知できる。

更新通知の状態はリポジトリ直下の `app-status.json` で管理する。メンテナンス中は `maintenance` をtrueにし、完了後にfalseへ戻す。新バージョン公開時は `app-status.json` の `version` と `index.html` のAPP_VERSIONを同じ値に更新する。
