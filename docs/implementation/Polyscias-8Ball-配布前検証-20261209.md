# Polyscias 8ボール正式版の配布前検証

2026年12月9日（日本時間）　司令塔4　記録 SCORE-8BALL-RELEASE-CHECK-20261209-01

8ボール統合前から残っていた34件を個別に照合。製品名・画像、版番号、翻訳や過去ファイルの比較基準を採用済みの仕様と実測に合わせた。Web・連携テストは1,292件すべて成功。Swiftの重点10件を再実行し、バックアップ172項目と試合共有532項目の差異は0件。 今回の34件からアプリ本体の修正が必要な不具合は見つからなかった。

## 確認結果

| 対象 | 確認方法と結果 |
| --- | --- |
| 購入・復元 | 現行WebのPro画面にテスト用の購入応答を接続して6項目を確認。Freeでは購入と復元を表示し、復元ボタン連打で要求は1回。未確認の復元結果でProに昇格せず、購入済みの確認後はProに切り替わり、購入ボタンが消える。復元中の購入呼出し0回。iOSのStoreKitコードでは同一商品ID、署名確認、失効確認、復元呼出しを読取確認。実アカウントの購入・復元取引は今回未実施。 |
| 試合共有 | Swiftの共有処理532項目が従来の基準と一致。対象競技の書き出し・読取・データ処理を検査。8ボールは現行QR v1に種目番号がなく、完了した8ボールの共有ボタンを出さない既存仕様をテスト。iPhone同士の実カメラ読み取りは今回未実施。 |
| バックアップ | Swiftの照合172項目が一致。旧形式の読み込み、復元の途中失敗時に元に戻す動作、容量不足時の一貫性を検査。 |
| 既存6競技 | 現行WebアプリをMac内の専用ブラウザタブで起動。保存済みの期待結果と、6競技・計59時点の試合状態、保存・再開、壊れたデータへの応答、Free/Proの機能差が一致。比較用データは再実測日と参照元ハッシュのみ変更。 |
| iOS 8ボール | 8ボール、共有、バックアップのRelease重点テスト10件が成功。統合時の25ファイルのハッシュを照合し全件一致。前工程の全Swift 167件成功および署名済み1.5（101）アーカイブの結果を継承。 |
| Web・連携テスト | 統合時は1,258成功・34失敗。今回の最終実行は1,292成功・失敗0・スキップ0。 |

## 34件で変更した検査基準

ブランド変更については、旧承認済みの3言語をキー単位で照合し、12キーの変更が製品名置換と一致することを確認した。旧承認の記録と製品ID、旧バックアップ形式の識別名は保持した。正式版とRCは別のアプリID・表示名・アイコンセットを持ち、採用した画像は共通。版番号検査は今回照合したアーカイブ1.5（101）を基準にした。Webの旧6競技の期待結果は実行して比較した。

| 当初の検査ファイル | 失敗数 | 検証した差分 |
| --- | ---: | --- |
| `build31-final-review-batch.test.mjs` | 1 | 設定画面のAbout名を変更。バックアップ・復元・規約への行と戻る操作の検査を維持。 |
| `build70-pro-ux-startup-safety.test.mjs` | 2 | 購入成功・購入済み表示をPolyscias Proに変更。連打、処理中、買い直し抑止、保留・取消の検査を維持。 |
| `build72-current-plan-settings.test.mjs` | 2 | Freeと購入済みProのブランド名を変更。復元入口・再読み込み中のステータスを検査。 |
| `build75-settings-spacing-polish.test.mjs` | 1 | 著作権の表示名を更新。操作領域とリンク検査を維持。 |
| `free-pro-record-policy.test.mjs` | 1 | Pro画面で採用したPNG画像を指定。旧白色ロゴと代替C文字の禁止を維持。 |
| `global-back-app-icon-audit.test.mjs` | 1 | 採用画像A-6と製品アイコンを照合。PWAの3サイズの参照を維持。 |
| `ios-native-camera-localization.test.mjs` | 2 | 署名チームとID、言語・カメラ用途を維持し、版番号・購入画面のブランド変更を反映。 |
| `ios27-scene-lifecycle.test.mjs` | 1 | 正式アーカイブ1.5（101）を基準にした。iPhone用・SceneDelegate・最低OSを維持。 |
| `localization-ac13-voiceover-release-requirement-decision.test.mjs` | 1 | 確認済みブランド・版番号差分だけのファイルを再固定。VoiceOverの過去の承認記録を維持。 |
| `localization-glossary-25-approval-decision.test.mjs` | 1 | 名称変更後の3言語と画面を固定。QR処理と従来の翻訳承認記録を維持。 |
| `localization-glossary-finalization-decision.test.mjs` | 1 | 名称変更後の3言語と画面を固定。用語と承認記録、QRのデータ処理を維持。 |
| `localization-ios-first-entry-language-decision.test.mjs` | 1 | 名称変更と1.5（101）の記録を反映。言語切替と規約文書・ネイティブ設定の検査を維持。 |
| `match-sharing-stage4.test.mjs` | 1 | 相手へのQR読取案内のみ製品名を変更。戻る・読み上げ・QR寸法を維持。 |
| `match-sharing-stage5a.test.mjs` | 1 | 版番号を正式アーカイブに合わせた。両方のカメラ用途を検査。 |
| `native-ios-foundation.test.mjs` | 2 | 1.5（101）とPolysciasの名称に更新。縦画面・端末・同梱資産・オフライン版番号の検査を維持。 |
| `official-website-v1.test.mjs` | 1 | アプリのタイトルとビルド番号を更新。配布サイトとの区別を検査。 |
| `p2-7-data-parity-static.test.mjs` | 2 | QR受信エラー文2か所とバックアップ共有名2か所のみの差分を確認して再固定。ファイル形式と16件の基準データを維持。 |
| `p3-ac-s1-literals.test.mjs` | 1 | ページ説明文1項目の名前のみ更新。理由・件数・余剰の検出を維持。 |
| `p4-po-approval.test.mjs` | 1 | 12キーの3言語を旧承認と比較。全差分が製品名の置換と一致。旧承認を残し新旧の対を追加。 |
| `p4-u4-paywall.test.mjs` | 2 | 日本語・英語・簡体字のFreeとPro表示を更新。通貨・価格・復元・ロード時の検査を維持。 |
| `p4-u8-share-sheet.test.mjs` | 1 | 3言語の共有名を変更。ファイル名・バックアップ内容と共有引数は従来の契約を検査。 |
| `physical-rc-identity.test.mjs` | 2 | 正式版とRCは同じ採用画像。識別子、設定、表示名とアイコンセットの分離を検査。 |
| `polyscias-home-brand-gate1.test.mjs` | 1 | 起動画面と共通ロゴ4種類の参照を採用画像に更新。ホームの表示サイズは維持。 |
| `polyscias-shadow-harness.test.mjs` | 1 | 現行Webを別タブで実行。6競技59時点の状態、保存・復元、Free/Proを以前の結果と照合し、参照元ハッシュと日付だけを更新。 |
| `restore-quota-safety.test.mjs` | 1 | 対応外ファイルのエラーメッセージ内の名称を変更。破損、容量不足、巻き戻し失敗との区別を維持。 |
| `settings-legal-links.test.mjs` | 1 | 法務3ページの読み上げ用の戻り先を更新。操作領域・実際の戻り導線・3ページを検査。 |
| `settings-unified-design-implementation.test.mjs` | 1 | Pro表示名を変更。設定の各操作・未確認時の表示・履歴関連の検査を維持。 |

## 作業記録と次工程

- 作業ブランチは `integration/polyscias-ios-eightball`。34件の旧テスト名・位置、旧新ハッシュ、変更理由は `tests/fixtures/p2/polyscias-release-test-change-map.json` に記録した。
- 証拠はMacの `work/eightball-integration-check/` の `node-release-gate.log`、`swift-release-gate.log`、`web-oracle-brand.json`、`pro-browser-result.json`。専用のヘッドレスブラウザは起動できず、アプリ内ブラウザの専用タブで同じ4つの比較シナリオを実行した。初回の計測ではテストスクリプト本文が商品IDの検査対象に混入したため、この結果を除外した。外部スクリプトに分けた再実測で全比較値が一致した。今回開いた検証タブを閉じ、専用のローカルサーバーは終了した。
- 製品ソース・配布番号・iPhoneのインストール状態への変更は今回なし。次は8ボールと検証記録をGitにコミットし、承認範囲に従ってGitHubへ反映する。TestFlight用の新ビルド番号、Appleへの提出・公開は未開始。
