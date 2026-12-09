import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";

const root = new URL("../", import.meta.url);
const read = relative => fs.readFileSync(new URL(relative, root), "utf8");
const exists = relative => fs.existsSync(new URL(relative, root));

const home = read("ios/App/App/PolysciasHomeView.swift");
const bridge = read("ios/App/App/CueScoreBridgeViewController.swift");
const project = read("ios/App/App.xcodeproj/project.pbxproj");

test("SwiftUI Home remains compiled inside the approved whole-app native root", () => {
  assert.match(project, /PolysciasHomeView\.swift in Sources/);
  assert.match(bridge, /UIHostingController<PolysciasNativeRootView>/);
  assert.match(bridge, /PolysciasHomeModel/);
  assert.doesNotMatch(home, /MatchSetupView|MatchScoringView|HistoryView|SettingsView/);
});

test("Home preserves the adopted seven-discipline order and one-screen routes", () => {
  const ids = [...home.matchAll(/Discipline\(id: "([^"]+)"/g)].map(match => match[1]);
  assert.deepEqual(ids, ["9ball", "8ball", "10ball", "jpa9", "rotation", "straightPool", "threeCushion"]);
  assert.match(bridge, /#cueDisciplineSwitcherV1 \[data-discipline=/);
  assert.match(bridge, /window\.CueScoreNavigationPhase1\?\.openRoot/);
});

test("SwiftUI Home reads existing state without migrating or rewriting formal data", () => {
  assert.match(bridge, /cueResumeCardV1/);
  assert.match(bridge, /cueResumePlayer1V1/);
  assert.match(bridge, /cueResumePlayer2V1/);
  assert.doesNotMatch(bridge, /localStorage\.(setItem|removeItem|clear)/);
  assert.doesNotMatch(home + bridge, /rotationScoreboard\.(players|matchRecords|matchCategories|matchSeasons)\.v1/);
});

test("Home keeps accessibility, Dynamic Type-safe layout and Reduced Motion", () => {
  assert.match(home, /minHeight: 72/);
  assert.match(home, /accessibilityLabel/);
  assert.match(home, /accessibilityIdentifier\("polyscias\.home/);
  assert.match(home, /accessibilityReduceMotion/);
  assert.match(home, /LazyVGrid/);
  assert.match(home, /GridItem\(\.flexible\(\), spacing: 10\)/);
});

test("adopted wordmark, discipline icons and navigation assets are present", () => {
  const imageSets = [
    "PolysciasWordmark.imageset",
    "PolysciasGame9Ball.imageset",
    "PolysciasGame10Ball.imageset",
    "PolysciasGameJPA9Ball.imageset",
    "PolysciasGameRotation.imageset",
    "PolysciasGame14_1.imageset",
    "PolysciasGame3Cushion.imageset",
    "PolysciasNavHome.imageset",
    "PolysciasNavPlayer.imageset",
    "PolysciasNavHistory.imageset",
    "PolysciasNavSettings.imageset"
  ];
  for (const set of imageSets) {
    assert.equal(exists(`ios/App/App/Assets.xcassets/${set}/Contents.json`), true, set);
  }
});

test("whole-app bridge returns to the dedicated SwiftUI Home whenever legacy state is Home", () => {
  assert.match(bridge, /normalHome/);
  assert.match(bridge, /const screen=normalHome\?'home'/);
  assert.match(bridge, /MutationObserver/);
  assert.match(bridge, /messageHandlers\?\.polysciasNative/);
});

test("Product ID, Bundle ID and build number are outside the Home implementation", () => {
  assert.doesNotMatch(home + bridge, /com\.takaakimailboxstar\.cuescoreapps\.pro/);
  assert.doesNotMatch(home + bridge, /PRODUCT_BUNDLE_IDENTIFIER|CURRENT_PROJECT_VERSION|MARKETING_VERSION/);
});
