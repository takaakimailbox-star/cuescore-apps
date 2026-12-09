# CueScore Current Decision

## 2026年12月9日　8ボールをiOS正式版の次回更新用ソースに採用

SCORE-8BALL-INTEGRATION-20261209-01。iPhone 16eの確認版で受入したWPA方式の8ボールを、既存6種目と共通のレイアウトで製品ターゲットに取り込む。ブレイクではグループ未決定、通常の指定入球でロー・ハイを割り当て、⑧の結果は獲得者を表示してから確定する。今回の承認はローカル統合・ビルド・検証まで。配布番号の決定と外部への反映は別工程。

> **Current-state sync note (Docs-only Gate 001, 2026-10-22; this is NOT a new Decision).** The Decision recorded below is the Decision 043 snapshot and is kept unchanged as history. Later formal state of record (see `docs/CURRENT_STATUS.md`, `docs/CURRENT_STATE.md`):
> - Latest formal Decision: Decision 044 / Official 131 / Official Design Decision Log v2.20 (iOS first-entry `navigator.languages` note; documentation only).
> - Localization P6: formally accepted, PASS 31/31 (commander judgement, 2026-10-21; recorded in main `bfdd4e1`). The sentence below that says P6 as a whole is not PASS is **superseded** by this record.
> - P7: NOT started. Build 83 Match Sharing root-cause: STOP. Build 84 shipped-binary identity: NOT VERIFIED. Public-release update safety / overwrite update / TestFlight / ASC / Release: separate, not approved.
> - S-B: `flag=false`. Dynamic Type automatic linking: Deferred (Later).
> - In the Decision 043 snapshot below, the BLOCKED/NOT VERIFIED counts (PASS 28 / BLOCKED 1 / NOT VERIFIED 2) are the point-in-time ledger of 2026-10-21 and are not the current P6 result.
> - Gate 007 (2026-10-23, main `d0f2628`; not a Decision): the Gate 001 sync above is reflected as commit `7bab1ae`; the Player Hub tab hit-area fix (DS-REQ-018, CSS-only `::before{inset:-1px 0}`) is reflected as `d0f2628`. Web/PWA cache bump is a separate gate. All boundaries above are unchanged.

- Decision ID: `CUESCORE-I18N-AC13-VOICEOVER-RELEASE-REQUIREMENT-DECISION-043-20261021`
- Date: 2026-10-21
- Previous Decision（継続・AC-13の実音声境界だけ後続更新）: `CUESCORE-I18N-GLOSSARY-FINALIZATION-DECISION-042-20261018`（Decision 042／Official 109・129）。
- Preserved decision lineage: `CUESCORE-I18N-NATIVE-CAMERA-DECISION-040-20261018`、`CUESCORE-I18N-U11-CORRECTION-DECISION-039-20261017`、`CUESCORE-I18N-P1-FORMALIZATION-DECISION-034-20261013`、`CUESCORE-DYNAMIC-TYPE-DEFERRED-DECISION-20261012`、`CUESCORE-SETTINGS-UNIFIED-DESIGN-OFFICIAL-DECISION-20261012`、`CUESCORE-I18N-PHASE0-OFFICIAL-RELEASE-20261009`。
- Gate: `CUESCORE I18N — AC-13 VOICEOVER RELEASE REQUIREMENT REVISED / DOCUMENTATION ONLY`

## Product Owner Decision

- Official 108 AC-13のVoiceOver実音声聴取をP5／P6／リリース必須条件から外す。実音声は推奨の非ブロッキング確認とする。
- AC-13番号と受入31項目、静的／DOM・翻訳・`lang`・動的文言・フォーカス要件を維持する。既存VoiceOver対応・アクセシビリティ実装を削除・変更しない。

## Result

- Decision 043／Official 108 v1.1・130／Decision Log v2.19で限定改訂を正式記録する。
- 直前のP6台帳へ本Decisionだけを適用した集計はPASS 28／BLOCKED 1／NOT VERIFIED 2。P6全体をPASSにせず、P7を開始しない。

## Boundary / STOP

- VoiceOver実音声以外のNOT VERIFIED／BLOCKED項目は変更しない。実音声未確認は今後のP6 blockerとして扱わない。
- BLOCKED: Pro限定Backup Share Sheet実機到達、Build 84実機上書き更新。
- production source／Native／StoreKit／実機アプリ／Device／Apple操作、P6最終PASS、P7は実施しない。
- 2026-10-23 Gate 012・013（documentation only）: 隔離Simulator更新リハーサルの事実を`docs/CURRENT_STATE.md`へ記録。新Decisionなし。Local StoreKit検証・Native Backup Share SheetはBLOCKED、公開版実機更新はNOT VERIFIED。
- 2026-10-24 Gate 018〜021（documentation only）: Version 1.3／Build 85 を TestFlight 内部配布まで進めた事実を `docs/CURRENT_STATE.md` へ記録。新Decisionなし。PO実機確認前に App Store 提出・Release は開始しない。
- 2026-10-24 Decision 045／Official 132・133／Decision Log v2.21: Product Ownerが新Home（6種目タイル2列×3段、試合設定画面の上部6種目メニュー削除）を正式採用。Documentation-only、実装は別commit。Decision 001〜044は不変。
- 2026-10-24 新Home実装（Decision 045）: main `8130b8b`（実装）・`8ea5b72`（Build 87）。Documentation追記のみ（本行）。Upload・配布・提出は未承認。
- 2026-10-24 Gate 024（documentation only）: Version 1.3／Build 87（新Home）をASC `VALID`・TestFlight内部配布まで記録。新Decisionなし。PO実機確認前にApp Store提出・Releaseは開始しない。
- 2026-10-24 Gate 025: 新Home種目名の表示不具合に対する修正をBuild 88として準備（Official 132／133の範囲内、新Decisionなし）。Upload・配布・審査提出は未承認。
- 2026-10-24 Gate 026（documentation only）: Version 1.3／Build 88をASC `VALID`・TestFlight内部配布まで記録。新Decisionなし。PO実機確認前にApp Store提出・Releaseは開始しない。
- 2026-10-24 Gate 027（documentation only）: Build 88のPO実機受入6/6 PASSを記録し、Version 1.3／Build 88をApp Store提出候補として固定。新Decisionなし。審査提出・一般公開は未承認。
- 2026-10-24 Gate 028（documentation only）: Version 1.3ドラフト（Build 88）をASCに作成、What's New・新Homeスクリーンショットを反映。新Decisionなし。審査提出・公開は未承認。
- 2026-10-25 Gate 029（documentation only）: 司令塔の委任（提出・条件付き公開）に基づき Version 1.3／Build 88 を App Review へ提出。新Decisionなし。一般公開は審査承認後、Phase G条件を満たす場合のみ。
- 2026-10-26 Gate 030（documentation only）: 司令塔の委任に基づき Version 1.3／Build 88 をManual Releaseし、公開ストア反映を確認。新Decisionなし。
- 2026-10-27 Decision 046／Official 134・135／Decision Log v2.22／Design System v2.2／UI Components v1.2: Product Ownerがショットクロック B4（手動3ボタン・ログ枠ドック）を正式承認。Decision 001〜045は不変。セット方式は保留。
