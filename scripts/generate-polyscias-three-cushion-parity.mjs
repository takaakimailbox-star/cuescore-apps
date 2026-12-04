/*
 * Polyscias NP2 oracle: 3 Cushion score / turn / Undo of the SHIPPED Build 99 Web engine.
 *
 * Boots the real application (tests/browser/p2-browser-kit.mjs: read-only static server, isolated headless shell with a
 * throw-away profile that is deleted on close) and calls the real functions addThreeCushionPointV1(),
 * switchThreeCushionPlayerV1() and undo() from synthetic states. After every captured step it records the complete
 * snapshot() (all state fields) and the Undo depth. Nothing here writes a production source or real user data.
 *
 * - The game screen class "pro-game-mode" is NOT added, so persistInProgressMatchV1() returns before writing: this oracle
 *   creates no in-progress save and is not a re-test of the D3 C capacity issue.
 * - When a scenario ends a game, the Web engine itself saves the completed record into the throw-away profile
 *   (renderOfficialMatchResultV1 -> saveCurrentMatchRecord). That is Web-owned behaviour; it is observed (historyRecordCount)
 *   but never ported.
 *
 * Usage (CHROME must be an isolated headless shell, never the everyday Chrome app or its profiles):
 *   CHROME=<chrome-headless-shell> node scripts/generate-polyscias-three-cushion-parity.mjs [--out <file>] [--check]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) {
  console.error("CHROME must point to an existing isolated chrome-headless-shell binary; the everyday Chrome app is never used.");
  process.exit(2);
}
const { startApp, seed } = await import("../tests/browser/p2-browser-kit.mjs");

const root = path.resolve(import.meta.dirname, "..");
const committed = path.join(root, "tests/fixtures/polyscias-swiftui/three-cushion-score-undo-parity.json");
const outFlag = process.argv.indexOf("--out");
const output = outFlag > 0 && process.argv[outFlag + 1] ? path.resolve(process.argv[outFlag + 1]) : committed;
const html = fs.readFileSync(path.join(root, "index.html"), "utf8");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const fnText = name => {
  const start = html.indexOf(`  function ${name}(`);
  if (start < 0) throw new Error("function not found: " + name);
  const end = html.indexOf("\n  }\n", start);
  return html.slice(start, end + 4);
};
const PINNED_FUNCTIONS = [
  "addThreeCushionPointV1", "switchThreeCushionPlayerV1", "ensureThreeCushionInningV1", "isThreeCushionDrawV1",
  "saveAndDo", "undo", "snapshot", "restore", "updateGame", "checkWinner", "goalReachedPlayer",
  "appendCommonEventV700", "registerUndoInEventJournalV720", "recordAnalysisEventV60", "analysisScoreStateV60",
  "recordCommonEventV7", "buildGameplayEventDataV710", "persistInProgressMatchV1"
];

const T = "2027-01-15T08:00:00.000Z";
const pair = (a, b) => ({ 1: a, 2: b });
const three = (over = {}) => ({ currentRun: 0, currentInning: 1, startingPlayer: 1, completedTurns: pair(0, 0), highRun: pair(0, 0), innings: [], ...over });
const ev = (seq, type, sourceType, player, data, extra = {}) => ({ id: `v7e${seq}_u${seq}`, sequence: seq, schemaVersion: 5, type, sourceType, gameType: "threeCushion", occurredAt: T, rackNumber: 1, inningNumber: 1, player, data, ...extra });
const jr = (seq, event) => ({ journalSequence: seq, status: "active", event });
const repeat = (n, op) => Array.from({ length: n }, () => op);

/* 25 innings without reaching the goal: completedTurns reaches 25/25 on the 50th switch (draw). */
const drawOps = [];
for (let i = 1; i <= 25; i++) {
  if (i % 3 === 0) drawOps.push("carom");
  drawOps.push("switch");
  if (i % 4 === 0) drawOps.push("carom");
  drawOps.push("switch");
}
const drawEnd = drawOps.length;
drawOps.push("carom", "switch", "undo", "switch");
const everyNth = (count, n, tail) => [...new Set([...Array.from({ length: count }, (_, i) => i + 1).filter(i => i % n === 0), ...Array.from({ length: tail }, (_, i) => count - i)])].sort((a, b) => a - b);

const longOps = [...repeat(330, "carom"), ...repeat(305, "undo")];

const SCENARIOS = [
  { id: "normal-run-switch-inning", category: "normal", purpose: "runs, turn changes, inning advance on the starting player", ops: ["carom", "carom", "switch", "carom", "switch", "switch", "carom", "carom", "carom", "switch"] },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle 3 Cushion scenario (persistRestore excluded)", state: { goals: pair(25, 25) }, ops: ["carom", "carom", "switch", "carom", "undo"] },
  { id: "undo-zero-one-multiple", category: "undo", purpose: "Undo with an empty history, one Undo, consecutive Undo past the start", ops: ["undo", "carom", "undo", "undo", "switch", "carom", "carom", "undo", "undo", "undo", "carom"] },
  { id: "undo-branch-id-reuse", category: "undo", purpose: "new operations after Undo (restored sequences reuse event ids)", ops: ["carom", "carom", "undo", "switch", "carom", "undo", "undo", "carom", "switch", "undo"] },
  { id: "win-p1-then-post-end", category: "end", purpose: "goal reached by a run, operations after the end, Undo across the end", state: { goals: pair(3, 3) }, ops: ["carom", "carom", "carom", "carom", "switch", "undo", "carom"] },
  { id: "win-p2-handicap-starting-p2", category: "end", purpose: "player 2 starts (3 Cushion startingPlayer 2) and wins a handicap race", state: { current: 2, startingPlayer: 2, goals: pair(5, 2), threeCushionStateV1: three({ startingPlayer: 2 }) }, ops: ["carom", "switch", "carom", "carom", "switch", "carom"] },
  { id: "draw-at-25-innings", category: "end", purpose: "inning-limit draw (25 completed turns each below the goal), post-end operations, Undo and draw again", state: { goals: pair(15, 15) }, ops: drawOps, capture: everyNth(drawOps.length, 5, 6).concat([drawEnd - 1, drawEnd]).filter((v, i, a) => a.indexOf(v) === i).sort((a, b) => a - b) },
  { id: "initial-ended-goal", category: "initial", purpose: "state already at the goal: the first render ends the game", state: { scores: pair(3, 0), goals: pair(3, 3) }, ops: ["carom", "undo", "switch"] },
  { id: "initial-both-reached-latest-shot", category: "boundary", purpose: "both players at the goal: the latest Shot event decides (player 2)", state: { scores: pair(5, 5), goals: pair(5, 5), commonEventsV7: [ev(1, "Shot", "carom_point", 2, { player: 2, points: 1, inning: 1, run: 1, total: 5 })], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1, commonEventJournalV72: [jr(1, ev(1, "Shot", "carom_point", 2, { player: 2, points: 1, inning: 1, run: 1, total: 5 }))], commonEventJournalSequenceV72: 1 }, ops: ["undo"] },
  { id: "initial-both-reached-ratio", category: "boundary", purpose: "both players at the goal without Shot events: the score/goal ratio decides", state: { scores: pair(5, 8), goals: pair(5, 5) }, ops: ["carom"] },
  { id: "initial-zero-goals", category: "type-edge", purpose: "goals 0/0 (both reached, ratio 0/0)", state: { goals: pair(0, 0) }, ops: ["switch"] },
  { id: "initial-negative-goal", category: "type-edge", purpose: "negative goal for player 1", state: { goals: pair(-1, 5) }, ops: ["carom"] },
  { id: "initial-game-set-dismissed", category: "boundary", purpose: "gameSetDismissed keeps the game open although the goal is reached", state: { scores: pair(3, 0), goals: pair(3, 3), gameSetDismissed: true }, ops: ["carom", "switch", "carom", "undo"] },
  { id: "initial-review-mode-locked", category: "boundary", purpose: "review mode with a winner: operations are locked", state: { scores: pair(3, 1), goals: pair(3, 3), reviewMode: true, gameSetDismissed: true }, ops: ["carom", "switch", "undo"] },
  { id: "initial-review-mode-cleared", category: "boundary", purpose: "review mode without a winner is cleared by the first render", state: { scores: pair(1, 1), goals: pair(3, 3), reviewMode: true }, ops: ["carom", "switch"] },
  {
    id: "resume-mid-match", category: "initial", purpose: "mid-match state (innings rows, prior events and journal, current player 2)",
    state: {
      current: 2, inning: 3, scores: pair(3, 3), currentRun: pair(0, 0), maxRun: pair(2, 3),
      threeCushionStateV1: three({ currentInning: 3, completedTurns: pair(3, 2), highRun: pair(2, 3), innings: [
        { inning: 1, p1: 2, p2: 0, p1Total: 2, p2Total: 0 }, { inning: 2, p1: 0, p2: 3, p1Total: 2, p2Total: 3 }, { inning: 3, p1: 1, p2: null, p1Total: 3, p2Total: 3 }] }),
      commonEventsV7: [ev(1, "Shot", "carom_point", 1, { player: 1, points: 1, inning: 3, run: 1, total: 3 }, { inningNumber: 3 }), ev(2, "TurnChange", "carom_switch", 1, { player: 1, fromPlayer: 1, toPlayer: 2, inning: 3, run: 1 }, { inningNumber: 3 })],
      commonEventSequenceV7: 2, commonEventIdentitySequenceV72: 2,
      commonEventJournalV72: [jr(1, ev(1, "Shot", "carom_point", 1, { player: 1, points: 1, inning: 3, run: 1, total: 3 }, { inningNumber: 3 })), jr(2, ev(2, "TurnChange", "carom_switch", 1, { player: 1, fromPlayer: 1, toPlayer: 2, inning: 3, run: 1 }, { inningNumber: 3 }))],
      commonEventJournalSequenceV72: 2, undoOperationSequenceV72: 1,
      analysisEventsV60: [{ id: "e1", sequence: 1, type: "carom_point", occurredAt: T, rack: 1, inning: 3, player: 1, scores: { total: pair(3, 3), rack: pair(0, 0) }, points: 1, run: 1, total: 3 }],
      analysisEventSequenceV60: 1
    },
    ops: ["carom", "carom", "switch", "carom", "undo", "undo", "undo"]
  },
  { id: "game-end-already-recorded", category: "boundary", purpose: "a GameEnd event of this session already exists: no second game_end", state: { scores: pair(2, 0), goals: pair(3, 3), commonEventsV7: [ev(1, "GameEnd", "game_end", 1, { gameSessionId: "np2-game-end-already-recorded", reason: "race_target_reached" })], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1 }, ops: ["carom"] },
  { id: "inning-mismatch", category: "type-edge", purpose: "global inning differs from the 3 Cushion inning (switch copies the 3 Cushion inning)", state: { current: 2, inning: 7, threeCushionStateV1: three({ currentInning: 2 }) }, ops: ["carom", "switch", "carom"] },
  { id: "large-numbers-double-semantics", category: "type-edge", purpose: "JS double arithmetic beyond 2^53 and 1e21 sequences (NP1 1e20 lesson)", state: { scores: pair(9007199254740992, 0), goals: pair(1e20, 1e300), maxRun: pair(1e20, 0), threeCushionStateV1: three({ highRun: pair(1e20, 0) }), commonEventSequenceV7: 1e21, commonEventIdentitySequenceV72: 1e21, analysisEventSequenceV60: 9007199254740993 }, ops: ["carom", "carom", "switch", "carom", "undo"] },
  { id: "numeric-session-already-recorded", category: "type-edge", purpose: "numeric session ID 1e20 matches a recorded GameEnd written as the string \"100000000000000000000\"", state: { currentGameSessionIdV104: 1e20, scores: pair(2, 0), goals: pair(3, 3), commonEventsV7: [ev(1, "GameEnd", "game_end", 1, { gameSessionId: "100000000000000000000", reason: "race_target_reached" })], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1 }, ops: ["carom"] },
  { id: "numeric-session-new-end", category: "type-edge", purpose: "numeric session ID 1e20 written into a new game_end event", state: { currentGameSessionIdV104: 1e20, scores: pair(2, 0), goals: pair(3, 3) }, ops: ["carom"] },
  { id: "fractional-goal", category: "type-edge", purpose: "fractional goal 2.5", state: { goals: pair(2.5, 2.5) }, ops: ["carom", "carom", "carom"] },
  /* Restore fallbacks of computed sequences (Codex NP2 review 2026-11-20): restore() applies Number(x) || length to the
   * sequences on every Undo, so a saved 0 becomes the event count while negative values (truthy) are kept. */
  { id: "negative-sequences-undo-restore", category: "type-edge", purpose: "sequences -1: the state saved before the 2nd point holds 0, which restore() replaces by the event counts on Undo", state: { goals: pair(1000, 1000), analysisEventSequenceV60: -1, commonEventSequenceV7: -1, commonEventIdentitySequenceV72: -1, commonEventJournalSequenceV72: -1 }, ops: ["carom", "carom", "undo", "switch", "undo"] },
  { id: "negative-two-sequences-undo-chain", category: "type-edge", purpose: "sequences -2 and undoOperation -1: Undo restores 0 (fallback) then -1 and -2 (kept)", state: { goals: pair(1000, 1000), analysisEventSequenceV60: -2, commonEventSequenceV7: -2, commonEventIdentitySequenceV72: -2, commonEventJournalSequenceV72: -2, undoOperationSequenceV72: -1 }, ops: ["carom", "carom", "carom", "undo", "undo", "undo", "switch", "undo"] },
  { id: "mixed-sequences-identity-fallback", category: "type-edge", purpose: "identity -1 with common sequence 3: a restored identity 0 falls back to the restored common sequence", state: { goals: pair(1000, 1000), commonEventSequenceV7: 3, commonEventIdentitySequenceV72: -1, commonEventJournalSequenceV72: -1, analysisEventSequenceV60: -1, undoOperationSequenceV72: -1 }, ops: ["carom", "carom", "undo", "carom", "undo", "undo"] },
  { id: "zero-sequences-with-prior-events", category: "type-edge", purpose: "sequences 0 with prior events: restore() replaces them by the event counts already when the state is entered", state: { goals: pair(1000, 1000), commonEventsV7: [ev(1, "Shot", "carom_point", 1, { player: 1, points: 1, inning: 1, run: 1, total: 1 }), ev(2, "TurnChange", "carom_switch", 1, { player: 1, fromPlayer: 1, toPlayer: 2, inning: 1, run: 1 })], commonEventJournalV72: [jr(1, ev(1, "Shot", "carom_point", 1, { player: 1, points: 1, inning: 1, run: 1, total: 1 })), jr(2, ev(2, "TurnChange", "carom_switch", 1, { player: 1, fromPlayer: 1, toPlayer: 2, inning: 1, run: 1 }))], analysisEventsV60: [{ id: "e1", sequence: 1, type: "carom_point", occurredAt: T, rack: 1, inning: 1, player: 1, scores: { total: pair(1, 0), rack: pair(0, 0) }, points: 1, run: 1, total: 1 }], current: 2, scores: pair(1, 0), commonEventSequenceV7: 0, commonEventIdentitySequenceV72: 0, commonEventJournalSequenceV72: 0, analysisEventSequenceV60: 0 }, ops: ["carom", "undo"] },
  { id: "long-match-undo-cap", category: "long", purpose: "330 points then 305 Undo: the 300-entry Undo limit (MAX_UNDO_DEPTH_V111)", state: { goals: pair(1000, 1000) }, ops: longOps, capture: [1, 2, 30, 31, 100, 299, 300, 301, 330, 331, 480, 629, 630, 631, 635] },
  /* Web-only: values the Swift port refuses (non-number scores, a third player, another discipline). Recorded for transparency. */
  { id: "web-only-string-scores", category: "web-only", webOnly: true, purpose: "string scores: the Web engine concatenates (\"3\"+1)", state: { scores: pair("3", 0), goals: pair("5", 5) }, ops: ["carom"] },
  { id: "web-only-current-3", category: "web-only", webOnly: true, purpose: "current player 3", state: { current: 3 }, ops: ["carom"] },
  { id: "web-only-null-session", category: "web-only", webOnly: true, purpose: "null session ID (the app global is cleared first, since restore() keeps the previous session for a falsy one): the Web record save assigns a random UUID at the game end (recorded as <uuid>)", clearGlobalSession: true, state: { currentGameSessionIdV104: null, scores: pair(2, 0), goals: pair(3, 3) }, ops: ["carom", "undo", "carom"] },
  { id: "web-only-other-discipline", category: "web-only", webOnly: true, purpose: "Rotation state: the 3 Cushion functions ignore it", state: { activeGameTypeV1: "rotation" }, ops: ["carom", "switch"] }
];

const base = id => ({
  activeGameTypeV1: "threeCushion", jpa9SkillLevelsV1: pair(5, 5), deadBallsV1: [], jpaLastPocketV1: null, jpaDeadEventsV1: [],
  nineBallSettingsV1: { breakRule: "winner", threeFoul: true, pushOut: false, illegalBreak: true, recordMode: "detail", nineOnFoot: false, breakBox: false },
  nineBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [] },
  tenBallSettingsV1: { breakRule: "winner", threeFoul: true, pushOut: false, illegalBreak: true, recordMode: "detail", breakBox: false },
  tenBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [], spotEvents: [] },
  rotationStateV1: { consecutiveFouls: pair(0, 0) },
  straightPoolSettingsV1: { threeFoul: true, openingBreak: false, recordMode: "detail" },
  straightPoolStateV1: { consecutiveFouls: pair(0, 0), openingBreaker: null, phase: "playing", rackCycle: 1, spotEvents: [], rerackEvents: [], openingBreakEvents: [] },
  threeCushionSettingsV1: { variant: "threeCushion", drawAt25: true }, threeCushionStateV1: three(),
  current: 1, startingPlayer: 1, goals: pair(25, 25), rack: 1, inning: 1, scores: pair(0, 0), rackScores: pair(0, 0),
  breakCount: pair(1, 0), currentRun: pair(0, 0), maxRun: pair(0, 0), safety: pair(0, 0), fouls: pair(0, 0), misses: pair(0, 0),
  usedBalls: [], rows: [], rackEnded: false, foulLocked: false, forceNewRow: true, gameEnded: false, gameSetDismissed: false, reviewMode: false, nextBreakPlayer: 1,
  currentGameRecordSaved: false, currentGameRecordIdV100: null, currentGameSessionIdV104: `np2-${id}`, currentGameStartedAt: T,
  selectedRegisteredPlayer: pair(null, null), currentMatchCategoryV38: "", currentMatchSeasonV38: "", recordingModeV611: "detail",
  currentGameReflectionV840: { mood: "", mental: [], technicalNote: "", nextFocus: "", freeMemo: "" },
  currentPlayerReflectionsV841: { 1: { mood: "", mental: [], technicalNote: "", nextFocus: "", freeMemo: "" }, 2: { mood: "", mental: [], technicalNote: "", nextFocus: "", freeMemo: "" } },
  analysisEventsV60: [], analysisEventSequenceV60: 0, commonEventsV7: [], commonEventSequenceV7: 0, commonEventJournalV72: [],
  commonEventJournalSequenceV72: 0, commonEventIdentitySequenceV72: 0, undoOperationSequenceV72: 0,
  pendingBreakPlayerV61: null, pendingBreakRackV61: null, pendingBreakResultV695: null, pendingBreakPushOutV695: false, pendingBreakBallsV696: [],
  pendingBreakNoInV702: false, pendingBreakPreFoulV1: false, pendingBreakScratchV696: false, pendingBreakIllegalV696: false, pendingSafetyV62: null, pendingFoulV63: null,
  turnLockReasonV62: null, pushOutStateV730: null, pushOutInputBallsV730: [], pushOutInputScratchV730: false, breakUndoRestoreV697: null,
  pendingBreakStartsNextRackV1: false, rackBreakPromptQueuedV1: false
});

const scenarioProgram = spec => `(()=>{
  const spec=${JSON.stringify(spec)};
  const history=()=>{try{return readMatchRecords().length}catch(_){return -1}};
  const web=()=>({historyRecordCount:history(),inProgressKeyPresent:localStorage.getItem(inProgressMatchStorageKeyV1())!==null,proGameMode:app.classList.contains("pro-game-mode")});
  const point=(step,index)=>({step,index,state:snapshot(),undoDepth:undoHistory.length,web:web()});
  app.classList.remove("pro-game-mode");
  if(spec.clearGlobalSession)currentGameSessionIdV104=null;
  const b=snapshot();Object.assign(b,spec.input);
  restore(b);undoHistory=[];
  const restored=snapshot();
  updateGame();
  const trace=[point("initial",0)];
  const capture=spec.capture?new Set(spec.capture):null;
  spec.ops.forEach((op,i)=>{
    if(op==="carom")addThreeCushionPointV1();else if(op==="switch")switchThreeCushionPlayerV1();else if(op==="undo")undo();else throw new Error("unknown op "+op);
    const index=i+1;
    if(!capture||capture.has(index)||index===spec.ops.length)trace.push(point(String(index)+":"+op,index));
  });
  return {restored,trace,frozenNow:new Date().toISOString(),maxUndoDepth:MAX_UNDO_DEPTH_V111};
})()`;

const app = await startApp({ mode: "free", seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 300000 });
const results = [];
let frozenNow = null, maxUndoDepth = null;
try {
  for (const scenario of SCENARIOS) {
    const input = { ...base(scenario.id), ...(scenario.state || {}) };
    const value = await app.evalJs(scenarioProgram({ input, ops: scenario.ops, capture: scenario.capture || null, clearGlobalSession: Boolean(scenario.clearGlobalSession) }));
    frozenNow = value.frozenNow; maxUndoDepth = value.maxUndoDepth;
    /* Web-only evidence may contain random UUIDs created by the Web record save; they are replaced so the fixture stays
     * reproducible. Parity scenarios are never rewritten. */
    if (scenario.webOnly) for (const key of ["restored", "trace"]) value[key] = JSON.parse(JSON.stringify(value[key]).replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g, "<uuid>"));
    results.push({ id: scenario.id, category: scenario.category, purpose: scenario.purpose, webOnly: Boolean(scenario.webOnly), ops: scenario.ops,
      captured: scenario.capture ? "checkpoints" : "every step", input, restored: value.restored, trace: value.trace });
  }
} finally {
  await app.close();
}

const fixture = {
  schemaVersion: 1,
  oracle: {
    kind: "shipped Build 99 Web engine in an isolated headless shell (temporary profile, deleted on close)",
    indexSha256: sha(html), functions: Object.fromEntries(PINNED_FUNCTIONS.map(name => [name, sha(fnText(name))])),
    browser: app.version, frozenNow, maxUndoDepth, inProgressSave: "not triggered (pro-game-mode absent)", owner: "Web", swiftWritesProductStorage: false,
    webOnlyNormalization: "UUID strings in web-only scenarios are replaced by <uuid>; parity scenarios are recorded verbatim"
  },
  scenarios: results
};
const text = JSON.stringify(fixture, null, 1) + "\n";
if (process.argv.includes("--check")) {
  const current = fs.readFileSync(committed, "utf8");
  if (current !== text) { console.error("fixture drift"); process.exit(1); }
  console.log("fixture up to date:", results.length, "scenarios");
} else {
  fs.mkdirSync(path.dirname(output), { recursive: true });
  fs.writeFileSync(output, text);
  console.log(JSON.stringify({ output, scenarios: results.length, tracePoints: results.reduce((n, s) => n + s.trace.length, 0), indexSha256: fixture.oracle.indexSha256, browser: app.version, frozenNow, maxUndoDepth, bytes: text.length }));
}
