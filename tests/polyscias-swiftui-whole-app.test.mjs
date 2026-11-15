import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";

/* Polyscias SwiftUI whole-app contract (2026-11-14, replaces the 2026-11-13 auto-conversion candidate contract; old->new map:
 * tests/fixtures/p2/polyscias-swiftui-test-change-map.json). Dedicated SwiftUI screens render typed engine state; every
 * other screen is the unchanged legacy WebView; the DOM-geometry mirror is no longer product UI. */
const root = new URL("../", import.meta.url);
const read = path => fs.readFileSync(new URL(path, root), "utf8");
const exists = path => fs.existsSync(new URL(path, root));
const app = "ios/App/App/";
const bridge = read(app + "CueScoreBridgeViewController.swift");
const project = read("ios/App/App.xcodeproj/project.pbxproj");
const rootView = read(app + "PolysciasAppRootView.swift");
const state = read(app + "PolysciasAppState.swift");
const players = read(app + "PolysciasPlayersView.swift");
const history = read(app + "PolysciasHistoryView.swift");
const settings = read(app + "PolysciasSettingsView.swift");
const setup = read(app + "PolysciasMatchSetupView.swift");
const score = read(app + "PolysciasScoreView.swift");
const design = read(app + "PolysciasDesign.swift");
const core = read("ios/PolysciasCore/Sources/PolysciasCore/PolysciasCoreDomain.swift");
const screens = { players, history, settings, setup, score };

test("dedicated SwiftUI screens and the shared Swift core are compiled into the app target", () => {
  for (const file of ["PolysciasAppState.swift", "PolysciasDesign.swift", "PolysciasAppRootView.swift", "PolysciasPlayersView.swift",
    "PolysciasHistoryView.swift", "PolysciasSettingsView.swift", "PolysciasMatchSetupView.swift", "PolysciasScoreView.swift",
    "PolysciasCoreDomain.swift", "PolysciasHomeView.swift"]) {
    assert.match(project, new RegExp(file.replace(".", "\\.") + " in Sources"), file);
  }
  assert.match(project, /path = \.\.\/\.\.\/PolysciasCore\/Sources\/PolysciasCore\/PolysciasCoreDomain\.swift/);
  assert.match(bridge, /UIHostingController<PolysciasNativeRootView>/);
});

test("the auto-conversion (DOM geometry mirror) renderer is not product UI and its candidate source is preserved", () => {
  assert.doesNotMatch(project, /PolysciasNativeScreenView\.swift in Sources/);
  assert.equal(exists(app + "PolysciasNativeScreenView.swift"), true, "candidate source kept on disk");
  assert.doesNotMatch(bridge, /__polysciasNativePerform|__polysciasNativeScroll|getBoundingClientRect\(\);\s*return \{\s*x:/);
  assert.doesNotMatch(bridge + rootView, /PolysciasMirror|PolysciasNativeScreenView\(/);
});

test("each dedicated route has a SwiftUI screen; every other route is the unchanged legacy WebView", () => {
  for (const route of ["players", "history", "settings", "setup", "score", "home"]) assert.match(rootView, new RegExp(`case "${route}":`), route);
  assert.match(rootView, /default:\s*\n\s*Color\.clear/);
  assert.match(state, /var hasDedicatedScreen: Bool/);
  assert.match(bridge, /hostView\.isHidden = showLegacy/);
  /* CAPBridgeViewController's root view is the WKWebView: toggling the WebView itself would also block touches and VoiceOver for SwiftUI. */
  assert.match(bridge, /webView\.scrollView\.isUserInteractionEnabled = showLegacy/);
  assert.match(bridge, /webView\.scrollView\.accessibilityElementsHidden = !showLegacy/);
  assert.doesNotMatch(bridge, /webView\.isUserInteractionEnabled\s*=|webView\.accessibilityElementsHidden\s*=/);
  assert.match(bridge, /legacyFallbackTimer/);
});

test("routes are decided from engine state, open dialogs and a hit test, so unknown overlays always fall back to the legacy screen", () => {
  for (const token of ["openModals(", "hitInside(", "scoreControlsKnown", "'score-three-cushion'", "'setup-player-picker'", "'player-subscreen'",
    "'history-subscreen'", "'settings-subscreen'", "payload-error:"]) assert.ok(bridge.includes(token), token);
});

test("commands are allow-listed and reuse the existing Web controls / functions (no storage writes from Swift)", () => {
  assert.match(bridge, /guard Self\.allowedCommands\.contains\(name\) else \{ return \}/);
  assert.match(bridge, /guard Self\.allowedTabs\.contains\(tab\) else \{ return \}/);
  assert.match(bridge, /guard Self\.allowedDisciplines\.contains\(discipline\) else \{ return \}/);
  assert.match(bridge, /default: return false;/);
  for (const reuse of ["openHistoricalRecord", "openRacePickerV1(input)", "applyRaceValueV1(raw)", "validateNewMatchGoalV1(discipline, raw)",
    "#startGameBtn", "#starterSwapBtnV1", "breakResultSaveV695", "window.CueScoreNavigationPhase1?.go("]) assert.ok(bridge.includes(reuse), reuse);
  assert.doesNotMatch(bridge, /localStorage\.(setItem|removeItem|clear)/);
  assert.match(bridge, /activeCueScoreDataKeyV1\(PLAYER_LIBRARY_KEY\)/);
  assert.match(bridge, /activeCueScoreDataKeyV1\(MATCH_RECORDS_KEY\)/);
  assert.match(bridge, /JSONSerialization\.data/);
});

test("list rules run in Swift (parity-tested core), not in the screen layer", () => {
  assert.match(players, /PolysciasPlayerLibraryOrder\.managementOrder/);
  assert.match(players, /PolysciasPlayerLibraryOrder\.matchesSearch/);
  assert.match(history, /PolysciasRecordPolicy\.eligibleRecords/);
  assert.match(history, /PolysciasHistoryList\.filtered/);
  assert.match(history, /PolysciasPlayerIdentity\.registeredProfile/);
  assert.match(setup, /PolysciasRaceOptions\.options/);
  assert.match(core, /enum PolysciasRecordPolicy/);
  assert.equal(exists("ios/PolysciasCore/Tests/PolysciasCoreTests/PolysciasCoreParityTests.swift"), true);
  assert.equal(exists("tests/fixtures/polyscias-swiftui/core-parity.json"), true);
});

test("visual defects of the previous candidate are addressed in the dedicated screens", () => {
  assert.match(design, /struct PolysciasTabBar/);
  for (const asset of ["PolysciasNavHome", "PolysciasNavPlayer", "PolysciasNavHistory", "PolysciasNavSettings"]) assert.ok(design.includes(asset), asset);
  for (const [name, view] of Object.entries({ players, history, settings, setup })) assert.match(view, /PolysciasTabBar\(/, name);
  assert.match(design, /struct PolysciasDisciplineIcon/);
  assert.match(history, /PolysciasDisciplineIcon\(discipline: chip\.id/);
  assert.match(settings, /"doc\.text"|"clock\.arrow\.circlepath"|"trash"/);
  assert.doesNotMatch(settings, /Color\.yellow|\.yellow\b/);
  assert.match(setup, /struct PolysciasSwitch/);
  assert.doesNotMatch(setup, /入れ替え|\.rotationEffect\(\.degrees\(90\)\)/);
  assert.match(score, /\.blur\(radius: payload\.breakPrompt == nil \? 0 : 7\)/);
  assert.match(bridge, /\$\$\('\.toast\.show'\)/);
});

test("accessibility: labels, identifiers, selected traits and Reduce Motion on every dedicated screen", () => {
  for (const [name, view] of Object.entries(screens)) {
    assert.match(view, /accessibilityLabel/, name);
    assert.match(view, /accessibilityIdentifier\("polyscias\./, name);
  }
  for (const view of [history, score]) assert.match(view, /\.isSelected/);
  assert.match(design, /accessibilityReduceMotion/);
  assert.match(setup, /accessibilityReduceMotion/);
  assert.match(score, /\.isModal/);
});

test("debug-only audit routes, legacy-only comparison mode and the runtime oracle never ship in Release", () => {
  assert.match(bridge, /#if DEBUG[\s\S]*-PolysciasLegacyOnly[\s\S]*#endif/);
  assert.match(bridge, /#if DEBUG[\s\S]*func verifyOracle[\s\S]*#endif/);
  assert.match(bridge, /#if DEBUG[\s\S]*applyDebugAuditRoute[\s\S]*#endif/);
  assert.match(bridge, /-PolysciasAuditRoute/);
});

test("StoreKit product and bundle settings are not changed by SwiftUI migration", () => {
  const all = bridge + rootView + state + design + Object.values(screens).join("\n") + core;
  assert.doesNotMatch(all, /com\.takaakimailboxstar\.cuescoreapps\.pro/);
  assert.doesNotMatch(all, /PRODUCT_BUNDLE_IDENTIFIER|CURRENT_PROJECT_VERSION|MARKETING_VERSION/);
});
