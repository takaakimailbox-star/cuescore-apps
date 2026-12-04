import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import test from "node:test";

/* NP2: the 3 Cushion score / turn / Undo fixture recorded from the shipped Build 99 engine (isolated headless shell,
 * scripts/generate-polyscias-three-cushion-parity.mjs) and replayed by the Swift port (PolysciasThreeCushionParityTests).
 * This test needs no browser: it pins the fixture to the current index.html functions and checks the oracle's own claims. */
/* Placed in tests/native-parity/ (outside the tests/*.test.mjs set pinned by tests/p2-0-l0-static.test.mjs, whose baseline
 * a later gate must update): run explicitly with `node --test tests/native-parity/`. */
const root = new URL("../../", import.meta.url);
const read = relative => fs.readFileSync(new URL(relative, root), "utf8");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const fixture = JSON.parse(read("tests/fixtures/polyscias-swiftui/three-cushion-score-undo-parity.json"));
const html = read("index.html");
const fnText = name => { const start = html.indexOf(`  function ${name}(`); assert.ok(start >= 0, name); return html.slice(start, html.indexOf("\n  }\n", start) + 4); };
const WEB_OWNED = ["currentGameRecordSaved", "currentGameRecordIdV100"];

test("fixture is pinned to the current shipped index.html and to every function it exercises", () => {
  assert.equal(fixture.oracle.indexSha256, sha(html));
  assert.equal(fixture.oracle.indexSha256, "d220d1cbcabe9a0c760d730aee144f116390a599114dae6b55061ddbd42b87d1");
  assert.equal(Object.keys(fixture.oracle.functions).length, 18);
  for (const [name, digest] of Object.entries(fixture.oracle.functions)) assert.equal(sha(fnText(name)), digest, name);
  assert.equal(fixture.oracle.maxUndoDepth, 300);
  assert.match(html, /const MAX_UNDO_DEPTH_V111 = 300;/);
});

test("every captured state is the complete 73-field snapshot and the oracle wrote no in-progress save", () => {
  const keys = Object.keys(fixture.scenarios[0].restored).sort();
  assert.equal(keys.length, 73);
  for (const scenario of fixture.scenarios) {
    assert.deepEqual(Object.keys(scenario.restored).sort(), keys, scenario.id);
    for (const point of scenario.trace) {
      assert.deepEqual(Object.keys(point.state).sort(), keys, `${scenario.id} ${point.step}`);
      assert.equal(point.web.proGameMode, false, `${scenario.id} ${point.step}`);
      assert.equal(point.web.inProgressKeyPresent, false, `${scenario.id} ${point.step}`);
    }
  }
});

test("scenario coverage: normal, Undo 0/1/many, initial, end (win/draw), boundary, type edges, long match, web-only", () => {
  const by = Object.fromEntries(fixture.scenarios.map(s => [s.id, s]));
  assert.deepEqual([...new Set(fixture.scenarios.map(s => s.category))].sort(), ["boundary", "end", "golden-crosscheck", "initial", "long", "normal", "type-edge", "undo", "web-only"]);
  const undo0 = by["undo-zero-one-multiple"].trace;
  assert.equal(undo0[0].undoDepth, 0);
  assert.deepEqual(undo0[1].state, undo0[0].state, "Undo with an empty history changes nothing");
  const long = by["long-match-undo-cap"].trace, at = i => long.find(p => p.index === i);
  assert.equal(at(330).undoDepth, 300);
  assert.equal(at(630).undoDepth, 0);
  assert.deepEqual(at(635).state, at(630).state, "Undo past the 300-entry limit changes nothing");
  assert.equal(at(630).state.scores[1], 30);
  const draw = by["draw-at-25-innings"].trace.find(p => p.state.gameEnded === true);
  assert.deepEqual(draw.state.threeCushionStateV1.completedTurns, { 1: 25, 2: 25 });
  assert.equal(draw.state.commonEventsV7.at(-1).data.reason, "inning_limit_draw");
  assert.equal(draw.state.analysisEventsV60.at(-1).player, 0);
  const big = by["large-numbers-double-semantics"].trace;
  assert.equal(big[1].state.scores[1], 9007199254740992, "2^53 + 1 stays 2^53 (JS double)");
  assert.equal(big[1].state.commonEventsV7[0].id, "v7e1e+21_u1e+21");
  assert.equal(big[1].state.analysisEventsV60[0].id, "e9007199254740992");
  /* Codex NP2 review: restore() replaces a restored sequence 0 by the event counts on Undo (negative values are kept). */
  const neg = by["negative-sequences-undo-restore"].trace.find(p => p.step === "3:undo").state;
  assert.deepEqual([neg.analysisEventSequenceV60, neg.commonEventSequenceV7, neg.commonEventIdentitySequenceV72, neg.commonEventJournalSequenceV72], [1, 1, 1, 2]);
  const mixed = by["mixed-sequences-identity-fallback"].trace.find(p => p.step === "3:undo").state;
  assert.equal(mixed.commonEventIdentitySequenceV72, 4, "identity 0 falls back to the restored common sequence");
  const zero = by["zero-sequences-with-prior-events"];
  assert.equal(zero.input.commonEventSequenceV7, 0);
  assert.equal(zero.restored.commonEventSequenceV7, 2, "restore() on entry");
  const nullSession = by["web-only-null-session"].trace;
  assert.equal(nullSession[0].state.currentGameSessionIdV104, null);
  assert.equal(nullSession[1].state.currentGameSessionIdV104, "<uuid>", "the Web record save assigns a session at the end");
});

test("record-save fields change only through the Web completed-record save (observed, not ported)", () => {
  for (const scenario of fixture.scenarios.filter(s => !s.webOnly)) {
    for (const point of scenario.trace) {
      const changed = WEB_OWNED.some(key => JSON.stringify(point.state[key]) !== JSON.stringify(scenario.restored[key]));
      if (changed) assert.equal(point.state.gameEnded, true, `${scenario.id} ${point.step}`);
    }
  }
  const win = fixture.scenarios.find(s => s.id === "win-p1-then-post-end").trace;
  const count = step => win.find(p => p.step === step).web.historyRecordCount;
  assert.equal(count("3:carom") - count("2:carom"), 1, "game end: the Web engine saved a completed record");
  assert.equal(count("6:undo") - count("5:switch"), -1, "Undo across the end: the Web engine removed that record");
});

test("D3 golden cross-check: the NP2 oracle reproduces the D3 web-oracle 3 Cushion trace (persistRestore excluded)", () => {
  const d3 = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
  assert.equal(d3.oracle.sha256, fixture.oracle.indexSha256);
  const golden = d3.gameplay.find(s => s.discipline === "threeCushion");
  const replica = fixture.scenarios.find(s => s.id === "d3-golden-replica");
  assert.deepEqual(golden.operations.slice(0, 5).map(o => ({ carom: "carom", caromSwitch: "switch", undo: "undo" })[o.kind]), replica.ops);
  const pair = v => [Number(v?.[1] || 0), Number(v?.[2] || 0)];
  const norm = (s, undoDepth) => ({
    discipline: s.activeGameTypeV1, current: Number(s.current), startingPlayer: Number(s.startingPlayer), goals: pair(s.goals), rack: Number(s.rack),
    inning: Number(s.inning), scores: pair(s.scores), rackScores: pair(s.rackScores), currentRun: pair(s.currentRun), maxRun: pair(s.maxRun),
    safety: pair(s.safety), fouls: pair(s.fouls), misses: pair(s.misses), usedBalls: [...s.usedBalls].map(Number).sort((a, b) => a - b),
    rackEnded: Boolean(s.rackEnded), foulLocked: Boolean(s.foulLocked), nextBreakPlayer: Number(s.nextBreakPlayer), consecutiveFouls: [0, 0],
    ballInHandFor: null, rackResultCount: 0, spotEventCount: Number((s.tenBallStateV1?.spotEvents || []).length),
    rackCycle: Number(s.straightPoolStateV1?.rackCycle || 1), rerackEventCount: Number((s.straightPoolStateV1?.rerackEvents || []).length),
    deadBalls: [...s.deadBallsV1].map(Number).sort((a, b) => a - b), deadEventCount: Number(s.jpaDeadEventsV1.length),
    threeCurrentRun: Number(s.threeCushionStateV1.currentRun || 0), threeCurrentInning: Number(s.threeCushionStateV1.currentInning || 1),
    threeCompletedTurns: pair(s.threeCushionStateV1.completedTurns), threeHighRun: pair(s.threeCushionStateV1.highRun),
    threeInningRowCount: Number(s.threeCushionStateV1.innings.length), eventTypes: s.commonEventsV7.map(e => String(e.type || "")),
    journal: s.commonEventJournalV72.map(e => ({ status: String(e.status || ""), type: String(e.event?.type || "") })), undoDepth
  });
  for (let i = 0; i <= 5; i++) assert.deepEqual(norm(replica.trace[i].state, replica.trace[i].undoDepth), golden.trace[i].state, golden.trace[i].step);
});

test("the oracle generator uses only an isolated headless shell and never enables the in-progress save", () => {
  const generator = read("scripts/generate-polyscias-three-cushion-parity.mjs");
  assert.match(generator, /Google Chrome\\\.app/);
  assert.match(generator, /path\.basename\(chrome\) !== "chrome-headless-shell"/);
  assert.match(generator, /app\.classList\.remove\("pro-game-mode"\)/);
  assert.doesNotMatch(generator, /classList\.add\("pro-game-mode"\)/);
});

test("the Swift port is isolated from the iOS App target, the bridge and storage", () => {
  const project = read("ios/App/App.xcodeproj/project.pbxproj");
  assert.doesNotMatch(project, /PolysciasThreeCushionEngine|FileSystemSynchronized/);
  const swift = read("ios/PolysciasCore/Sources/PolysciasCore/PolysciasThreeCushionEngine.swift");
  assert.doesNotMatch(swift, /UserDefaults|localStorage|FileManager|WKWebView|StoreKit|cueScore\.inProgressMatch\.v1|evaluateJavaScript/);
});
