## v1.12.43 未読グループチャット表示・更新時のJavaScript停止を修正（2026-12-21）
- 「グループ」ナビゲーションに未読メッセージ件数を表示。各グループの直近100件を対象に、group_message_readsの本人既読情報と照合して未読数を集計し、合計件数を表示する。既読登録成功後・ページ復帰時・60秒ごとに更新。
- グループチャットを開いた際の既読登録、既存のグループ別「新着」表示、チャットの2.5秒ポーリングは維持。ログアウト時は件数を消去。
- 更新後に時計・アカウント・全ボタンが停止する原因を確認。index.html内の2本のインラインJavaScriptのSHA-256とCSP登録値が両方不一致となっており、ブラウザがアプリ本体スクリプトを拒否していた。2本のハッシュをUTF-8から再計算してCSPへ反映。
- APP_VERSION、Service Workerキャッシュ、app-status.jsonを1.12.43へ統一。自動お知らせ・Pushリリース通知は無効。Supabase SQL・Edge Functionの変更なし。
- 最終コード検査で未読件数の集計変数がブロックスコープで再宣言される問題を検出し、外側の合計値へ正しく加算するよう修正。CSPハッシュも再計算。
- 同種の再発防止としてGitHub ActionsにCSPハッシュ・JavaScript構文・HTML/SW/statusのバージョン整合検査を追加。
- 静的検査：SHA-256既知テストベクトル、2本のCSPハッシュ一致、JavaScript構文のCI検査定義、未読件数処理の参照、バージョン整合を確認。実端末・実Push・GitHub Pages反映後の動作確認は未実施。

## 2026-12-21 — v1.12.37 Service Workerの不整合HTML配信防止
- v1.12.36のService Worker fetch処理を精査。ナビゲーション時に取得HTMLのAPP_VERSION不一致を検知しても、キャッシュ保存を避けるだけで、取得した不一致HTML自体はレスポンスとして返していた。
- 不一致HTMLは返さず、現在のService Workerと同じバージョンを検証済みキャッシュから返す。検証済みキャッシュがない場合は503を返し、混在バージョンのアプリを実行しない。
- オフラインでキャッシュもない場合の応答を明示。通常ページ遷移、app-status.jsonのno-store、Push通知、通知クリック、更新保護処理は維持。
- APP_VERSION/CACHE_NAME/app-status.jsonを1.12.37に統一し、5ファイルをGit Tree APIで単一コミットとして反映。
- 静的検査：インラインJavaScript構文、CSPハッシュ、SW構文、バージョン整合性を確認。実ブラウザ試験は未実施。

## 2026-12-21 — v1.12.36 更新時のバージョン不整合対策
- v1.12.35のindex.html・app-status.json・sw.jsが個別コミットで反映されていたことを確認。公開反映の途中で異なるバージョンが混在し得るため、関連ファイルをGit Tree APIで単一コミットにまとめて更新。
- Service Workerのinstall時に最新HTMLをcache:'reload'で取得し、HTML内APP_VERSIONとService Workerのキャッシュバージョンが一致する場合だけ新キャッシュを作成する。不一致時はinstallを失敗させ、稼働中キャッシュを削除・切替しない。
- ナビゲーション応答もアプリ本体のバージョン一致を確認してからキャッシュする。app-status.jsonは従来どおりno-storeで取得する。
- 既存の学習タイマー、認証、同期、通知、グループ、ホワイトボード等の処理は変更していない。リリースPush・自動お知らせは無効。
- 静的検査：APP_VERSIONとapp-status.jsonとCACHE_NAMEの一致、CSP SHA-256の再計算、2本のインラインJavaScript構文、Service Worker構文を確認。実ブラウザ確認は未実施。

## v1.12.35 キャッシュ更新と起動確認の改善（2026-12-21）
- Service Workerのキャッシュ名を新しいバージョンへ変更し、旧キャッシュからの起動を避ける。
- アプリ本体のAPP_VERSION変更に合わせ、2本のインラインJavaScriptのSHA-256を再計算してCSPへ登録。
- 既存機能の処理内容は変更せず、認証・学習データ・タイマー・通知・共有処理を維持。
- 利用者向け自動リリース告知・Push告知は発行しない。
- 静的検査：SHA-256テストベクトル、CSPとスクリプト2本のハッシュ一致、バージョン・キャッシュ整合を確認。実ブラウザ動作は未確認。

## v1.12.33 ボタン無反応・JavaScript起動拒否の修正（2026-12-21）
- 原因：Content-Security-Policyに登録されたインラインJavaScriptのSHA-256ハッシュが実際のスクリプトと不一致となり、ブラウザがアプリ本体スクリプトを拒否していた。
- 対応：head内テーマ初期化スクリプトとアプリ本体スクリプトのUTF-8 SHA-256を再計算し、CSPへ正しい値を設定。APP_VERSION・app-status.json・Service Workerキャッシュ名を1.12.33へ統一。
- 認証・学習記録・タイマー・フレンド・グループ・管理者機能の処理ロジックは変更せず、スクリプト実行許可設定のみ修正。
- 利用者向け自動リリース告知・Push告知は発行しない。
- 静的検査：SHA-256既知テストベクトルabcとの一致、2本のインラインスクリプトのハッシュ一致、JavaScript構文、HTML ID重複・参照欠落、バージョン整合を確認。実ブラウザでの配信後動作は未確認。

## v1.12.32 管理者権限の共通化（2026-12-20）
- 管理者は全員対等な共通権限とし、階層・オーナー・譲渡の仕組みは設けない。権限操作をDBトランザクションで直列化。
- ガイド・報告を確認し、削除済みの学習記録タブ・修正機能に関する古い説明を削除。管理者権限の操作条件を追記。
- アカウント停止・パスワード再設定は管理者への権限昇格と競合した場合に更新条件で拒否する。
- SQL Editorで`supabase/admin_roles_migration.sql`を実行後、`username-auth` Edge Functionを再Deployする。
- 静的検査のみ。実DB migration・Edge Function Deploy・複数端末同時操作・実機の権限境界確認は未実施。

## v1.12.30 リリース告知の明示制御（2026-12-20）
- 自動リリース告知を、app-status.jsonのrelease_notice_versionが現在のアプリバージョンと一致する場合だけ実行するよう変更。通常の保守更新・管理者機能更新で利用者向けお知らせが自動作成されない。
- Edge Function側でも同じ条件を再確認し、管理者セッションから任意の告知を作成できないよう制限。告知内容は公開リリース情報から生成し、バージョンごとの重複防止を維持。
- 今回のrelease_notice_versionは空欄。利用者向けリリース告知は発行しない。

## v1.12.29 自動リリース告知APIの制限強化（2026-12-20）
- 管理者セッションだけで呼び出せる自動リリース告知APIについて、任意のタイトル・本文・バージョンを公開できないよう修正。
- サーバー側で公開中のapp-status.jsonを取得し、現在のバージョンと一致する場合だけ、公開メタデータから生成した固定形式の告知を1件登録。既存のバージョン別重複防止キーは維持。
- 手動のお知らせ公開・アカウント操作など、その他の管理者操作は従来どおり管理者パスワードの再確認を必須とする。
- username-auth Edge Functionの再Deployが必要。SQL migrationの追加変更はなし。

## v1.12.28 プロフィール表示の切替安定性（2026-12-20）
- プロフィールを切り替えた際、取得中に前のユーザーの情報が残って見える状態を修正。読込開始時に表示内容を初期化し、失敗時に別ユーザーのプロフィールが残らないよう変更。
- 管理者プロフィールのUUID検証を標準的なUUID形式に変更し、UUIDバージョンに依存して正当なアカウントを拒否しないよう修正。

## v1.12.27 認証セッション更新の原子化（2026-12-20）
- refresh token更新時の旧セッション失効と新セッション登録を、DBトランザクション内の行ロック付きRPCに変更。同時更新では一方のみ成功し、新セッション登録失敗時は旧セッションの失効もロールバックされる。
- 新しいアクセストークンの署名をDB更新前に完了し、署名失敗によって旧refresh tokenだけが失効する経路を回避。
- 管理者プロフィール閲覧の管理者Step-up認証とservice_role専用SQL関数も維持。SQL migrationは同じファイルに統合。
- 先にSupabase SQL Editorで「supabase/admin_profile_view_migration.sql」を実行し、SQLの成功を確認してからusername-auth Edge Functionを再Deployする。
- フロント側の同一タブPromise共有・ブラウザ間Web Locks・保存済み新セッションの採用処理は維持。セッション更新の競合とDB更新途中の失効を抑制。

## v1.12.26 管理者プロフィール閲覧・セキュリティ確認（2026-12-20）
- 管理者機能の「アカウント一覧」で、ユーザーカードの余白をクリック／Enter／Space操作すると対象プロフィールを表示。カード内のパスワード再設定・停止・削除ボタンはプロフィール遷移を起こさない。
- プロフィールから戻ると管理者の「アカウント一覧」に戻り、管理者パスワード確認の有効期限・ログインユーザー・非同期読込の世代を再確認する。
- 管理者プロフィール取得は username-auth Edge Function の管理者Step-up認証を必須化し、service_role 専用SQL関数経由で取得。ブラウザからservice_role権限の関数を直接実行できないよう権限を限定。
- 管理者でも本人の学習共有設定がオフの場合は学習時間・カレンダー・教科別時間を表示しない。学習メモ・セッションIDもレスポンスから除外。
- ガイド・報告に管理者プロフィール閲覧の説明を追加。SQL migrationの実行とusername-auth Edge Functionの再Deployが必要。
- 静的監査でプロフィール読込の競合防止、管理者認証期限、動的HTMLのエスケープ、カード内ボタン操作の分離を確認。

## v1.12.25 グループ一覧・テーマ初期表示・学習記録修正（2026-12-20）
- グループ一覧カードの余白部分もグループ詳細への遷移対象に変更。招待・退出・削除ボタンの操作は遷移処理から除外し、誤操作を防止。
- 保存済みテーマをhead内で先に読み込み、ダークテーマ利用時に初回描画だけ白くなるフラッシュを抑制。ログイン中はJWTのユーザーIDに対応するアカウント別保存データを参照し、ゲストデータとの混同を防止。
- 学習時間の修正画面に教科選択を追加。複数教科の追加・変更・削除に対応し、時間を選択教科数で按分。既存のセッションID・教材等の情報は維持。
- 学習時間の重複判定から塾予定時間のみ除外。通常の学習記録同士の重複禁止、当日・前日のみ修正可能、1分単位、学習内容必須の制約は維持。
- ガイド・報告の学習記録修正説明を更新。Supabase SQL・Edge Functionの変更なし。
- CSPのインラインスクリプトSHA-256、Service Workerキャッシュ名、アプリバージョンを更新。

## v1.12.24 グループチャットのテキスト選択・コピー修正（2026-12-19）
- 原因：グループチャットは2.5秒ごとに取得結果でメッセージ一覧のinnerHTMLを全面置換していたため、ドラッグで選択したテキストがポーリング更新時に破棄され、選択ハイライトが消えていた。
- 対応：選択範囲のanchor/focusがチャット一覧内にある間は、一覧DOMの置換をスキップする。選択解除後は次の定期更新で最新状態に戻る。
- コピーUIや独自コピー機能は追加せず、ブラウザ標準のテキスト選択・右クリックコピー・Ctrl/Cmd+Cを維持。
- メッセージ送信・既読取得・添付画像・プロフィール表示の処理は変更しない。

## v1.12.23 重要度高の保守修正（2026-12-19）
- ガイド・報告から削除済み「学習分析」の操作手順・機能説明を削除し、ダッシュボードの学習状況・学習カレンダーの説明へ更新。
- security_stability_hardening_migration.sql と group_whiteboard_concurrency_migration.sql の SECURITY INVOKER の merge_group_whiteboard を修正。本人ID一致・グループ所属・JSON object・2MiB・メモ500件・ストローク3000件・各ストローク5000点の検証を行う SECURITY DEFINER 定義へ統一。
- whiteboard_scheduled_push_migration.sql の直接INSERT/UPDATE権限と書き込みポリシーを削除。authenticatedはSELECTのみ、書き込みは検証済みRPCに限定。
- 過去migrationの再実行でアクセス制御が後退しないよう該当ファイルも修正。既に適用済みのSupabase DBはGitHubファイル変更だけでは更新されないため、修正SQLの実行が必要。
- 既存のホワイトボードデータ・マージ処理・Undo/Redo・描画・メモ機能は維持。
- 実Supabaseでの権限・関数定義・同時編集動作は未確認。

## v1.12.23 初期化停止・ログイン画面無反応の修正（2026-12-19）
- 全HTMLの静的DOM参照を走査し、削除済みの学習分析フィルターfilterSubjectをsubjectsRefresh()が参照している問題を検出。
- subjectsRefresh()は初期化時にも呼び出される共通関数。存在しない要素にselectFill()がアクセスしてinnerHTMLを書き込むためTypeErrorとなり、initOnline()等の後続初期化が中断する。
- 残存参照を除去し、subjectsRefresh()は現在の学習画面で使用する教科チェック表示のみ更新するよう修正。分析フィルターの機能は復活させていない。
- 認証処理・ログインAPI・イベント接続は変更せず、初期化経路を修復。
- JavaScript構文、重複ID、静的な$()参照とHTML IDの照合、CSP SHA-256を再検証。

## v1.12.22 ログイン処理の競合修正・認証経路監査（2026-12-19）
- ログイン不能の報告を受け、ログイン画面・authSignIn/authSignUp・finishLogin・authApi・initOnline・refreshOnlineSession・複数タブのrefresh排他処理・username-auth Edge Functionのログイン分岐を追跡。
- v1.12.21の直前コミットと比較し、認証UI・認証API呼び出し・セッション更新処理は変更されていないことを確認。
- 問題点：ログイン・新規登録の開始前ガードが、訪問計測・お知らせ取得など無関係な通信も含むpendingNetworkRequests全体を確認していた。通信が一つでも進行中だとログインを開始できず、タイミング依存でログイン不能に見える競合が発生する。
- 修正：未ログイン状態でのログイン・新規登録・finishLoginでは、pendingNetworkRequestsだけをアカウント切替阻止条件から除外。タイマー、未保存入力、ホワイトボード未同期、画像圧縮、チャット下書き、プロフィール未保存、統計同期、更新処理などの保護条件は維持。ログイン済みアカウントの切替では従来どおり通信中の切替を禁止。
- CSP SHA-256を修正後のインラインJavaScriptから再計算。abcテストベクトルのSHA-256が既知値と一致する実装で算出し、HTMLに記載した値と再計算値の一致を確認。
- 認証Edge Functionのコードは変更なし。ログイン処理のDB参照・PBKDF2・試行制限・アカウント停止確認・JWT発行・refresh token保存は維持。Supabase SQLとEdge Functionの変更はないため、SQL実行・再Deploy不要。
- 静的確認：ログインボタンIDが1件、authSignInイベント接続あり、login API呼び出しあり、finishLogin応答検証あり、認証コードが直前版から不変であること、バージョン・CSP・Service Workerキャッシュの整合を確認。
- 未確認：GitHub Pages実配信後の実ブラウザログイン、実Supabase Edge Functionログ、対象アカウントの状態・パスワード一致。これらは接続先の稼働状態に依存するため、ソースだけでは保証できない。

## v1.12.21 学習分析機能の削除（2026-12-19）
- 「学習分析」ナビゲーション、page-analysisセクション、統計カード、ヒートマップ、教科別・教材別集計、学習履歴検索を削除。
- 分析専用のanalysisCloud状態、loadAnalysisCloudData、renderAnalysis、renderAnalysisRecords、フィルターイベント、分析専用削除処理、ヒートマップ描画、日別タイムラインを削除。
- 記録編集後・塾設定保存後・アプリ全体更新後の分析画面再描画呼び出しと起動時ヒートマップ描画を削除。
- 分析専用CSSを削除。
- 学習データ本体は削除していない。ダッシュボードの学習カレンダーと最近の学習記録、記録編集、累計時間・連続達成日数、塾時間設定・計算、学習時間同期、ランキング機能は維持。
- 学習記録の削除UIは学習分析内にのみ存在していたため削除。記録の編集・保存処理は維持。
- 静的検査：JavaScript構文OK、分析関連識別子の残存なし、ダッシュボードカレンダー・タイマー・教材・塾設定・累計計算・共有同期の存在を確認。
- 未実施：実ブラウザでの表示確認、GitHub Pages反映後の実機確認。

## v1.12.20 学習時間集計・塾時間同期の整合性修正（2026-12-19）
- 学習時間の共有設定がオフでも、本人のランキング表示に必要な日別集計を本人専用として同期する。従来はshare_stats=falseだと同期処理が早期returnし、本人のランキング値が0または古い値のままになる構造だった。
- 共有オフ時にstudy_daily_statsを削除する処理を廃止。共有オフ時の同期はtime_rangesを空にし、他ユーザーへの公開可否は既存のRLS・RPC・share_stats・グループ強制設定で制御する。グループ強制共有が有効なら集計値のみ共有し、時間帯は共有しない。
- study_daily_stats.juku_secondsを追加。従来のtotal_seconds/subject_secondsへ混在していた塾時間を分離し、設定変更時に以前の塾時間分だけを差し引いて現在の設定で再加算する。既存日別行はページング取得し、ローカル記録がない日も既存の学習時間部分を保持して塾時間だけを調整する。
- 新規migration supabase/v1_12_20_migration.sql は、本人共有の旧time_rangesに記録されたjuku区間、またはグループ強制共有対象の旧subject_seconds「塾」をjuku_secondsへ移行する。通常の教科「塾」を誤って塾予定時間と扱わない。study_daily_statsのjuku_seconds/time_ranges列とgroup_membersのshare_stats_override列も不足時に補完する。Supabase SQL Editorで全文を一度実行する。実行前は共有範囲を判定した互換フォールバックを使用する。
- 初期構築SQLのstudy_daily_stats定義へjuku_secondsを追加し、get_group_rankingの共有判定をcoalesce(gm.share_stats_override,p.share_stats)へ統一。
- ダッシュボード累計時間をcumulativeStudySecondsへ集約。プロフィール共有停止時の確認文とガイドFAQを、集計は本人専用で保持する現仕様へ更新。
- Qiita記事の可読性・一貫性・DRY/KISS・単一責任・入力検証・テスト重視を適用。同期を補助関数へ分離し、アカウントID確認・同期キュー・既存行の保持を維持。
- 静的確認：旧同期関数の重複残存なし、旧共有停止DELETE処理なし、APP_VERSION更新、migration参照、Service Workerキャッシュ名、CSP SHA-256整合を確認予定。
- 未検証：実Supabaseでのmigration実行、実際の共有ランキング値、塾設定をオン→オフ→オンにした際の過去日集計、複数端末の同時同期。独立した「学習記録」ナビゲーション項目は現行mainのHTMLに存在しないため、誤削除を避けて対象確認を保留。

## v1.12.19 認証更新のタブ間競合対策（2026-12-19）
- `refreshOnlineSession()`にWeb Locks APIの排他ロックを追加。同一ブラウザ内の複数タブが同じrefresh tokenを同時使用して一方の成功後に他方が401となり、保存済みセッションを誤って消す競合を防ぐ。
- ロック取得後にlocalStorageの最新セッションを再確認し、他タブが先に更新済みなら新refresh tokenを採用して二重更新を行わない。
- Web Locks API非対応ブラウザでは既存の同一タブsingle-flight処理を維持。認証API・JWT・サーバー側セッション形式・別端末ログイン動作は変更しない。
- 模擬並行テスト：2タブ相当の独立コンテキストから同時更新を実行し、サーバー更新呼び出しが1回のみ、両タブの更新処理が成功することを確認。
- SQL・Edge Function変更なし。CSP SHA-256・APP_VERSION・Service Workerキャッシュ名を同期。
- 未検証：実Chrome複数タブでのSupabase実セッション更新。Web Locks API非対応ブラウザのクロスタブ競合は従来動作のまま。

## v1.12.18 共有範囲の修正・学習分析の再修正（2026-12-19）
- フロントの`syncSharedStats()`も、`shareTimeline`を本人の`share_stats`だけで判定。グループ強制共有は集計値の同期を許可するが、時間帯は送信しない。
- `supabase/v1_12_18_migration.sql`を追加。既存Supabase DBではSQL Editorでこのファイルを全文一度実行する必要がある。データ削除・既存の集計値変更は行わず、公開レスポンスを制御する関数のみ更新する。 SQLには`sanitize_shared_time_ranges`、`study_daily_stats.time_ranges`、`profiles.share_stats`、`group_members.share_stats_override`の事前確認を入れ、前提不足時は不足内容を示して中断する。
- `supabase/security_stability_hardening_migration.sql`と`supabase/profile_learning_calendar_migration.sql`にも同じ公開範囲判定を反映し、再適用時の仕様逆戻りを防止。
- 学習分析について、バックアップ取得失敗時も日別集計へフォールバック、失敗後の再試行、教科別重複計上防止、登録一覧から消えた教材の集計、教科検索完全一致を実装。
- 静的検証：JS構文、HTML ID重複・参照欠落なし、重複関数なし。分析の合成データテストで30分記録の月・年・平均・教科・教材集計を確認。クラウドバックアップ権限エラー時に日別集計を取得する模擬テストを実施。
- 未検証：実SupabaseでのSQL実行、実ユーザーの保存データ・共有設定での実機確認。`push_release_version`は空欄のまま（Push通知なし）。

## v1.12.17 学習分析の取得経路・集計ロジック再修正（2026-12-19）
- 原因候補として、`user_data`バックアップ取得が例外になった場合に同じtryブロック内の`study_daily_stats`取得まで中断する制御を確認。バックアップ取得と日別集計取得を独立したtry/catchへ分離し、一方の失敗で他方を止めない。
- クラウドバックアップからは、日付・秒数が有効な記録だけを分析用に採用。該当記録がない場合は`study_daily_stats`へフォールバック。
- クラウド取得エラー時は次回の学習分析表示で再試行する。アカウントID・request sequenceの照合は維持し、別アカウントの遅延応答が表示へ混入しないようにする。
- 教科別集計の重複計上を修正。`subject`がある記録はその教科だけへ計上し、主教科がない旧形式で`subjects`配列だけがある場合に限り均等配分する。
- 教材別集計は登録済み教材だけに限定せず、記録側に残る教材ID・教材名からも集計対象を生成する。
- 学習履歴検索の教科条件は部分文字列一致をやめ、教科名の完全一致へ変更。
- 記録の削除・書き換え、共有設定、RLS、クラウド同期先の変更は行わない。
- 静的検証：JavaScript構文、HTML ID重複、静的DOM参照の欠落、分析要素ID、バージョン・CSP整合を確認。重複関数名なし。
- ロジックテスト：`user_data`取得が権限エラーになるケースで`study_daily_stats`へフォールバックし、数学1,200秒・英語600秒の2レコードを生成することを確認。30分のサンプル記録で今月30分・今年0.5時間・日平均30分・教科別30分・教材別30分を確認。複数教科に分割された2レコードが各教科へ重複計上されず、合計2,400秒になることを確認。
- 未検証：実ユーザーのSupabase応答、保存データの実スキーマ、実ブラウザでの画面表示。
- 未解決時に原因を特定できるよう、学習履歴欄にクラウド取得エラーを表示する既存表示を維持。

## v1.12.16 学習分析・月別ヒートマップ初期表示（2026-12-19）
- 学習量ヒートマップの描画をページ初期化時にも実行し、学習分析を開いた時点で月別カレンダーを表示する。
- 学習時間フィールドの互換性を拡張。`duration`、`totalSeconds`、`studyTimeSeconds`、`time_seconds`などを秒数として認識し、分・ミリ秒の別名も正規化する。
- 教科別集計は`subject`と`subjects`の両方を照合する。教材別集計は`materialId`に加えて、IDがない旧形式データの`materialName`／`material`も教材名で照合する。
- 保存済み学習記録の変更・削除・再同期は行わない。集計時の読み取り互換性のみ変更。
- CSPインラインスクリプトSHA-256を再計算し、APP_VERSION・Service Workerキャッシュ名を同期。
- 静的確認：変更対象の文字列置換、CSP SHA-256自己テスト、旧形式フィールド対応、既存の年別・日別切替イベントの維持を確認。
- 未確認：実ユーザーの保存データを用いたブラウザ実機での集計結果。公開反映後、学習分析の各数値・教科別・教材別表示の確認が必要。

## v1.12.12 自己メンション通知・管理者グループ一覧（2026-12-19）
- メンション対象抽出の`p.id !== actor.id`条件を削除し、送信者本人も対象に含めた。グループ参加者の照合、アカウント停止者除外、ブロック関係の除外は維持。
- 重複通知対策：お知らせは`source_key=group-mention:<message_id>:<recipient_id>`でupsertし、Pushは`group_mention_push_events`のメッセージID＋受信者ID一意制約で一度だけclaimする。並行した同一イベント処理では片方のみが送信権を取得する。全購読先で送信失敗した場合はclaimを削除して再試行可能にする。既に成功した端末への再送は行わない。
- 管理者ページを「アカウント・グループ一覧」に変更し、タブ切替・検索・非同期応答の世代番号とアカウントID／step-up token照合を実装。検索表示はクライアント側で行い、一覧取得を連打しても古い応答で新しい表示を上書きしない。
- ガイドのメンション説明を更新。APP_VERSION、app-status、Service Workerキャッシュ名、CSPインラインスクリプトハッシュを同期。
- 静的確認：送信者除外条件が残っていないこと、通知一意キーが維持されていること、管理者APIにstep-up検証があること、一覧HTMLのID参照・イベント登録を確認。
- 未確認：Supabase Edge Functionの再Deploy、実アカウントによる自己メンションPush、複数購読端末への配信、管理者グループ一覧の実DB表示。これらはSupabase Dashboardで両Edge Functionを再Deploy後に実機確認が必要。

## v1.12.4 メンションPush送信エラーの診断性改善（2026-12-18）
- 現象：メンション自体は登録されるがPush送信で失敗し、画面では失敗件数しか確認できなかった。
- 原因切り分け：Push ServiceのHTTPステータス、応答本文、送信先ホストを端末ごとに記録し、Edge Functionのレスポンスに最大20件を返す。購読なし・VAPID未設定も別状態として返す。
- アプリ側はHTTPステータスと送信先ホスト・理由をエラー表示に含める。
- 404/410の期限切れ購読削除、全端末送信失敗時の再試行マーカー解除を維持。
- Supabase SQL変更なし。push-notifications Edge Functionの再Deployが必要。
- 静的確認：メンション処理の権限検証、対象ユーザー抽出、通知upsert、重複送信制御、期限切れ購読削除を維持して診断情報のみ追加。実Push配信は未検証。

## v1.12.3 参加者端末のPush購読登録修正（2026-12-18）
- 原因：Edge Functionのsubscribeアクションがdb.rpc('claim_push_subscription', ...)を呼び出していたが、既存migration・初期構築SQLに関数定義がなく、購読登録がDBエラーで失敗する状態だった。
- 影響：購読情報がpush_subscriptionsへ保存されない参加者端末は、メンション・一斉通知・予約通知などのPush配信対象にならない。管理者端末に既存購読が残っている場合、管理者だけ受信できる状態になり得る。
- 対応：supabase/v1_12_3_migration.sqlでPush購読テーブルを冪等に作成し、claim_push_subscription(uuid,text,jsonb)を追加。endpoint単位の原子的upsertとし、別アカウントが所有するendpointは更新せずfalseを返す。SECURITY DEFINER関数のsearch_pathは空に固定し、実行権限をservice_roleのみに限定。
- supabase_setup.sqlにも同じテーブル・RPC定義を追加。Edge Functionの既存呼び出し仕様は変更しないため、push-notificationsの再Deployは不要。
- SQL実行後、各参加者が自身の端末で通知を再度ONにし、購読登録を行う必要がある。既存のブラウザ購読が残っている場合も再度ONにする。
- 静的確認：RPC呼び出しとSQL引数・戻り値、endpoint所有者保護、RLS・権限、バージョン・Service Workerキャッシュ・CSPハッシュを確認。実Supabase SQL実行・複数端末Push配信は未実施。

# 保守メモ

## v1.12.2 メンション通知DB修正（2026-12-18）
- APP_VERSION更新に伴い、index.htmlのインラインスクリプトSHA-256 CSPハッシュを再計算して一致を確認。
- 原因：`app_notices_source_key_uidx`が`WHERE source_key IS NOT NULL`付きの部分一意インデックスで、PostgRESTの`upsert`が生成する`ON CONFLICT (source_key)`から一意制約として推論できなかった。
- 影響：メンション通知の`app_notices.upsert`が失敗し、Edge Functionが500を返す。予約Pushの`source_key` upsertにも同じ問題があった。
- 対応：`supabase/v1_12_2_migration.sql`で既存インデックスを削除し、`source_key`全体の通常一意インデックスを作成。PostgreSQLの通常一意インデックスはNULL値の複数登録を許容するため、既存のNULL行への影響なし。
- Edge Functionのメンション検証・ブロック判定・重複防止ロジック自体は維持。`push-notifications`の最新コードをSupabaseへ再Deployする。`username-auth`は変更なし。
- アカウント削除RPC・ホワイトボード描画／消去・タイマー／教材登録ロジックは今回変更していない。
- 静的確認のみ。SQL実行、Supabase Edge Function実行、Push実配信は利用者側の反映後に確認が必要。

## v1.12.1 ホワイトボード消しゴム表示（2026-12-18）
- 消しゴム選択中はボタンを赤系の高コントラスト表示にし、「消しゴム ON」と状態を明示する。
- 切替時にホワイトボードの状態説明も更新。描画・消去・Undo/Redo・共有同期のデータ処理は変更しない。
- CSSとボタン表示のみの変更のため、Supabase SQLおよびEdge Functionの変更・再Deployは不要。


## 管理者アカウント管理（2026-12-17）
- `supabase/admin_management_migration.sql` をSupabase SQL Editorで一度実行し、`app_users.is_admin` / `is_disabled` と管理操作監査ログを追加する。
- 初回管理者はSQL Editorから既存ユーザーを指定して昇格する。ユーザー名を正確に指定し、更新対象が1件であることを先にSELECTで確認する。ブラウザ側から管理者権限を付与するAPIは設けない。
- Edge FunctionはSupabase Auth JWKSでBearer JWTを検証し、DB上の `is_admin=true` と `is_disabled=false` を毎回確認する。フロントエンドの表示制御は認可の代替ではない。
- パスワード再設定時はPBKDF2-SHA256でハッシュ化し、全refresh sessionを失効させる。既に発行済みのaccess JWTは最長15分有効なため、即時失効ではない。
- アカウント停止時はログイン・refreshを拒否し、refresh sessionも失効させる。既存access JWTは最長15分有効。管理者アカウントと自分自身は停止できない。
- 管理操作は `admin_audit_logs` に記録し、パスワードやトークンは記録しない。
- Edge Functionの更新後はDashboardで `username-auth` を再Deployする。Verify JWTは従来どおりOFF（関数内でJWT検証）。JWT Signing KeysのRotateや削除は不要。


## ヒントページ・管理者報告・セキュリティ確認（2026-12-17）
- `index.html` に「ヒント」ページを追加。基本操作、主要機能、FAQ、管理者への報告フォームを掲載。
- 報告機能はログイン必須。 `username-auth` Edge Function経由で送信し、DBの `admin_reports` に保存する。利用者は自分の報告一覧を直接読めず、管理者APIだけが一覧・状態更新できる。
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
- 管理者専用ナビゲーション `adminNav` と `page-admin` を追加。 `admin_status` のサーバー応答で管理者と確認できた場合のみ表示し、 `showPage('admin')` 側でも非管理者の遷移を拒否する。既存の `adminPanel` を設定ページから移動し、アカウント管理・報告一覧・手動Push送信をまとめる。
- 新規登録フォームに `signupEnablePush` を追加。選択時は登録ボタンのユーザー操作中に `Notification.requestPermission()` を要求し、アカウント登録成功後にService Worker Push購読を登録する。通知許可拒否や購読失敗でアカウント登録自体を取り消さない。
- `enablePushNotifications(requestPermission=true)` とし、登録時は許可取得済み状態で呼び出す。既存ユーザー向け設定タブの手動有効化・解除UIは維持。
- カウントダウンタイマーは残り5分、1分、終了を一度ずつ `timer_event` としてEdge Functionへ送る。通知済み状態はタイマーセッション中に保持し、モード変更・リセット・新規計測時に初期化。
- `timer_event` はログインJWTを検証し、対象ユーザー自身の `push_subscriptions` にのみ送信。イベント名は許可リストで固定し、クライアント任意の通知本文を受け付けない。タイマーはクライアント実行のため、ページ/ブラウザを完全終了した状態での発火は保証しない。
- `automation_broadcast` は `PUSH_AUTOMATION_SECRET` ヘッダー一致時のみ実行し、Web Push購読者全員へ送信。通常の利用者JWTだけでは呼び出せない。
- `.github/workflows/push-update-notifications.yml` は `app-status.json` の変更を監視。メンテナンス開始、メンテナンス終了、バージョン変更時にEdge Functionへ通知を依頼する。GitHub Actions Secret `PUSH_AUTOMATION_SECRET` とSupabase Edge Function Secret `PUSH_AUTOMATION_SECRET` の一致が必要。
- 今回のSupabase変更は既存 `push_subscriptions` テーブルを利用するためSQL追加なし。 `push-notifications` Edge Functionの再DeployとSecret追加が必要。
- アップデート中通知の運用：作業開始時に `app-status.json` の `maintenance:true` をコミット。作業完了時に `maintenance:false` と新バージョンをコミット。開始・完了の各状態遷移を自動通知する。


## 通知予約・テンプレート・ホワイトボード（2026-12-17 / v1.2.3）
- 「送信テスト」テンプレートは管理者本人の購読端末だけに送信し、全利用者への誤送信を防止。予約通知では送信テストテンプレートを適用不可。
- 管理者一斉通知に定型テンプレート（リリース、メンテナンス開始、完了、送信テスト）と端末保存の独自テンプレートを追加。テンプレートは入力欄へ反映するだけで、送信前確認は従来どおり維持。
- 通知予約：`scheduled_push_notifications`をservice_role専用で管理。管理者step-up JWTで作成・一覧・取消を認証。予約日時は1分後〜365日、タイトル60文字、本文300文字。
- `pg_cron`を毎分実行し、`pg_net`でEdge Function `dispatch_scheduled`を呼び出す。Cron用秘密値はVaultで生成し、SQL結果をEdge Function Secret `PUSH_CRON_SECRET`へ設定。Edge Functionは `claim_due_scheduled_push_notifications` の `FOR UPDATE SKIP LOCKED`により同時実行での二重取得を防止。送信失敗は5分後に最大3回まで再試行。
- 個人用ホワイトボードはlocalStorage保存、オフライン対応。グループ用は `group_whiteboards` とRLSでメンバー限定共有。10秒間…


## 2026-12-18 管理者画面・訪問推移・アカウント名の修正
- 管理者機能のアカウント一覧を独立した画面へ分離し、管理者機能ページから遷移する構成に変更。
- アカウント一覧は `profiles.username` / `profiles.display_name` を正として取得し、`app_users` 側に古いユーザー名が残っていても最新のプロフィール名を表示・検索するよう修正。
- 直近30日の訪問推移はカード幅に収まるよう30列を縮小し、日付ラベルを日だけの表示に変更。
- 管理者認証の期限切れ・ロック時はアカウント一覧画面から管理者機能ページへ戻す。
- 今回の変更でヒントタブの説明と機能の不一致は発生しないため、内容変更なし。


## 管理者アカウント一覧のprofiles権限修正（2026-12-18）
- `username-auth` の `admin_list` が `profiles` を参照する際、`service_role` にSELECT権限がなく PostgreSQL `42501 permission denied` が発生する問題を確認。
- `supabase/admin_profiles_read_permission_migration.sql` を追加。`public.profiles` のSELECT権限だけを `service_role` に付与する。一般ユーザーの権限やRLSポリシーは変更しない。
- Supabase SQL Editorで同SQLを一度実行する。Edge Functionのコード変更ではないため、SQL適用後の再Deployは不要。
- ヒントページの説明・機能に変更はないため内容変更なし。


## 2026-12-18 学習記録修正・学習カレンダー・テスト通知（v1.7.0）
- 学習タイマー終了後の学習内容欄を複数行の任意入力に変更。内容は従来の `records.note` に保存し、空欄でも記録可能。
- 学習記録は日本時間で当日・前日のみ編集可能。2日前以前は確定扱い。開始・終了は分単位で入力し、同一日内の終了が開始より後であること、別セッションの既存時間帯と重複しないことを保存前に検証する。
- 修正時は学習内容の入力を必須とし、同じセッション・同じ日付の複数教科レコードを一括更新する。修正済みフラグ・修正時刻・修正内容を記録し、一覧に「（修正）」を表示する。複数教科分の秒数は教科数で按分する。
- ダッシュボードの「今週の学習時間」数値・棒グラフを削除し、週別・日別の時刻帯グラフを持つ学習カレンダーに統合。週は月曜始まり、日別は24時間横軸。教科ごとに決定的な色を割り当て、帯のtitle属性で学習メモを確認できる。
- 塾の時間帯もダッシュボードの帯グラフに表示。塾設定の曜日表示・保存順、月別カレンダー、年別ヒートマップを月曜始まりに統一。
- 塾の個別設定保存時は、曜日フォームの現在値を先に保存してから例外日を保存する。例外保存後に曜日フォームを再描画しないため、入力中の時間・チェック状態が消えない。
- ナビゲーションから「ヒント」を削除し、設定画面上部の「ガイド・報告を開く」から同画面へ移動する。画面中は設定ナビをアクティブ表示する。ガイド内の古いタブ名・共有説明を更新。
- 「テスト対策」と「宿題・学習管理」の画面を「テスト・タスク管理」に統合。既存のテスト・タスク機能とIDは維持し、遷移先のみ統合。
- テストごとの毎日Push通知は `test_push_reminders` にユーザー単位で保存し、毎日08:00 JSTに `push-notifications` Edge Functionから配信する。テスト当日も通知対象。 `test_push_reminder_events` の複合主キーで同日の重複配信を防止する。お知らせテーブルには挿入しない。
- 新規SQL `supabase/test_push_reminders_migration.sql` をSupabase SQL Editorで一度実行する。既存のVault secret `study_motivate_push_cron_secret` / Edge Function Secret `PUSH_CRON_SECRET` を再利用する。新しいSecretの追加は不要。
- `supabase/functions/push-notifications/index.ts` を最新版へ全置換して再Deployする。Verify JWTはOFFのまま（関数内でJWTとCron secretを検証）。`username-auth` の再Deployは不要。
- `app-status.json` と `APP_VERSION` を1.7.0へ更新。ヒント相当の「ガイド・報告」本文とリリースノートを現行仕様に合わせて更新。
- `sw.js` のキャッシュ名を `study-motivate-shell-v1.7.0` へ更新し、旧キャッシュを既存のactivate処理で削除する。
- 要実機確認：SQL移行後にテスト通知を登録し、次回08:00 JSTの配信、Push購読なしのユーザーがエラーにならずスキップされること、同日二重配信防止、学習時間修正の境界・重複拒否、フレンド共有時のメモ表示。


## 2026-12-18 グループ招待・退出承認・学習分析修正（v1.8.0）
- 学習分析の秒数集計で、秒数・分数が数値文字列または別名フィールドで保存されている記録も数値として扱う。日付は `date` / `study_date` / 開始時刻から正規化し、日別・週別・連続記録・分析一覧・累計の集計に共通適用する。
- 管理者の「直近30日の訪問推移」は、棒グラフのホバー情報に日付・訪問者数・APIが返す場合は訪問回数・登録ユーザー・新規訪問者・再訪問者を表示する。
- グループ詳細の招待情報にフレンド選択欄を追加。承認済みフレンドのみ選択可能で、`create_group_invite` RPCがメンバー権限・フレンド関係・ブロック状態・重複招待をサーバー側で検証する。招待先には `app_notices` とPushを送信する。
- `group_action_requests` と `group_action_push_events` を追加。申請状態はサーバーでロックして一度だけ処理し、Pushイベントは複合主キーで重複送信を防ぐ。認証ユーザーの `group_members` 直接DELETE権限を取り消し、承認RPC以外からの退出を禁止する。
- Supabase SQL Editorで `supabase/group_invitation_exit_approval_migration.sql` を一度実行する。
- `supabase/functions/push-notifications/index.ts` を最新版へ全置換して再Deployする。Verify JWTはOFFのまま。既存のVAPID Secretsを再利用し、新規Secretは不要。
- `APP_VERSION` / `app-status.json` / Service Workerキャッシュを1.8.0へ更新。
- 追加確認：分析画面を開くたびに保存済みデータを再読込し、日付の `YYYY-MM-DD` / `YYYY/MM/DD`、秒数・分数の数値文字列も集計対象にする。ダッシュボード・日別集計・週別集計・連続記録にも同じ正規化関数を適用する。
- 管理者訪問グラフは棒だけでなく日別カラム全体にホバー領域を設け、日付・訪問者数・応答に含まれる追加指標をカスタムツールチップで表示する。ガイド・報告の機能一覧とFAQに直接招待・退出承認の説明を追加。
- 学習分析ゼロ表示の原因候補を根本修正：旧 `load()` は `version===2` に加えて `materials` / `tasks` / `subjects` がすべて配列であることを必須とし、どれか一つ欠けるだけで全データを `defaults()` に置き換えていた。記録配列が存在するデータはバージョン差や他配列欠落があっても記録を保持し、欠落した他項目のみ既定値で補完する。記録配列内の不正なnull要素は除外する。


## 2026-12-18 アカウント別端末保存・グループ通知修正（v1.9.0）
- 学習データの保存キーを `studyMotivate.data.v2:user:<app_users.id>` と `studyMotivate.data.v2.guest` に分離。ログイン成功・セッション復元時に対象アカウントのデータを再読込し、ログアウト時はゲスト領域へ戻す。保存処理も常に現在の保存領域へ書き込む。
- 既存の共通キー `studyMotivate.data.v2` / `studyMotivate.data.v1` は初回移行用に残す。最初にログインしたアカウントへ一度だけ既存データを引き継ぎ、`studyMotivate.data.v2.owner` に所有者IDを記録する。以後、別アカウントは既存共通データを読み込まない。初回引き継ぎ時にゲスト領域の複製を削除し、同じ端末上のゲスト表示との混在も防ぐ。
- アカウント切替時は `data=load()` の後に `renderAll()` を実行し、前アカウントの学習記録・教材・タスク・テスト・日誌が画面に残らないようにする。クラウド同期は現在の `onlineUser` のみを対象にする。
- グループ通知のCHECK制約違反は、既存の許可済み `notice_type='system'` を使って回避。招待・退出依頼・結果の種別は `source_key` の `group-action:invite:<uuid>` / `group-action:exit:<uuid>` / `group-action-result:<uuid>` で識別する。承認後は依頼元通知のsource_keyを処理済みに変更し、同じ申請を再操作できないようにする。
- Supabase SQL Editorで `supabase/group_invitation_exit_approval_migration.sql` を再実行し、RPC関数を更新する。テーブルはIF NOT EXISTS、列はIF NOT EXISTSのため既存環境でも再実行可能。Edge FunctionのPush処理自体は変更不要。
- フレンド申請カードから内部UUID末尾表示を削除。学習カレンダーの塾帯はopacity 0.22で表示。管理者訪問推移の下部ラベルは月/日形式の日付のみ。
- リリース告知 `app-status.json` の文面・release_notesには管理者機能の変更を含めない。管理者グラフの変更は利用者向けお知らせ・Push通知の対象外。
- `APP_VERSION` / `app-status.json` / Service Workerキャッシュを1.9.0へ更新。
- 要実機確認：同一ブラウザでアカウントA/Bを順にログイン・ログアウトし、記録・教材・タスク・テスト・日誌が混在しないこと。旧共通キーから初回移行したデータが一つのアカウントにだけ引き継がれること。招待・退出申請・承認結果のお知らせ表示とPush配信。SQL適用前は新しいsource_key通知が動かない。
- 追加の競合対策：保存済みログインセッションがある起動直後は、ユーザーIDの復元が完了するまでゲスト領域を読み込まず初期表示を空にする。セッション復元後にアカウント別領域を読み込むため、初期化待ちの短時間にゲスト／別アカウントの記録が表示されない。ゲスト領域は所有者マーカー設定後も独立して読み書き可能とする。


## 2026-12-18 学習分析・Push再試行・退出申請者表示（v1.9.2）
- 学習時間の集計関数を拡張し、`seconds` / `duration_seconds` / `durationSeconds` / `study_seconds` / `total_seconds` / `elapsed_seconds` / 分数系の値を読み取り、値がない場合は開始・終了時刻から秒数を算出する。0秒の旧データに分数や時刻情報がある場合も集計できるようにする。
- テスト通知は送信失敗があった場合に当日の重複防止イベントを削除し、次回の08:00 JST実行で再試行できるようにする。成功済みの通知はイベントを維持し、二重配信を防止。
- グループ招待・退出申請Pushは、購読・VAPID設定の確認後に重複防止イベントを登録。Push送信失敗時はイベントを解除し、再試行可能にする。失敗件数がある場合はHTTP 503を返す。
- 退出申請のお知らせ本文に申請者の表示名（未設定時はユーザーID）を含める。既存の未処理退出申請通知もSQL実行時に更新。
- Supabase SQL Editorで `supabase/group_invitation_exit_approval_migration.sql` を再実行する。`supabase/functions/push-notifications/index.ts` はEdge Function `push-notifications` に全置換して再Deployする。新しいSecretや追加テーブルは不要。
- `APP_VERSION` / `app-status.json` / Service Workerキャッシュを1.9.2へ更新。ガイド・報告の既存機能説明は現行仕様と矛盾しないため、変更なし。
- 要実機確認：学習分析の既存記録集計、退出申請通知の名前表示、テスト通知・グループ通知の送信失敗後の再試行、Push購読がない場合のお知らせ保持。


## プッシュ通知の端末登録保持（v1.9.3 / 2026-12-18）
- ログアウト処理から `disablePushNotifications(true)` の呼び出しを削除。ログアウト時にサーバー側の購読レコードもブラウザ側のPushSubscriptionも解除しない。
- 端末の購読登録はアカウント単位でSupabase `push_subscriptions` に紐づく。ログアウト後も直前に登録したアカウント宛ての通知は端末に届く。
- 通知を停止する場合は、設定画面または管理者機能の「この端末の通知を解除」を明示的に実行する。この操作はサーバー側登録とブラウザ側購読の両方を解除する。
- 共有端末ではログアウト中も前のアカウント宛て通知が表示されるため注意。別アカウントで使う場合は、必要に応じて前アカウントで端末通知を解除してから登録し直す。
- SQL変更・Edge Function変更なし。HTML/Service Workerのみ。


## グループ招待承認通知の参加者表示（v1.9.4 / 2026-12-18）
- `respond_group_action(uuid, boolean)` の招待承認処理で、招待を受けたユーザー（`recipient_id`）のプロフィールを取得する。
- 招待者宛ての結果通知本文を「グループ名に表示名さんが参加しました。」に変更。表示名が未設定の場合はusername、いずれも取得できない場合は「メンバー」を使用する。
- 退出承認・招待辞退の文面と処理、権限検証、行ロック、重複操作防止は維持。
- `supabase/group_invite_joiner_notice_migration.sql` をSupabase SQL Editorで実行する。関数置換と既存通知の本文更新を同じトランザクションで行う。Edge Functionの変更・再Deployは不要。
- SQL適用前に作成された通知も、該当する承認済み申請と参加者プロフィールが残っている場合は名前付き本文へ更新する。
- 要実機確認：招待を承認し、招待者側のお知らせに参加者名が表示されること。表示名未設定時のusernameフォールバックも確認。


## 学習分析の再修正・関連コード走査（v1.9.5 / 2026-12-18）
- `renderAnalysis()` から `load()` の再実行を削除。画面描画のたびに永続データを読み直し、現在の `data` を古い内容で置き換える競合経路をなくした。
- `renderAll()` は分析画面が表示中の場合に `renderAnalysis()` も再実行する。ログインセッション復元後およびクラウドバックアップ復元後の表示が更新される。
- `seconds()` は秒・分・ミリ秒の複数表記、開始終了時刻、`timeRanges` の合計を扱う。正の明示値を優先し、存在しない場合に限り時刻差へフォールバック。
- `recordDate()` は日付文字列を実在日付として検証し、日本時間での開始日時、時間範囲の開始日時にもフォールバックする。
- 教科別集計は `subject` がある記録ではその教科だけに計上。複数教科セッションを全教科に重複計上する問題を修正。
- 平均学習時間の対象日は正の学習時間がある日だけとし、塾時間を含める。
- 変更対象：`index.html`、`app-status.json`、`sw.js`、`version.md`、`README.md`、本ファイル。Supabase SQL・Edge Function変更なし。
- 静的検証：バージョン整合、置換対象の存在、関数定義の重複なし、分析画面の再描画経路、集計フィルタ条件を確認。ブラウザ実データでの集計・描画は未検証。


## リリースPush通知の対象を大規模更新に限定（2026-12-18）
- GitHub Actions `.github/workflows/push-update-notifications.yml` のバージョン変更通知に明示的な判定を追加。
- `app-status.json` の `push_release_version` と `version` が一致し、かつ前回バージョンと異なる場合だけ、アップデート告知Pushを送信する。
- 小規模な修正・保守更新では `push_release_version` を空文字のままにする。大きな改善を含むリリースだけ、公開時に `push_release_version` をそのリリースの `version` と同じ値に設定する。値はバージョン文字列と完全一致で判定されるため、古い指定値が残っていても後続バージョンの通知は発生しない。
- メンテナンス開始・終了の通知、管理者による手動一斉通知、タイマー・テスト・グループ等の個別通知は変更せず維持。
- 今回の変更では現在の `version=1.9.5` と `push_release_version=""` を設定。バージョン番号を変更していないため、今回の設定変更自体ではリリースPush通知は送信されない。
- Supabase SQL・Edge Function・Secretの変更や再Deployは不要。GitHub Actionsの既存 `PUSH_AUTOMATION_SECRET` を再利用。


## 学習カレンダーの日付入力のアクセシビリティ改善（v1.9.6 / 2026-12-18）
- PageSpeed Insightsで指摘された `#dashboardCalendarDate` に `aria-label="学習カレンダーの日付を選択"` を追加。表示レイアウトを変えず、支援技術が入力目的を識別できるようにした。
- アプリバージョンとService Workerキャッシュを1.9.6へ更新。
- `app-status.json` の `push_release_version` は空欄を維持。小規模なアクセシビリティ修正のためアップデートPush通知は送信対象外。
- ガイド本文に当該UIの説明はなく、古い操作説明もないため変更不要。
- 静的確認：対象IDのinputにaria-labelが一つだけ存在すること、バージョン表記の整合、Service Workerキャッシュ名を確認。PageSpeed Insightsの再計測は未実施。


## プロフィールの学習記録カレンダー追加（v1.9.7 / 2026-12-18）
- 他ユーザーのプロフィールに直近730日分の日別学習記録カレンダーを追加。
- 本人のプロフィールも学習時間共有がオンの場合にカレンダーを表示。オフの場合は非表示。
- 既存のフレンド・グループ共有・ブロック判定を維持するSQL関数更新を追加。
- 「ガイド・報告」の既存説明に古いプロフィール表示仕様はなく、追記不要。
- 更新通知は小規模更新のため送信対象外（push_release_versionは空欄）。
- SQL migrationの実行と実ブラウザでの表示確認は未実施。


## プロフィールの学習カレンダーをダッシュボード形式へ修正（v1.9.8 / 2026-12-18）
- v1.9.7で誤って月別ヒートマップとして実装していたプロフィールのカレンダーを、ダッシュボードと同じ週別・日別の時間帯表示へ変更。
- 日付選択と前後移動、教科別カラー、日別合計を表示。プロフィールでは学習メモ・教材名を返さず、共有許可済みの時間帯と教科だけを表示する。
- `supabase/profile_learning_calendar_migration.sql` に `study_daily_stats.time_ranges` の補完と、直近730日分の時間帯データ返却を追加。既存の公開範囲・フレンド・グループ共有・ブロック判定は維持。
- SQLファイルは既存の同名関数を置き換えるため、Supabase SQL Editorで最新版を全文再実行する必要がある。
- 「ガイド・報告」に旧ヒートマップ仕様の説明はない。今回の表示仕様に合わせてREADMEのプロフィール説明を更新。
- 小規模な修正のため `app-status.json` の通知文と `push_release_version` は空欄を維持し、アップデートPushは送信しない。
- 静的確認ではHTMLの旧月別カレンダー要素・関数が残っていないこと、SQLの730日範囲・メモ除外・既存権限判定を確認。Supabase SQL実行と実ブラウザ確認は未実施。


## 学習カレンダーの時刻ツールチップ・更新告知の自動既読（v1.9.9 / 2026-12-18）
- ダッシュボード／プロフィール双方の学習カレンダー帯のtitle属性に、JSTの開始・終了時刻と教科を追加。ダッシュボード側では既存メモも維持。ネイティブのホバーツールチップで表示する。
- `loadNotices()` で「Study Motivate x.y.z を公開しました」形式のリリース告知だけを抽出し、ログインユーザーは `app_notice_reads`、ゲストは専用localStorageへ既読登録する。グループ招待・退出依頼・報告返信・一般お知らせは自動既読にしない。
- 既読登録は既存の通知取得後、未読件数計算前に実施。重複登録は `resolution=ignore-duplicates` で防止。ユーザーID切替時の既存リクエスト無効化判定は維持。
- 「ガイド・報告」に変更対象機能の古い説明はなく、更新不要。
- 小規模修正のため更新Push通知は対象外。`push_release_version` は空欄。
- 静的確認のみ。Supabase既読登録・実ブラウザのホバー表示は未実施。


## 2026-12-18 学習分析・共有同期・設定スイッチ修正（v1.10.0）
- `analysisRecordsForView()` を追加。端末内に有効な学習記録がないログイン状態では、まず本人の `user_data.data.records` を分析用の読み取り専用データとして使用する。バックアップに有効な記録がない場合は、本人の `study_daily_stats` から日別・教科別の集計用レコードを生成する。
- クラウド由来の分析データは `data.records` やlocalStorageへ書き戻さない。バックアップ由来データと日別集計由来データは編集・削除不可として表示し、集計だけからは時間帯詳細を捏造しない。ローカルに有効な記録がある場合はローカル記録を優先する。
- `analysisCloudLoadSeq` とユーザーID照合を追加し、アカウント切替後に古い非同期応答が現在の分析へ混入することを防止。
- `seconds()` / `recordDate()` / `syncSharedStats()` で `time_ranges` 等の別名形式を読み取り、日付を `recordDate()` で統一。教科が欠落した場合の集計先を「全教科」とし、複数教科のみの記録は時間を分配。
- `syncSharedStats()` は端末内の記録が0件または同期対象がない場合、既存の `study_daily_stats` を削除しない。日付の差異による誤削除ループを廃止し、現在のアカウントIDを各書き込み前に再確認。
- 共有タイムラインの表示からメモを除外し、新しい同期データにもメモを含めない。学習メモ・教材名・ページ範囲・メールアドレスを共有しない旨を登録画面・設定画面・ガイドへ反映。
- 通知種別（タイマー節目・連続記録・フレンド学習）と端末プッシュ購読、塾カレンダー表示・勉強時間算入、曜日別塾設定、学習状況共有、登録時通知設定をトグルスイッチ化。端末プッシュ購読の有無・ブラウザ通知許可状態を設定画面に表示。
- `APP_VERSION` / `app-status.json` / Service Workerキャッシュを1.10.0へ更新。小規模保守更新のため `push_release_version` は空欄を維持。
- Edge Functionの変更なし。既存の共有用 `time_ranges` JSONに残るメモを除去するため、`supabase/study_daily_stats_remove_memos_migration.sql` をSupabase SQL Editorで一度実行する。新規同期ではメモを送信しない。
- 静的確認：ID重複なし、直接参照IDの欠落なし、旧Pushボタン参照なし、空データ削除処理なし、同期の日付正規化あり、共有同期へのメモ含有なし、バージョン番号の一致を確認。ブラウザ実機・Supabase接続・Push配信の実テストは未実施。


## 2026-12-18 グループ新着表示・お知らせ整理・UI調整（v1.11.0）
- 管理者端末のPush購読操作をトグルスイッチへ変更。通常設定画面と同じrefreshPushStatus()で購読状態を同期表示。
- グループ一覧とダッシュボードに、最後に確認した時刻より新しい他メンバーのチャットがある場合「新着」マークを表示。既読時刻はアカウント別localStorageに保存。グループ詳細でチャットを読み込むと最新メッセージ時刻まで既読化。
- sendGroupMessage()からgroup_message_event呼び出しを削除。Edge Function側でも同アクションを無効化し、グループチャットのPush・個別お知らせを作成しない。
- 招待・退出申請は参加・承認に必要な既存のお知らせフローを維持。チャット新着通知とは分離。
- お知らせ画面はバージョン更新を専用枠へ分離。通常お知らせは未読→既読、同一状態内は新しい順。更新告知だけを自動既読にする処理は維持。
- PCではサイドメニューを独立スクロール化。幅900px以下ではモバイルナビへ戻す。
- チャット入力欄は初期1行。maxlengthを外し、2000文字以上で警告を表示。送信処理の2000文字上限は維持。
- APP_VERSION / app-status.json / Service Workerキャッシュを1.11.0へ更新。更新Pushは送信しない。
- Edge Function push-notificationsの変更をSupabaseへ再Deployすること。SQL migration不要。
- 静的検証のみ。ブラウザ・Supabase・複数端末の実動作は未確認。


## 2026-12-18 レスポンシブ表示・モバイルナビゲーション（v1.11.1）
- 画面幅900px以下で左サイドメニューを固定式のスライドドロワーに変更。ヘッダー左側のハンバーガーボタンで開閉し、メニュー外タップ・Escキー・ページ選択で閉じる。
- 開閉状態を`aria-expanded`と`aria-label`へ反映。デスクトップ幅へ戻った場合はドロワー状態を解除。
- モバイル時はメイン領域を1カラム化し、既存のカード・フォーム等のブレークポイント調整を維持。
- 「ガイド・報告」にモバイルメニューの操作説明を追加。旧仕様の説明は残っていないことを確認。
- `APP_VERSION` / `app-status.json` / Service Workerキャッシュを1.11.1へ更新。`push_release_version`は空欄を維持し、アップデートPushは送信しない。
- 静的検証：メニュー要素IDの重複なし、開閉イベント・Esc・リサイズ処理の追加、旧900px横スクロールナビCSSの除去、バージョン整合を確認。実ブラウザでのタッチ・表示確認は未実施。


## 更新時の安定性改善・お知らせ表示変更（v1.11.2 / 2026-12-18）
- GitHub Git Data APIのTree APIで、同一更新に含まれるファイルを一つのtreeへまとめ、Commit APIで単一コミットを作成してから`main`のrefを更新する。複数のContents APIコミットが順次公開される中間状態を防止する。ref更新には更新前のhead SHAを指定し、他の更新が先行していた場合は上書きしない。
- 更新バナーの再読み込みは自動実行しない。タイマー計測中・一時停止中で未登録の記録がある場合、学習内容登録パネル表示中、グループチャット入力中・送信処理中・添付選択中、ホワイトボード画面表示中は更新を保留し、利用者へ保存・終了を促す。
- 更新を実行する直前にローカルデータを保存し、待機中Service Workerへ`SKIP_WAITING`を送ってからcontrollerchangeで再読み込みする。待機中Workerがない場合は通常再読み込み。
- Service Workerはインストール時にアプリ入口をキャッシュへ追加できた場合のみインストール完了とし、インストール直後の`skipWaiting()`を廃止。更新操作からのメッセージを受けた場合だけ待機を解除。新Workerのactivate後に旧`study-motivate-*`キャッシュを削除。
- お知らせ画面の「バージョン更新」を「アップデート・運営からのお知らせ」、「お知らせ」を「活動」に改名。上部チップで2分類を切り替え、未読件数と既存の既読管理・自動既読処理は全件共通で維持。
- 「ガイド・報告」に新しいお知らせ分類の説明を追加。旧分類名の説明が残っていないことを確認。
- `APP_VERSION`、`app-status.json`、Service Workerキャッシュ名、`version.md`を1.11.2へ統一。`push_release_version`は空欄。
- 静的検証：HTML内JavaScript構文、ID重複、タブ要素・イベント、旧分類名、バージョン整合、Service Workerの待機解除・キャッシュ削除順を確認。実ブラウザ、実際の更新待機・切替、タイマー復元、複数端末同期は未検証。


## 2026-12-18 安定性・セキュリティ監査（v1.11.3）
- タイマー開始時刻・経過時間・通知済み状態・学習内容入力をアカウント別に端末保存し、再起動後に復元。
- Auth/Supabase REST/Storage/Push通信中、タイマー未登録、学習内容入力中、チャット下書き未保存、共有ボード未同期中は更新・ログアウト・アカウント切替を保留。
- 認証更新のsingle-flight化。401/403以外の通信失敗でセッションを削除しない。保存済みJWTからユーザーIDを復元。
- グループチャット下書きをアカウント・グループ別に保存。送信二重実行を防止。
- 共有ホワイトボードのアカウント別キャッシュ、未同期状態復元、入力上限、削除履歴、Undo/Redo、決定的マージを改善。
- 共有学習時間帯は許可リスト方式とし、session_id・note・任意フィールドを除去。重複セッションを抑止。
- 予約Pushは端末別配送履歴を保存し、成功済み端末への重複送信を抑制。
- SQL migration: supabase/security_stability_hardening_migration.sql。実行未確認。Edge Function変更はSupabase再Deployが必要。Deploy未確認。
- 静的検証：JavaScript構文、ID重複、バージョン整合を確認。実ブラウザ・Supabase・Push・複数端末の実動作は未検証。


## 2026-12-18 総合コード・セキュリティ監査と修正（v1.11.4）
- `index.html`全文の静的監査：インラインJavaScript構文、HTML ID重複、動的HTML挿入、危険API、イベント・タイマー・非同期処理を確認。インラインイベント属性は0件。CSPの`script-src 'unsafe-inline'`を廃止し、単一インラインスクリプトのSHA-256ハッシュ許可へ変更。
- 活動一覧の`loadNotices()`が`source_key`を取得していなかったため、グループ招待・退出申請の承認／辞退ボタンが表示されない不具合を修正。
- 全データ初期化で古いタイマーintervalが残る問題を修正。タイマー状態の削除失敗を検知し、削除できない場合は初期化を中止。カウントダウン分数の変更も端末保存へ反映。
- JSON／クラウド復元時はタイマー・入力・同期・通信・モーダル中の上書きを拒否。クラウド取得中のローカルデータ変更とアカウント切替も検出して復元を中止。
- グループチャットで送信後の一覧再取得が失敗した際、送信済み画像を削除してしまう問題を修正。通信結果が不明な場合は画像を安易に削除しない。下書きの保存・削除失敗表示も修正。
- 複数タブで同時に認証トークンを更新した際、古いタブが新しいrefresh tokenを消す競合を修正。別アカウントのセッションを誤って上書き・削除しないよう変更。
- ブロック中でも`get_public_profile`・`get_friend_request_profiles`・`get_visible_user_presence`がプロフィール情報やオンライン状態を返す経路を修正。グループメンバー一覧でもブロック相手の共有状態は表示しない。
- `profiles_read_self_or_friend`の内側サブクエリで`id`が`friend_requests.id`に解決され得る曖昧参照を`profiles.id`へ修正。
- `friend_requests`のINSERT/UPDATE可能列を限定し、申請者・宛先・作成日時の改変を拒否するトリガー関数の直接EXECUTE権限を除去。
- `create_profile_for_app_user`と`sync_app_username_from_profile`はトリガーとして動作することを確認した上で、PUBLIC/anon/authenticatedの直接EXECUTE権限を除去。
- 共有時間帯JSONをDB側でも許可リスト化。開始・終了時刻、教科、塾区分、補正フラグ、時間帯だけを保持し、`session_id`・メモ・任意フィールドを除去。既存5行を確認し、メモ0行・session_id 0行。
- 共有ホワイトボード統合関数の正規表現判定と数値CASTを段階的CASE式に変更。不正文字列を渡すテストで例外が発生しないことを確認。関連関数の`search_path`を空に固定。
- 破損していた`security_stability_hardening_migration.sql`を一つのトランザクションに再構成し、Supabaseへ適用。予約Push配送履歴テーブルをRLS有効・ポリシーなし（service_role専用）で作成。
- GitHubの`push-notifications`最新ソースとSupabase稼働版に差があったため、最新ソースを再Deploy。稼働版v18、グループチャット通知no-opを確認。
- `study_daily_stats_remove_memos_migration.sql`は別途実行していない。同じ目的のデータ除去を新しい許可リスト型サニタイザーで実施し、DB上の残存件数0を確認。
- Supabase Security Advisor：RLS有効・ポリシーなしの16テーブルは管理・認証・通知イベント等のservice_role専用テーブル。22個のSECURITY DEFINER関数はすべて`search_path=''`。意図したRPC公開と内部判定関数の公開範囲を引き続き確認対象とする。
- Performance Advisor：RLS内の`auth.uid()`再評価、重複SELECTポリシー、未使用インデックス、未索引外部キーの警告を確認。今回、重複ポリシーは未変更。低ユーザー数では性能影響は限定的だが、今後の整理対象。
- GitHub反映：主要コード・SQLは`4d9aac5987942a74d87e6d91af083f94e8951867`。初回Tree反映でバージョン情報4ファイルが欠落したため、メタデータ・保守記録は後続コミットで補完。今回の最終状態は複数コミットであり、単一コミットではない。
- 実ブラウザ操作、実端末Push送信、複数端末の実同期、ブロック状態の実ユーザー間テストは未実施。静的・DBレベルの検証と実機検証は区別する。


## 2026-12-18 機能追加・追加監査（v1.11.5）
- グループチャット入力欄に@メンション候補を追加。現在のグループメンバーだけを候補に表示し、自分自身は候補から除外。ユーザー名を使ったメンション表記を保存し、表示時は既知のグループメンバー名だけを安全に強調表示。
- メッセージ保存後にPush Edge FunctionへメッセージIDを送信。Edge FunctionはJWT本人確認、メッセージ送信者一致、グループ参加、対象ユーザーのグループ所属、アカウント有効状態、双方向ブロック状態をサーバー側で検証。クライアントが指定した受信者IDは信用しない。
- メンションごとに`app_notices`へ個別のお知らせを作成。`source_key`の一意制約でお知らせの重複を防止。Push購読中の全端末へ送信し、メッセージ／受信者単位の配送履歴で重複送信を抑制。自分へのメンション・グループ外ユーザー・ブロック関係者・無効アカウントには通知しない。1メッセージあたり通知対象を最大20名に制限。
- `supabase/group_mention_notifications_migration.sql`でPush配送履歴テーブルを作成。RLS有効・一般ロール権限なし・service_roleのみアクセス。
- ホワイトボード消しゴムはストローク全体を削除フラグ化する方式。共有ボードの決定的マージに乗せ、他端末との同期・Undo/Redo・二本指ジェスチャーとの競合を避ける。線をなぞると交差した線を削除。付箋メモは従来どおりダブルクリックで編集／削除。
- タイマーの学習内容登録から既存の教材登録フォームを呼び出せるように変更。教材保存に失敗した場合は教材配列を復元し、登録後は新教材を今回の記録へ自動選択。既存教材登録・編集処理も保存失敗時のメモリ上の変更をロールバック。
- 左側ナビゲーションとページ見出しを「お知らせ」に戻す。上部の「アップデート・運営からのお知らせ／活動」切替と既読管理は維持。
- ガイド・報告を現行仕様へ更新。通常チャットの新着通知は停止したまま、明示的なメンションは通知される旨を追加。
- 追加監査でCSPがブロックする既存のユニット削除インライン`onclick`をイベント委譲へ変更。CSPハッシュを再計算。
- 静的検証：JavaScript構文、HTML ID重複、インラインイベント属性0件、CSPハッシュを確認。SQL migrationファイルは作成済みだがSupabaseへの適用とEdge Function再Deployは未確認（Supabase接続ツールの内部エラー）。Security Advisorの再確認も未実施。実ブラウザの入力補完・描画操作・実端末Pushは別途実機検証が必要。

- 追加精査で、消しゴム操作中にCtrl+Z／Ctrl+Shift+Zが割り込む競合を確認し、描画・メモ移動と同様に操作完了までUndo/Redoを抑止。`supabase_setup.sql`にもメンション配送履歴テーブルを追加し、新規DB構築時も機能要件を満たすよう整合。
- Supabase接続ツールが内部エラーを返したため、現時点で新規migrationの適用とEdge Functionの再Deployは未確認。コード・SQLはGitHubへ反映済みだが、バックエンド反映完了とは扱わない。

- 監査後の再計算でv1.11.5のCSP SHA-256値に誤りがあったため、正しい値へ再修正。最新の`index.html`インラインスクリプトとCSPハッシュの一致を再検証。

- 教材を学習記録画面から新規登録した際、登録教材の教科を学習内容の選択済み教科にも自動追加。記録保存側の「教科1つ以上必須」条件で新規教材登録後の保存が止まらないよう整合。

- 教材登録時の教科自動選択を反映した後、インラインスクリプトのSHA-256 CSP値も再計算し、ソースと一致させた。

- SHA-256値の生成処理を標準初期定数からの再計算方式に統一し、既知テストベクトル（abc）と実スクリプトのCSPハッシュ一致を確認。


## 2026-12-18 v1.12.0 管理者アカウント削除・総合監査
- `index.html`の管理者アカウント一覧に削除操作を追加。自分自身と他の管理者はUI上で削除対象にしない。Edge Functionでも再認証済み管理者・対象ID・対象の`is_admin`を再検証する。
- `admin_reports`と`group_messages`は既存FKがON DELETE RESTRICTのためRPC内で先に削除。対象ユーザーの投稿が存在したグループIDをRPCから返し、Edge Functionが現所属・作成グループと合わせて`group-chat-images` Storageの画像を削除する。Storage削除失敗はアカウント削除自体を巻き戻さず、管理画面に警告表示。
- `admin_audit_logs.target_user_id`をON DELETE SET NULLへ変更し、`target_username`を追加。`account_deleted`を監査アクションへ追加。削除操作の実行者・対象ユーザー名・日時は残し、削除対象ユーザー行へのFKは残さない。
- `admin_delete_app_user(uuid,uuid)`は`SECURITY DEFINER`かつ`search_path=''`、実行権限はservice_roleのみ。PUBLIC/anon/authenticatedからEXECUTEを剥奪。Edge Functionは`requireAdminStepUp`で再認証を確認してからRPCを呼ぶ。
- 新規SQL `supabase/v1_12_0_migration.sql`を追加。メンション配送履歴テーブル・source_key索引・アカウント削除用RPCを一括適用する。**Supabase SQL Editorでの実行は未実施**。`push-notifications`と`username-auth` Edge Functionの再Deployも未実施。
- v1.11.5のメンション機能は既存の`group_mention_push_events`配送履歴・重複防止・ブロック判定を維持。メンションPushのバックエンド反映にはv1.12.0の統合SQL`supabase/v1_12_0_migration.sql`に配送履歴テーブルとsource_key索引も含めた。SQLは既存migration適用済みでも再実行可能。`push-notifications` Edge Function再Deployが必要。
- v1.11.5の消しゴム（ストローク単位の削除・共有マージ・Undo/Redo）と学習内容登録画面からの新教材登録（既存教材登録フォームを呼び出し、保存後に今回の記録へ自動選択）は維持。新教材登録は既存の保存処理を使い、別の二重登録フォームは追加しない。
- `validBackup()`が`manual`形式を拒否していたため、手動進捗教材のバックアップ復元を許可し、`manualProgress`が0〜100の有限数であることを検証。
- 「ガイド・報告」に新規教材の登録手順とアカウント削除の影響・確認手順を追記。左側「お知らせ」と上部切替の現行仕様を維持。
- `APP_VERSION`、`app-status.json`、`version.md`、Service Workerキャッシュを1.12.0へ更新。`push_release_version`は空欄。
- 静的検証：JavaScript構文解析、ID重複、CSP SHA-256一致、インラインイベント属性、バックアップ形式検証、削除UI/API/RPCの接続を確認。実ブラウザ、Push実配信、Supabase SQL実行、Edge Function再Deploy、実アカウント削除は未実施。

- アカウント削除はサーバー側のクラウドデータを対象とする。端末に保存された`studyMotivate.data.v2:user:<id>`等のlocalStorage、個人用ホワイトボードの端末キャッシュ、ダウンロード済みJSONバックアップは遠隔削除できない。削除確認画面・ガイドに明記し、必要に応じて本人が端末側で削除する。


## メンションPushのgroup_messages権限修正（v1.12.5 / 2026-12-18）
- Supabase Edge Functionログで `code: 42501` / `permission denied for table group_messages` を確認。メンション通知処理がservice_roleで `public.group_messages` をSELECTする際のテーブル権限不足がHTTP 500の原因。
- `supabase/v1_12_5_migration.sql` を追加し、`GRANT SELECT ON TABLE public.group_messages TO service_role;` のみを実行する。一般ロールの権限やRLSポリシーは変更しない。
- `supabase_setup.sql` にも同じGRANTを追加し、新規構築時にも権限が揃うよう整合。
- Edge Functionのコード変更はないため再Deploy不要。SQL適用後、グループチャットでメンションを送り、アプリ内お知らせとPush配信を確認する。
- ガイド・報告（旧ヒント相当）の利用者向け機能説明に変更はないため、本文の変更なし。
- 実SupabaseへのSQL適用とPush配信は未実施。GitHub上のSQL追加だけで修正完了とは扱わない。


## v1.12.6 緊急修正（2026-12-18）
- v1.12.5でCSPのSHA-256ハッシュを誤って設定したため、インラインJavaScript全体がブラウザに拒否され、ボタン操作・認証セッション復元を含むアプリ初期化が停止した。
- v1.12.6ではCSPを `script-src 'self' 'unsafe-inline'` に変更してJavaScriptを復旧。APP_VERSIONとService Workerキャッシュ名を1.12.6へ更新。
- v1.12.5のgroup_messagesへのservice_role SELECT権限SQLは維持。
- CSPのunsafe-inlineは暫定措置。次回、正しいハッシュまたはnonce方式へ戻す。
- 実ブラウザでのログイン・全ボタン操作の実機確認は未実施。ユーザー側でページ再読み込み後に確認が必要。
- ヒント相当の利用者向け機能説明に変更なし。


## v1.12.7 ホワイトボード右ドラッグ移動（2026-12-18）
- `pointerdown`で`button===2`をパン操作として判定し、開始時のポインター座標と表示オフセットを保持。既存の`pointermove`パン処理を再利用するため、ワールド座標の描画データ・メモ座標・共有データ形式は変更しない。
- 右ドラッグ中は描画・消しゴム・メモ選択より先にパン分岐へ入り、Undo履歴や共有同期対象を変更しない。pointer captureと既存のpointerup/pointercancel終了処理を利用。
- キャンバス上の`contextmenu`を抑止し、右ドラッグ中にブラウザーのメニューが開いて操作を妨げないようにする。キャンバス外の右クリック動作には影響しない。
- 操作説明を左ドラッグ描画／右ドラッグ移動へ更新。`APP_VERSION`、`app-status.json`、Service Workerキャッシュ、`version.md`を1.12.7へ統一。Pushリリース通知は送信しない。
- ガイド・報告のホワイトボード操作説明も、左ドラッグ描画・右ドラッグ移動・ホイールズーム・タッチ二本指操作へ更新。
- 静的検証：右ボタン判定の一意置換、既存パン処理の再利用、右クリックメニュー抑止、他のポインター処理の保持、バージョン整合を確認。実ブラウザでのマウス実操作・グループ共有同期は未実施。


## v1.12.7 全文詳細メンテナンス・セキュリティ修正（2026-12-18）
- 対象：mainのv1.12.7。`index.html`、Service Worker、`app-status.json`、`version.md`、`maintenance.md`、Supabase初期構築SQL・各migration・`username-auth`／`push-notifications` Edge Functionを静的確認。
- 重要修正：v1.12.6で暫定許可していたCSPの`script-src 'unsafe-inline'`を廃止し、単一インラインスクリプトのSHA-256ハッシュ許可へ変更。計算したハッシュは `sha256-iTuttSbXkJA3coOPBRhVhee5DvSq8growoqeFdoptjE=`。実スクリプト223,069文字から計算し、SHA-256既知テストベクトル `abc` が `ba7816bf...` と一致することを確認してから採用。インラインスクリプトは1本、外部スクリプトは0本。CSPのstyle-srcは既存のインラインstyle属性を使うためunsafe-inlineを維持（script-srcとは別）。
- バージョン情報の不整合を修正。`index.html`のAPP_VERSION・`app-status.json`・Service Workerキャッシュ名は1.12.7だったが、`version.md`の「現在のバージョン」が1.12.5のまま残っていたため1.12.7へ統一。
- HTML静的検査：ID属性353件に重複なし。動的HTML代入66箇所を確認し、利用者入力・クラウド由来の文字列は`esc()`等でHTMLエスケープする実装を確認。`eval`／`new Function`／`document.write`／`outerHTML`による動的実行・置換は検出なし。`insertAdjacentHTML`は教材ユニット・テスト範囲の行追加2箇所で、既存のエスケープ済み生成関数を使用。
- 認証静的検査：JWT署名・issuer・audience検証、DB側アカウント停止確認、PBKDF2-SHA256 310,000回、ユーザー名/IP単位の試行制限、refresh tokenのハッシュ保存・一回限りのローテーション、管理操作のstep-up tokenを確認。複数タブのrefresh競合時は保存済みrefresh tokenを再読込して新セッションへ追従する既存処理を維持。
- Push静的検査：JWT・管理者再認証、Push endpointのHTTPS/ホスト許可、購読endpointの所有者固定、cron/automation secret、本文サイズ上限、メンション送信者・グループ所属・受信者所属・ブロック関係の検証を確認。CORSはGitHub Pagesのoriginへ固定。
- SQL静的検査：主要SECURITY DEFINER関数のsearch_path固定、RLS、service_role専用テーブル権限、フレンド申請者IDの改変防止、グループ退出承認、アカウント削除RPCの管理者・対象者検証、共有データの許可リスト化を確認。今回SQL migrationの追加・変更は行わず、Supabase SQLの再実行は不要。
- ホワイトボード：端末キャッシュのアカウント別キー、保存失敗時の更新保留、未同期状態、Undo/Redo、決定的マージ、DB側の競合マージを確認。DB migrationは既存適用状態を前提にコード整合性のみ確認し、複数ユーザー同時編集の実負荷テストは未実施。
- Service Worker：新キャッシュ名1.12.7、更新メッセージによる待機解除、activate後の旧キャッシュ削除、ネットワーク優先・オフライン時キャッシュ復帰、app-status.jsonのno-storeを確認。
- ガイド・報告：古い「ヒント」タブは存在せず、現行の「ガイド・報告」を確認。右ドラッグ移動を含むホワイトボード操作、タイマー、教材、学習分析、通知分類の説明は現行UIと一致。今回のCSP修正は利用者向け操作に変更なし。
- 残る制約：この監査はGitHub上の静的コード・SQLレビュー。実ブラウザのCSP適用・全ボタン回帰、実SupabaseのRLS/GRANT/関数定義との一致、Edge Function稼働版のcommit一致、Push実配信、複数端末・同時編集の実動作は直接確認できない。DBに実行済みのmigration一覧も取得していないため、稼働DBの状態を保証しない。
- 今回の変更：`index.html`のCSP hash、`version.md`の現在バージョン、`maintenance.md`の監査記録のみ。Edge Function・SQL・Service Worker・app-status.jsonに変更なし。Edge Function再Deploy、Supabase SQL実行は不要。


## v1.12.8 共有ホワイトボードのDBアクセス制御修正（2026-12-18）
- 追加監査で、アプリが参照・書き込みする`public.group_whiteboards`のCREATE TABLE定義がリポジトリ内の初期構築SQL・既存migrationに存在しないことを確認。既存DBでは別途作成されている可能性があるが、再構築可能性とRLS設定をソースから検証できない状態だった。
- `supabase/v1_12_8_migration.sql`を追加。テーブルがない環境では作成し、既存テーブルがある環境では既存行を保持したままRLS・権限・ポリシーを再設定する。
- `group_whiteboards`の読み取りは有効なグループメンバーに限定。クライアントからの直接INSERT/UPDATE/DELETEを禁止し、書き込みは`merge_group_whiteboard` RPCに限定。
- RPCはSECURITY DEFINER・空search_pathで実装し、`auth.uid()`と`p_updated_by`の一致、グループ所属、アカウント有効状態をDB側で検証。フロントエンドから送るユーザーIDをそのまま信用しない。
- `is_group_member`を更新し、`app_users.is_disabled=false`のユーザーのみグループメンバーとして扱う。これにより無効化済みアカウントの有効期限内access JWTによるグループ操作を拒否。
- 共有ボードのJSONサイズを2MiB以下、メモ500件以下、ストローク3000件以下、各ストロークの点5000件以下に制限。既存クライアントの上限と整合。
- `APP_VERSION`、`app-status.json`、Service Workerキャッシュ、`version.md`を1.12.8へ更新。CSPは1.12.7で計算したSHA-256 hash方式を維持し、バージョン文字列変更後のスクリプトハッシュを再計算。
- Edge Functionコード変更なし。再Deploy不要。Supabase SQL Editorで`supabase/v1_12_8_migration.sql`の実行が必要。
- 実SupabaseへのSQL適用・複数ユーザー同時編集・RLS実アクセスは未確認。SQL実行後にグループメンバー／非メンバー／無効アカウントのアクセス境界を実環境で確認する。

- v1.12.8最終検査：APP_VERSION更新後にインラインスクリプトSHA-256を再計算し、既知テストベクトル`abc`でハッシュ実装を再確認。SQLのJSON配列長チェックは型判定をCASE式に統一し、非配列JSONによる関数例外を回避。


## v1.12.8 SQL検証処理の再修正（2026-12-18）
- Supabase SQL Editorの実行エラー報告を受け、GitHubのmainブランチ上のmigration原文を再取得して内容を確認。報告されたエラー行の旧式 `IF CASE WHEN ...` はGitHub最新版には存在しなかった。
- 原因を断定できない状態で利用者側のコピー操作だけに帰属させないよう、件数上限判定そのものをさらに単純化。メモ・ストローク件数は `jsonb_array_elements(CASE ... END)` の行数をサブクエリで数えてからIF判定する形式に変更し、問題として報告された `IF CASE WHEN` 構文を完全に排除。
- 更新コミット：`84af80a01ca06e22f373efded5b2691a07154d95`。Supabase実環境での実行成功は未確認。
- 今回のエラー位置がGitHub最新版と一致しなかったため、最新版SQLのraw URLを利用して全文を取り直す必要がある。SQL Editorで既存クエリの一部選択実行を避け、ファイル全体を実行する。


## v1.12.9 グループチャット・通知・タイマー修正（2026-12-19）
- メンション通知の呼び出し元は `group_mention_event` を送信し、Edge Functionにも同名の処理が存在することを確認。従来のcatch処理はDB例外の詳細をログに出すだけで、画面には全て同じ「Edge Functionログを確認してください」を返していたため、利用者側で原因を切り分けられなかった。
- Edge Functionの例外処理を改善し、action・PostgreSQL code・message・details・hintをログへ記録。メンション処理では、42501かつgroup_messagesならv1.12.5、42P01かつgroup_mention_push_eventsならv1.12.0、42P10ならv1.12.2のSQL不足を案内する。その他のDBコードも画面に表示する。
- メンション処理は依然として送信元メッセージの本人・グループ所属・対象ユーザーの所属・ブロック状態・アカウント有効状態を検証し、通知対象は本人以外の有効メンバーに限定する。配送履歴による重複送信防止を維持。
- Push通知本文に日本時間の発生時刻を追加。対象はフレンド学習達成、タイマー節目・終了、連続記録リスク、テストリマインド、メンション通知。予約通知や運営告知の任意本文は変更しない。
- タイマーSVGで内側時計の秒針を先に描画し、外側時計の分針を後に描画する順へ変更。秒針が分針より背面になるようにし、針の回転ロジックは変更しない。
- グループチャットの画像添付は5MiBを超えた選択時点で警告を表示し、WebPへ圧縮。最大辺2560pxから開始し、品質と寸法を段階的に調整して4.8MiB以下を目標とする。5MiB以下にできなければ送信を中止。GIFはアニメーション維持用エンコーダーを使用しないため、先頭フレームの静止画WebPへ変換することを画面に明示。
- 圧縮中の送信を抑止し、ファイル選択を連続変更した場合は処理世代番号で古い圧縮結果を破棄。アカウント切替中も圧縮処理を未完了作業として扱う。送信時は圧縮後Fileを利用し、元の5MB超ファイルを誤ってアップロードしない。
- グループチャット入力欄下の固定説明を削除し、動的な文字数警告だけを残す。ガイド・報告に画像圧縮とGIF変換仕様を追記。
- `APP_VERSION`、CSP SHA-256、`app-status.json`、Service Workerキャッシュ名、`version.md`を1.12.9へ更新。CSPハッシュは更新後の単一インラインスクリプト225,584文字から再計算。SHA-256既知テストベクトルabcとの一致を確認。
- `push-notifications` Edge Functionを変更したため、Supabase Dashboardから同関数の再Deployが必要。SQLファイルの変更はないため、この更新に伴うSQL実行は不要。ただし実DBで過去のmigrationが未適用の場合は、新しいエラー表示に従って不足分を適用する。
- 未実施：SupabaseへのEdge Function再Deploy、実際のメンションPush配信、実端末での通知表示、ブラウザでの画像圧縮・GIF変換・5MB境界、タイマー描画の実機確認。GitHub上の静的ソース確認とCSP hash再計算まで。

- タイマー通知の時刻は単なるEdge Function実行時刻ではなく、タイマーの現在区間開始時刻・区間開始時点の累積時間・通知閾値から算出した実際の到達時刻をISO形式でEdge Functionへ渡す。Edge側は妥当な過去7日以内・未来5分以内の時刻だけを採用し、日本時間HH:mmへ整形。ログインなし／API失敗時のローカル通知にも同じ発生時刻を付ける。


## v1.12.10 フレンド・グループ読み込み分離／メンション42501修正（2026-12-19）
- 利用者から「スマホ・タブレットの両方でフレンドとグループが消えた」と報告。GitHub上の実装を追跡したところ、refreshOnlineUi()からloadSocial()をawaitし、loadSocial()内部でブロック一覧・フレンド申請・プロフィール・学習統計・ランキング・リアクションを順番に取得した後、最後にloadGroups()を呼ぶ直列構造だった。最初のRPCまたはフレンド関連APIが一つでも失敗すると、最後のloadGroups()まで到達せず、フレンドとグループの両方が画面に出ない可能性がある。データ削除処理ではなく、読み込み処理の依存関係が原因となり得ることを特定。
- refreshOnlineUi()でloadSocial()とloadGroups()を独立して並行実行し、片方の失敗が他方の描画を妨げないよう変更。失敗時は各一覧にエラーを表示し、「フレンドはいません」「グループはありません」という誤った空状態を出さない。ログイン・プロフィール取得・Presence・分析同期は従来どおり継続。
- loadSocial()末尾からloadGroups()呼び出しを削除し、二重ロードと依存関係を解消。フレンド解除・ブロック・グループ退出・グループ削除・DB削除の処理は変更していない。
- メンション通知Edge Functionは送信者メッセージをgroup_messagesから、参加者をgroup_membersからservice_roleでSELECTする。既存v1.12.5 migrationはgroup_messagesのみGRANTしていたため、group_membersの権限不足が42501の原因候補として残っていた。新規supabase/v1_12_10_migration.sqlで両テーブルのSELECTをservice_roleへ付与する。
- Edge Functionのエラー診断でPostgreSQLのmessage/details/hintを結合して対象テーブルを特定しやすく変更。42501の場合は新migrationを案内。初期構築SQLにも同じGRANTを反映。
- ガイド・報告に一覧が見えない場合の確認事項を追加。データが削除されたと誤認して再登録・削除を行わないよう案内。
- CSP SHA-256は変更後の単一インラインスクリプトから再計算。Service Workerキャッシュ、app-status.json、version.md、APP_VERSIONを1.12.10へ統一。
- 静的確認：loadSocial/loadGroupsの独立実行、Edge Functionの42501診断、migration GRANT、バージョン整合、CSPハッシュ一致を確認。Supabase実DBのGRANT状態、実際の42501発生テーブル、ユーザーのレコード残存状況、実端末表示、Edge Function再Deploy、Push実配信は未確認。


## v1.12.11 メンション通知のDB権限を全面補完（2026-12-19）
- v1.12.10のGRANT対象はgroup_messages/group_membersのみであり、メンション処理の後続クエリで使用するprofiles、study_groups、blocks、app_users、push_subscriptions、app_notices、group_mention_push_eventsの権限が不足する可能性が残っていた。
- Edge Functionのgroup_mention_event処理を全行追跡し、読み取り対象7テーブル、通知INSERT、重複防止イベントのSELECT/INSERT/DELETE、期限切れPush購読のDELETEを整理。service_roleへ必要な操作だけを付与するv1_12_11 migrationを追加。
- 初期構築SQLにも同じ権限を反映。authenticated/anonの権限やRLSポリシーは変更しない。
- 42501診断は不足テーブル名を抽出し、v1_12_11_migration.sqlとEdge Function再Deployを案内する。ログにはPostgreSQLのmessage/details/hintを記録し、レスポンスにはエラー本文の一部を付与。
- バージョン表記、Service Workerキャッシュ、app-status、CSP SHA-256を1.12.11へ更新。
- 未確認：Supabase SQL実行後の実権限、Edge Function再Deploy、実際のメンション通知・Push配信。Supabaseログが未共有のため、直前の42501が発生した正確なテーブルは確定していない。


## v1.12.13 ホワイトボード同期容量制約の不一致修正（2026-12-19）
- 利用者報告の同期エラー `new row for relation "group_whiteboards" violates check constraint "group_whiteboards_board_data_check1"` を調査。
- Supabase実DBの制約定義を確認。board_dataがJSON objectである制約に加え、`pg_column_size(board_data) <= 500000`（約500KB）のCHECK制約が存在していた。
- GitHub上のv1.12.8 migrationではRPCの入力検証とマージトリガーが2MiB（2,097,152 bytes）を許容しており、実DBの500KB制約と不一致であったことを特定。
- `supabase/v1_12_13_migration.sql`を追加し、check1を2MiBへ拡張。既存行・端末キャッシュ・ホワイトボード内容はUPDATE/DELETEせず、制約定義のみ変更する。
- アプリのデータ正規化、メモ・描画数上限、1ストロークの点数上限、削除マーカー、リセット時刻、同時編集マージ、ポーリング、Undo/Redo、消しゴム、個人用オフライン保存の処理は変更していない。
- APP_VERSION、version.md、app-status.json、Service Workerキャッシュ名を1.12.13へ統一。インラインスクリプトのCSP SHA-256を再計算。
- 静的確認済み：RPC/トリガーの2MiB上限と新CHECK制約を一致させる構成。未確認：Supabase SQLの実行、実端末での同期成功、2MiB境界、複数端末同時編集の実機試験。SQL適用までは同期エラーが解消したとは扱わない。


## v1.12.14 プッシュ通知表示の改善（2026-12-19）
- Push通知とローカル通知の時刻表記から「発生時刻」を削除し、本文末尾を「（HH:mm）」形式へ統一。時刻の算出方法・日本時間表示・通知イベント条件は変更していない。
- メンションPush通知に、元のグループメッセージ本文を空白整形したうえで最大120文字表示。メンション対象者の検証・ブロック除外・重複送信防止・アプリ内お知らせ本文は維持。
- 「ガイド・報告」のメンション説明も、Push通知にメッセージ本文の一部と時刻が表示される現行仕様へ更新。
- APP_VERSION、CSP SHA-256、app-status.json、Service Workerキャッシュ名、version.mdを1.12.14へ統一。
- 静的確認：時刻表記の置換対象、元メッセージ本文の取得元、表示文字数上限、Push tag・配送重複防止処理の維持を確認。実端末でのPush表示・Edge Function実行は未確認。
- push-notifications Edge Functionを変更したため、Supabase Dashboardから再Deployが必要。SQL変更はないためSQL Editorでの実行は不要。
- 学習分析のゼロ表示は今回の通知変更とは別件として未解決。通常画面が正常である点を踏まえ、分析画面の集計元・描画処理を引き続き調査する。


## v1.12.15 学習量ヒートマップの初期表示変更（2026-12-19）
- 学習分析の学習量ヒートマップを、初期状態で日本時間の当月を表示する「月別」に変更。初期選択チップも月別へ同期。
- 年別・日別表示、月移動、年移動、日付クリック詳細の既存処理は維持。
- 学習分析の数値集計（今月・今年・平均・最長連続記録・教科別・教材別）は、ヒートマップと学習履歴検索が正常であるという追加情報を踏まえて引き続き原因調査中。今回の変更で数値集計の修正を完了したとは扱わない。


## 2026-12-21 — v1.12.38 学習予定・プロフィール項目・描画負荷の改善
- Dashboardの学習カレンダーに月別集計ビューを追加。週別・日別描画関数を維持し、月別は日本時間の日付キーと既存の日別学習時間集計を利用。
- テスト・タスク管理に月間予定カレンダーを追加。tests.date、tasks.planDate、tasks.dateを読み取り専用で描画し、完了状態・編集・削除・リマインダー処理には介入しない。
- profilesに目標・コメント列を追加し、本人の既存プロフィールPATCH経路を利用。公開プロフィールRPCと管理者プロフィールRPCに同項目を追加。既存のフレンド・グループ・ブロック・管理者Step-up判定は維持。
- 時計の60目盛りをSVG pathへ集約。60個のDOM要素を4個のpathへ置き換え、座標・太さ・間隔を維持。
- Dashboard下部カードに最小高さを確保し、非同期データ反映時のCLSを抑制するCSSを追加。
- CSPハッシュは変更後の2本のインラインスクリプトから再計算。バージョン情報は1.12.38へ統一。公開告知・Push告知は無効。
- 静的検査：JavaScript構文・CSPハッシュ・バージョン整合・SQL列とRPC返却キー・カレンダーDOM参照・既存イベントハンドラの保持を確認。実ブラウザ・Supabase稼働DB・PageSpeed実測は未実施。


## 2026-12-21 — v1.12.39 初期化待機時間とプライバシー説明
- 初期オンライン化処理のidle callback timeoutを1200msから500msへ短縮。非対応ブラウザのsetTimeout fallbackも350msから200msへ短縮。初回描画後に開始する構造と既存の認証・通信・更新保護を維持。
- プロフィール目標・コメントの表示対象と、学習時間共有設定から独立して表示される点をプライバシーポリシーに明記。古い「ヒント・報告」表記を「ガイド・報告」へ更新。
- CSP hash、APP_VERSION、Service Worker cache、app-status.jsonを1.12.39に統一。自動告知・Push告知は無効。
- 静的確認：インラインJavaScript構文、CSP hash、バージョン整合、変更箇所の参照を確認。実ブラウザでの初期化時間とPageSpeed実測は未実施。


## 2026-12-21 — v1.12.40 プロフィール入力の未保存保護
- profileGoal/profileCommentのinputイベントをprofileSettingsDirtyへ接続し、既存のアップデート安全確認・アカウント切替保護に含めた。
- profile追加カラム未適用による保存失敗は、必要なmigrationファイル名を表示する。プロフィール読込は新旧カラム両対応のfallbackを維持。
- CSPハッシュ・APP_VERSION・SW cache・app-status.jsonを1.12.40に同期。自動告知なし。
- 静的検査：JavaScript構文、CSP hash、dirty flagの参照を確認。実ブラウザ操作は未確認。


## 2026-12-21 — v1.12.41 未使用処理・不要通信の削減
- 参照箇所が定義以外に存在しないweekRecords()/weekSeconds()を削除。
- loadSocial()内で結果を一切利用していなかった自分自身のstudy_daily_stats SELECTとmeTotal集計を削除。フレンド統計のSELECT、ランキングRPC、オンライン状態取得、リアクション等は変更なし。
- 削除前後の参照確認と構文確認を実施。残りの未使用判定対象は初回表示時に未実行な遅延機能が中心であり、依存関係があるため一括削除しない。
- APP_VERSION/CACHE_NAME/app-status.jsonを1.12.41へ同期。リリース通知なし。


## v1.12.42（2026-12-21）
- 管理者報告送信後にpush-notificationsへ報告IDを渡し、Edge Function側で送信者本人の報告であることを確認してから、有効な管理者アカウントの購読端末へ通知する。管理者への通知購読がない場合も報告レコードは保存される。
- 管理者報告一覧APIで未対応件数を別途exact count取得。別途、管理者セッションのみで件数を返すadmin_report_countを設け、再認証前でも管理者機能ナビゲーションに表示。報告一覧の表示上限100件とは独立した件数。
- 塾の個別日付設定に編集・削除・一括リセットを追加。一括リセットはexceptionsのみを対象とし、曜日別設定・enabled/includeInStudyTimeを維持。
- 管理者Step-up JWTの期限を300秒から1800秒へ変更。サーバーのJWT検証を有効期限の唯一の権威として維持し、フロントエンド期限判定も1800秒へ同期。
- SQL変更なし。push-notificationsのみSupabase Dashboardから再Deployが必要。実Push・実DB・実ブラウザの動作確認は未実施。
