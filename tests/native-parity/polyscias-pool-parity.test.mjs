import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import test from "node:test";

/* NP3-NP6: pocket-ball fixtures recorded from the shipped Build 99 engine (isolated headless shell,
 * scripts/generate-polyscias-pool-parity.mjs) and replayed by the Swift port (PolysciasPoolParityTests).
 * Kept in tests/native-parity/ (outside the tests/*.test.mjs set pinned by tests/p2-0-l0-static.test.mjs) and run
 * explicitly: node --test tests/native-parity/polyscias-pool-parity.test.mjs. No browser is needed here. */
const root = new URL("../../", import.meta.url);
const read = relative => fs.readFileSync(new URL(relative, root), "utf8");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const html = read("index.html");
const fnText = name => {
  const start = html.indexOf(`  function ${name}(`);
  assert.ok(start >= 0, name);
  const firstLine = html.slice(start, html.indexOf("\n", start));
  if ((firstLine.match(/\{/g) || []).length === (firstLine.match(/\}/g) || []).length) return firstLine + "\n";
  return html.slice(start, html.indexOf("\n  }\n", start) + 4);
};
const rulesText = () => { const start = html.indexOf("  const BILLIARD_RULES = Object.freeze({"); return html.slice(start, html.indexOf("\n  });\n", start) + 6); };
const DISCIPLINES = ["rotation", "straightPool", "nineBall", "tenBall", "jpa9Ball"];
const fixtures = Object.fromEntries(DISCIPLINES.map(d => [d, JSON.parse(read(`tests/fixtures/polyscias-swiftui/pool-${d}-parity.json`))]));
const WEB_OWNED = ["currentGameRecordSaved", "currentGameRecordIdV100"];
/* The D3 web-oracle projection (scripts/generate-polyscias-shadow-fixtures.mjs norm()). */
const d3pair = v => [Number(v?.[1] || 0), Number(v?.[2] || 0)];
function d3Norm(s, undoDepth) {
  const pair = d3pair;
  const rackState = s.activeGameTypeV1 === "tenBall" ? s.tenBallStateV1 : s.activeGameTypeV1 === "nineBall" ? s.nineBallStateV1 : null;
  const foulState = rackState?.consecutiveFouls || (s.activeGameTypeV1 === "rotation" ? s.rotationStateV1?.consecutiveFouls : s.activeGameTypeV1 === "straightPool" ? s.straightPoolStateV1?.consecutiveFouls : { 1: 0, 2: 0 });
  return {
    discipline: s.activeGameTypeV1, current: Number(s.current), startingPlayer: Number(s.startingPlayer), goals: pair(s.goals), rack: Number(s.rack), inning: Number(s.inning),
    scores: pair(s.scores), rackScores: pair(s.rackScores), currentRun: pair(s.currentRun), maxRun: pair(s.maxRun), safety: pair(s.safety), fouls: pair(s.fouls), misses: pair(s.misses),
    usedBalls: [...s.usedBalls].map(Number).sort((a, b) => a - b), rackEnded: Boolean(s.rackEnded), foulLocked: Boolean(s.foulLocked), nextBreakPlayer: Number(s.nextBreakPlayer),
    consecutiveFouls: pair(foulState), ballInHandFor: rackState?.ballInHandFor == null ? null : Number(rackState.ballInHandFor), rackResultCount: Number(rackState?.rackResults?.length || 0),
    spotEventCount: Number((s.tenBallStateV1?.spotEvents || []).length), rackCycle: Number(s.straightPoolStateV1?.rackCycle || 1), rerackEventCount: Number((s.straightPoolStateV1?.rerackEvents || []).length),
    deadBalls: [...s.deadBallsV1].map(Number).sort((a, b) => a - b), deadEventCount: Number(s.jpaDeadEventsV1.length),
    threeCurrentRun: Number(s.threeCushionStateV1.currentRun || 0), threeCurrentInning: Number(s.threeCushionStateV1.currentInning || 1),
    threeCompletedTurns: pair(s.threeCushionStateV1.completedTurns), threeHighRun: pair(s.threeCushionStateV1.highRun), threeInningRowCount: Number(s.threeCushionStateV1.innings.length),
    eventTypes: s.commonEventsV7.map(e => String(e.type || "")), journal: s.commonEventJournalV72.map(e => ({ status: String(e.status || ""), type: String(e.event?.type || "") })), undoDepth
  };
}

test("pool fixtures are pinned to the current shipped index.html, its rules block and every function they exercise", () => {
  for (const [discipline, fixture] of Object.entries(fixtures)) {
    assert.equal(fixture.discipline, discipline);
    assert.equal(fixture.oracle.indexSha256, sha(html));
    assert.equal(fixture.oracle.indexSha256, "d220d1cbcabe9a0c760d730aee144f116390a599114dae6b55061ddbd42b87d1");
    assert.equal(fixture.oracle.rulesSha256, sha(rulesText()));
    for (const [name, digest] of Object.entries(fixture.oracle.functions)) assert.equal(sha(fnText(name)), digest, `${discipline} ${name}`);
    assert.equal(fixture.oracle.maxUndoDepth, 300);
  }
});

test("every captured state is the complete 73-field snapshot; no in-progress save; the break prompt is open exactly while pendingBreakPlayerV61 is set", () => {
  for (const fixture of Object.values(fixtures)) {
    const keys = Object.keys(fixture.scenarios[0].restored).sort();
    assert.equal(keys.length, 73);
    for (const scenario of fixture.scenarios) {
      assert.deepEqual(Object.keys(scenario.restored).sort(), keys, scenario.id);
      for (const point of scenario.trace) {
        assert.deepEqual(Object.keys(point.state).sort(), keys, `${scenario.id} ${point.step}`);
        assert.equal(point.web.proGameMode, false);
        assert.equal(point.web.inProgressKeyPresent, false);
        assert.equal(point.web.breakPromptOpen, point.state.pendingBreakPlayerV61 !== null, `${scenario.id} ${point.step}`);
      }
    }
  }
});

test("record-save fields change only through the Web completed-record save (observed, not ported)", () => {
  for (const fixture of Object.values(fixtures)) {
    for (const scenario of fixture.scenarios.filter(s => !s.webOnly)) {
      for (const point of scenario.trace) {
        if (WEB_OWNED.some(key => JSON.stringify(point.state[key]) !== JSON.stringify(scenario.restored[key]))) assert.equal(point.state.gameEnded, true, `${scenario.id} ${point.step}`);
      }
    }
  }
});

test("Rotation rules seen in the oracle: ball-number points, 1-2-3-1 foul cycle and markers, rack end and next-rack prompt, 300-entry Undo", () => {
  const by = Object.fromEntries(fixtures.rotation.scenarios.map(s => [s.id, s]));
  const at = (id, step) => by[id].trace.find(p => p.step === step).state;
  assert.deepEqual(at("normal-pocket-safety-foul-switch", "2:pocket:5").scores, { 1: 6, 2: 0 });
  const cycle = by["three-foul-cycle"].trace.map(p => p.state.rotationStateV1.consecutiveFouls[1]);
  assert.ok(cycle.includes(3) && cycle.lastIndexOf(1) > cycle.indexOf(3), "the count returns to 1 after 3");
  const markers = at("three-foul-cycle", "16:switch").rows.flatMap(r => [...r.p1, ...r.p2]);
  assert.ok(markers.includes("2 Fouls") && markers.includes("3 Fouls!"));
  const rackEnd = at("rack-end-15-balls-one-player", "15:pocket:15");
  assert.equal(rackEnd.rackEnded, true);
  assert.deepEqual([rackEnd.nextBreakPlayer, rackEnd.pendingBreakPlayerV61, rackEnd.pendingBreakRackV61, rackEnd.pendingBreakStartsNextRackV1], [1, 1, 2, true]);
  assert.equal(at("rack-end-split-players", "16:pocket:15").pendingBreakPlayerV61, 2);
  const simple = by["simple-recording-mode"].trace.at(-2).state;
  assert.equal(simple.rackEnded, true);
  assert.equal(simple.pendingBreakPlayerV61, null, "no prompt in simple recording");
  const both = at("game-end-on-15th-ball", "15:pocket:15");
  assert.deepEqual([both.rackEnded, both.gameEnded, both.pendingBreakPlayerV61], [true, true, null]);
  const long = by["long-match-undo-cap"].trace, idx = i => long.find(p => p.index === i);
  assert.equal(idx(330).undoDepth, 300);
  assert.equal(idx(630).undoDepth, 0);
  assert.deepEqual(idx(635).state, idx(630).state);
});

test("14-1 rules seen in the oracle: 1 point, re-rack at 14 with the run continuing, -1 / -16 three-foul penalty, opening break decision, restore() forcing", () => {
  const by = Object.fromEntries(fixtures.straightPool.scenarios.map(s => [s.id, s]));
  const at = (id, step) => by[id].trace.find(p => p.step === step).state;
  const rerack = at("normal-run-rerack-continues", "14:pocket:14");
  assert.deepEqual([rerack.rack, rerack.usedBalls.length, rerack.scores[1], rerack.currentRun[1], rerack.straightPoolStateV1.rerackEvents.length], [2, 0, 14, 14, 1]);
  const penalty = at("three-foul-penalty-minus-16", "7:foul");
  assert.deepEqual([penalty.scores[1], penalty.rack, penalty.current, penalty.foulLocked, penalty.commonEventsV7.at(-1).type], [-18, 2, 1, false, "FoulPenalty"]);
  const rebreak = at("opening-break-rebreak", "1:decide:rebreak:1");
  assert.deepEqual([rebreak.straightPoolStateV1.phase, rebreak.straightPoolStateV1.openingBreaker, rebreak.usedBalls.length], ["openingBreak", 1, 0]);
  const undone = at("opening-break-rebreak", "3:undo");
  assert.deepEqual([undone.straightPoolStateV1.phase, undone.straightPoolStateV1.openingBreaker], ["playing", null], "restore() forces the phase on Undo");
  assert.equal(at("opening-break-accept-table", "1:decide:accept:2").current, 1);
  const full = at("rerack-full-rack-edge", "1:pocket:15").straightPoolStateV1.rerackEvents.at(-1);
  assert.deepEqual([full.fullRack, full.breakBall], [true, null]);
  assert.equal(at("rerack-break-ball", "1:pocket:15").straightPoolStateV1.rerackEvents.at(-1).breakBall, 14);
  assert.equal(by["restore-forces-14-1-settings"].restored.straightPoolSettingsV1.threeFoul, true);
  for (const scenario of fixtures.straightPool.scenarios) for (const point of scenario.trace) assert.equal(point.state.pendingBreakPlayerV61, null, "14-1 never opens the break prompt here");
  const long = by["long-match-undo-cap"].trace, idx = i => long.find(p => p.index === i);
  assert.equal(idx(330).undoDepth, 300);
  assert.equal(idx(630).undoDepth, 0);
  assert.deepEqual(idx(635).state, idx(630).state);
});

test("9-Ball / 10-Ball rules seen in the oracle: rack wins, early 10 spot, break flow and the Undo that reopens the break screen", () => {
  for (const discipline of ["nineBall", "tenBall"]) {
    const by = Object.fromEntries(fixtures[discipline].scenarios.map(s => [s.id, s]));
    const at = (id, step) => by[id].trace.find(p => p.step === step).state;
    const rk = discipline === "tenBall" ? "tenBallStateV1" : "nineBallStateV1";
    const loss = at("three-foul-loss", "7:foul");
    assert.deepEqual([loss.scores[2], loss.rackEnded, loss[rk].rackResults.at(-1).reason, loss.pendingBreakPlayerV61], [1, true, "threeFoulLoss", 2], discipline);
    const next = by["break-first-legal-then-next-rack"].trace;
    const afterBreak = next.find(p => p.step.endsWith(":break:2")).state;
    assert.deepEqual([afterBreak.rack, afterBreak.usedBalls, afterBreak.commonEventsV7.slice(-2).map(e => e.type)], [2, [2], ["RackStart", "Break"]], discipline);
    const reopened = next[next.findIndex(p => p.step.endsWith(":break:2")) + 1].state;
    assert.deepEqual([reopened.pendingBreakPlayerV61, reopened.pendingBreakBallsV696, reopened.pendingBreakStartsNextRackV1], [1, [2], false], "Undo reopens the break screen");
    const prefoul = at("break-pre-foul", "2:break:|prefoul");
    assert.deepEqual([prefoul.current, prefoul.pendingBreakPlayerV61, prefoul.breakCount], [2, 2, { 1: 0, 2: 1 }], discipline);
    for (const point of by["push-out-normal-path-disabled"].trace) assert.equal(point.state.pushOutStateV730, null, "normal path: no push-out window");
    assert.equal(at("push-out-context-play-return", "4:confirmPush:2").pushOutStateV730.stage, "decision");
    const settings = discipline === "tenBall" ? "tenBallSettingsV1" : "nineBallSettingsV1";
    for (const scenario of fixtures[discipline].scenarios) assert.equal(scenario.restored[settings].pushOut, false, "restore() keeps pushOut false");
    const long = by["long-match-undo-cap"].trace, idx = i => long.find(p => p.index === i);
    assert.equal(idx(330).undoDepth, 300);
    assert.deepEqual(idx(635).state, idx(630).state);
  }
  const ten = Object.fromEntries(fixtures.tenBall.scenarios.map(s => [s.id, s]));
  const spot = ten["early-ten-spot"].trace[1].state;
  assert.deepEqual([spot.usedBalls, spot.tenBallStateV1.spotEvents.length, spot.commonEventsV7.at(-1).type], [[], 1, "SpotBall"]);
});

test("JPA 9-Ball rules seen in the oracle: 9 = 2 points and rack end, dead ball rewind, break dead balls, next rack with the same or the other breaker", () => {
  const by = Object.fromEntries(fixtures.jpa9Ball.scenarios.map(s => [s.id, s]));
  const at = (id, step) => by[id].trace.find(p => p.step === step).state;
  const nine = at("normal-points-nine-ends-rack", "7:pocket:9");
  assert.deepEqual([nine.scores[2], nine.rackEnded, nine.nextBreakPlayer, nine.pendingBreakPlayerV61], [4, true, 2, 2]);
  const dead = at("dead-ball-rewinds", "3:jpaDead");
  assert.deepEqual([dead.scores[1], dead.deadBallsV1, dead.rows[0].p1.at(-1), dead.commonEventsV7.at(-1).type], [1, [5], { type: "jpa_dead", ball: 5 }, "DeadBall"]);
  assert.equal(dead.commonEventsV7.find(e => e.sourceType === "ball_pocketed" && e.data.ball === 5).data.dead, true);
  const afterSafety = at("dead-after-safety-or-foul", "3:jpaDead");
  assert.deepEqual([afterSafety.scores[1], afterSafety.deadBallsV1], [0, [3]], "dead after a safety of the same player");
  const foulBreak = at("break-foul-dead-balls", "2:break:3.9|scratch");
  assert.deepEqual([foulBreak.usedBalls, foulBreak.deadBallsV1, foulBreak.current, foulBreak.scores[1]], [[3], [3], 2, 0], "1-8 dead, the 9 not down, no score");
  const same = by["break-legal-scores-then-next-rack-same-breaker"].trace;
  const sameNext = same.find(p => p.step.endsWith(":break:9.3")).state;
  assert.deepEqual([sameNext.rack, sameNext.inning, sameNext.currentRun[1]], [2, 1, 13], "same breaker: run and inning continue");
  assert.ok(sameNext.analysisEventsV60.some(e => e.type === "break_run_out"), "break run-out");
  const other = at("break-next-rack-other-breaker", "13:break:5");
  assert.deepEqual([other.rack, other.inning, other.currentRun[2], other.current], [2, 2, 0, 1], "other breaker: run ends, inning advances");
  const long = by["long-match-undo-cap"].trace, idx = i => long.find(p => p.index === i);
  assert.equal(idx(330).undoDepth, 300);
  assert.deepEqual(idx(635).state, idx(630).state);
});

test("D3 golden cross-check: the NP6 oracle reproduces the D3 web-oracle JPA 9-Ball trace (persistRestore excluded)", () => {
  const d3 = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
  const toOp = o => o.kind === "pocket" ? `pocket:${o.value}` : o.kind;
  const golden = d3.gameplay.find(s => s.discipline === "jpa9Ball");
  const replica = fixtures.jpa9Ball.scenarios.find(s => s.id === "d3-golden-replica");
  assert.deepEqual(golden.operations.slice(0, 6).map(toOp), replica.ops);
  for (let i = 0; i <= 6; i++) assert.deepEqual(d3Norm(replica.trace[i].state, replica.trace[i].undoDepth), golden.trace[i].state, golden.trace[i].step);
});

test("D3 golden cross-check: the NP5 oracle reproduces the D3 web-oracle 9-Ball and 10-Ball traces (persistRestore excluded)", () => {
  const d3 = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
  const toOp = o => o.kind === "pocket" ? `pocket:${o.value}` : o.kind;
  for (const [discipline, count] of [["nineBall", 7], ["tenBall", 5]]) {
    const golden = d3.gameplay.find(s => s.discipline === discipline);
    const replica = fixtures[discipline].scenarios.find(s => s.id === "d3-golden-replica");
    assert.deepEqual(golden.operations.slice(0, count).map(toOp), replica.ops, discipline);
    for (let i = 0; i <= count; i++) assert.deepEqual(d3Norm(replica.trace[i].state, replica.trace[i].undoDepth), golden.trace[i].state, `${discipline} ${golden.trace[i].step}`);
  }
});

test("D3 golden cross-check: the NP4 oracle reproduces the D3 web-oracle 14-1 trace (persistRestore excluded)", () => {
  const d3 = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
  const golden = d3.gameplay.find(s => s.discipline === "straightPool");
  const replica = fixtures.straightPool.scenarios.find(s => s.id === "d3-golden-replica");
  const toOp = o => o.kind === "pocket" ? `pocket:${o.value}` : o.kind;
  assert.deepEqual(golden.operations.slice(0, 17).map(toOp), replica.ops);
  for (let i = 0; i <= 17; i++) assert.deepEqual(d3Norm(replica.trace[i].state, replica.trace[i].undoDepth), golden.trace[i].state, golden.trace[i].step);
});

test("D3 golden cross-check: the NP3 oracle reproduces the D3 web-oracle Rotation trace (persistRestore excluded)", () => {
  const d3 = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
  assert.equal(d3.oracle.sha256, fixtures.rotation.oracle.indexSha256);
  const golden = d3.gameplay.find(s => s.discipline === "rotation");
  const replica = fixtures.rotation.scenarios.find(s => s.id === "d3-golden-replica");
  const toOp = o => o.kind === "pocket" ? `pocket:${o.value}` : o.kind;
  assert.deepEqual(golden.operations.slice(0, 7).map(toOp), replica.ops);
  const norm = d3Norm;
  for (let i = 0; i <= 7; i++) assert.deepEqual(norm(replica.trace[i].state, replica.trace[i].undoDepth), golden.trace[i].state, golden.trace[i].step);
});

test("the oracle generator uses only an isolated headless shell and never enables the in-progress save", () => {
  const generator = read("scripts/generate-polyscias-pool-parity.mjs");
  assert.match(generator, /Google Chrome\\\.app/);
  assert.match(generator, /path\.basename\(chrome\) !== "chrome-headless-shell"/);
  assert.match(generator, /app\.classList\.remove\("pro-game-mode"\)/);
  assert.doesNotMatch(generator, /classList\.add\("pro-game-mode"\)/);
});

test("the pool port is isolated from the iOS App target, the bridge and storage", () => {
  assert.doesNotMatch(read("ios/App/App.xcodeproj/project.pbxproj"), /PolysciasPoolEngine|FileSystemSynchronized/);
  const swift = read("ios/PolysciasCore/Sources/PolysciasCore/PolysciasPoolEngine.swift");
  assert.doesNotMatch(swift, /UserDefaults|localStorage|FileManager|WKWebView|StoreKit|cueScore\.inProgressMatch\.v1|evaluateJavaScript/);
});
