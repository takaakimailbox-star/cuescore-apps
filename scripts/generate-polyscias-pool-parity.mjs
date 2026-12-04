/*
 * Polyscias NP3-NP6 oracle: pocket-ball score / turn / Undo of the SHIPPED Build 99 Web engine.
 *
 * Boots the real application (tests/browser/p2-browser-kit.mjs: read-only static server, isolated headless shell with a
 * throw-away profile deleted on close) and calls the real game functions (pocketBall, switchPlayer, safetyEvent,
 * foulEvent, undo, ...) from synthetic states. At every captured point it records the complete snapshot() (all state
 * fields), the Undo depth and a few Web-side observations. Nothing here writes a production source or real user data.
 *
 * - "pro-game-mode" is NOT added, so persistInProgressMatchV1() writes no in-progress save (not a D3 C re-test).
 * - A game end makes the Web engine save a completed record into the throw-away profile (Web-owned, observed only).
 * - breakPromptOpen records whether the break-result overlay is open (DOM), to check that the Swift port may derive it
 *   from pendingBreakPlayerV61.
 *
 * Usage (CHROME must be an isolated chrome-headless-shell, never the everyday Chrome app or its profiles):
 *   CHROME=<chrome-headless-shell> node scripts/generate-polyscias-pool-parity.mjs --discipline rotation [--out <file>] [--check]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) {
  console.error("CHROME must point to an existing isolated chrome-headless-shell binary; the everyday Chrome app is never used.");
  process.exit(2);
}
const disciplineFlag = process.argv.indexOf("--discipline");
const discipline = disciplineFlag > 0 ? process.argv[disciplineFlag + 1] : "";
const root = path.resolve(import.meta.dirname, "..");
const html = fs.readFileSync(path.join(root, "index.html"), "utf8");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const fnText = name => {
  const start = html.indexOf(`  function ${name}(`);
  if (start < 0) throw new Error("function not found: " + name);
  const lineEnd = html.indexOf("\n", start);
  const firstLine = html.slice(start, lineEnd);
  if ((firstLine.match(/\{/g) || []).length === (firstLine.match(/\}/g) || []).length) return firstLine + "\n";
  return html.slice(start, html.indexOf("\n  }\n", start) + 4);
};
const rulesText = () => { const start = html.indexOf("  const BILLIARD_RULES = Object.freeze({"); return html.slice(start, html.indexOf("\n  });\n", start) + 6); };

const COMMON_FUNCTIONS = [
  "pocketBall", "switchPlayer", "safetyEvent", "foulEvent", "undo", "saveAndDo", "snapshot", "restore", "updateGame", "updateButtons",
  "checkWinner", "goalReachedPlayer", "appendCommonEventV700", "registerUndoInEventJournalV720", "recordAnalysisEventV60", "analysisScoreStateV60",
  "recordCommonEventV7", "buildGameplayEventDataV710", "scoreStateForPlayerV710", "activeBallPointsV1", "getActiveRuleV699", "ensureCurrentRow",
  "currentTurnLabel", "addItemToCurrent", "replaceCurrentFoulMarkerV1", "endCurrentRun", "beginManualTurnChangeV1", "clearPushOutWindowV730",
  "foulPhaseV63", "scoreSituationV63", "beginPendingFoulV63", "resolvePendingFoulV63", "resolvePendingSafetyV62", "beginPendingSafetyV62",
  "showBreakResultPromptV61", "resetBreakPromptSelectionV695", "closeBreakResultPromptV61", "persistInProgressMatchV1"
];
const RACK_FUNCTIONS = ["completeNineBallRackV1", "spotNineBallV1", "spotTenBallV1", "activeRackStateV1", "isNineBallPushOutEnabledV1", "isPushOutAvailableV730",
  "armPushOutWindowV730", "openPushOutV730", "confirmPushOutV730", "decidePushOutV730", "saveBreakResultV61", "buildBreakDecisionV700", "recordBreakEventV700",
  "startNextRackWith", "restoreBreakPromptFromUndoV697", "activeBreakBallCountV1"];
const DISCIPLINE_FUNCTIONS = { rotation: ["rotationFoulCountV1", "incrementRotationFoulV1"], straightPool: ["straightPoolSpotAndMaybeRerackV1", "queueStraightPoolNoticeV1", "openStraightBreakDecisionV1", "decideStraightBreakV1"], nineBall: RACK_FUNCTIONS, tenBall: RACK_FUNCTIONS,
  jpa9Ball: ["canMarkJPADeadV1", "markLastJPA9BallDeadV1", "jpaBreakDeadBallsV1", "jpaDeadBallNumberV1", "saveBreakResultV61", "buildBreakDecisionV700", "recordBreakEventV700",
    "startNextRackWith", "finalizeBreakRunOutV695", "restoreBreakPromptFromUndoV697", "activeBreakBallCountV1", "armPushOutWindowV730", "isNineBallPushOutEnabledV1", "selectBreakPlayerV1"] };

const T = "2027-01-15T08:00:00.000Z";
const pair = (a, b) => ({ 1: a, 2: b });
const repeat = (n, op) => Array.from({ length: n }, () => op);
const pockets = balls => balls.map(b => `pocket:${b}`);
const range = (a, b) => Array.from({ length: b - a + 1 }, (_, i) => a + i);
const ev = (seq, type, sourceType, player, data, extra = {}) => ({ id: `v7e${seq}_u${seq}`, sequence: seq, schemaVersion: 5, type, sourceType, gameType: "rotation", occurredAt: T, rackNumber: 1, inningNumber: 1, player, data, ...extra });

const base = (id, gameType) => ({
  activeGameTypeV1: gameType, jpa9SkillLevelsV1: pair(5, 5), deadBallsV1: [], jpaLastPocketV1: null, jpaDeadEventsV1: [],
  nineBallSettingsV1: { breakRule: "winner", threeFoul: true, pushOut: false, illegalBreak: true, recordMode: "detail", nineOnFoot: false, breakBox: false },
  nineBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [] },
  tenBallSettingsV1: { breakRule: "winner", threeFoul: true, pushOut: false, illegalBreak: true, recordMode: "detail", breakBox: false },
  tenBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [], spotEvents: [] },
  rotationStateV1: { consecutiveFouls: pair(0, 0) },
  straightPoolSettingsV1: { threeFoul: true, openingBreak: false, recordMode: "detail" },
  straightPoolStateV1: { consecutiveFouls: pair(0, 0), openingBreaker: null, phase: "playing", rackCycle: 1, spotEvents: [], rerackEvents: [], openingBreakEvents: [] },
  threeCushionSettingsV1: { variant: "threeCushion", drawAt25: true },
  threeCushionStateV1: { currentRun: 0, currentInning: 1, startingPlayer: 1, completedTurns: pair(0, 0), highRun: pair(0, 0), innings: [] },
  current: 1, startingPlayer: 1, goals: pair(120, 120), rack: 1, inning: 1, scores: pair(0, 0), rackScores: pair(0, 0),
  breakCount: pair(1, 0), currentRun: pair(0, 0), maxRun: pair(0, 0), safety: pair(0, 0), fouls: pair(0, 0), misses: pair(0, 0),
  usedBalls: [], rows: [], rackEnded: false, foulLocked: false, forceNewRow: true, gameEnded: false, gameSetDismissed: false, reviewMode: false, nextBreakPlayer: 1,
  currentGameRecordSaved: false, currentGameRecordIdV100: null, currentGameSessionIdV104: `np-${id}`, currentGameStartedAt: T,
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

/* ---------- Rotation (NP3) ---------- */
const foulCycle = [];
for (let i = 0; i < 4; i++) foulCycle.push("foul", "switch", "foul", "switch"); // each player: foul count 1,2,3,1
const longRotation = [...pockets([1, 2, 3]), ...Array.from({ length: 327 }, (_, i) => ["safety", "switch", "foul", "switch"][i % 4]), ...repeat(305, "undo")];
const ROTATION = [
  { id: "normal-pocket-safety-foul-switch", category: "normal", purpose: "ball-number points, safety and foul locks, pending safety/foul resolved by the opponent", ops: [...pockets([1, 5]), "safety", "switch", "pocket:2", "foul", "switch", "pocket:3", "switch", "switch", "pocket:4", "switch"] },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle Rotation scenario (persistRestore excluded)", ops: ["pocket:1", "pocket:5", "safety", "switch", "foul", "switch", "undo"] },
  { id: "three-foul-cycle", category: "foul", purpose: "consecutive fouls 1-2-3 then back to 1 (no loss), \"2 Fouls\"/\"3 Fouls!\" log markers, a pocket resets the count", ops: [...foulCycle, "pocket:6", "foul", "switch", "switch", "foul"] },
  { id: "miss-resets-foul-count", category: "foul", purpose: "an unlocked switch (miss) resets the shooter's foul count; a locked switch does not", ops: ["foul", "switch", "switch", "foul", "switch", "switch", "switch", "foul"] },
  { id: "pending-safety-and-foul-paths", category: "pending", purpose: "pending safety resolved by opponent safety/miss/foul/score; pending foul resolved by miss/safety/foul/score", ops: ["safety", "switch", "safety", "switch", "switch", "safety", "switch", "foul", "switch", "foul", "switch", "switch", "foul", "switch", "safety", "switch", "pocket:7"] },
  { id: "rack-end-15-balls-one-player", category: "rack-end", purpose: "15th ball ends the rack: nextBreakPlayer, next-rack break prompt state, locked operations, Undo reopens the rack", state: { goals: pair(500, 500) }, ops: [...pockets(range(1, 15)), "pocket:1", "switch", "safety", "foul", "undo", "pocket:15"] },
  { id: "rack-end-split-players", category: "rack-end", purpose: "rack finished by player 2: next breaker 2", state: { goals: pair(500, 500) }, ops: [...pockets(range(1, 7)), "switch", ...pockets(range(8, 15)), "undo", "undo", "pocket:14", "pocket:15"] },
  { id: "game-end-by-points", category: "end", purpose: "race target reached, operations after the end, Undo across the end (Web removes the saved record)", state: { goals: pair(10, 120) }, ops: ["pocket:4", "pocket:6", "pocket:7", "switch", "safety", "foul", "undo", "pocket:9"] },
  { id: "game-end-on-15th-ball", category: "end", purpose: "goal reached by the 15th ball: game end wins over the next-rack prompt", ops: [...pockets(range(1, 15)), "undo", "pocket:15"] },
  { id: "undo-zero-one-multiple-branch", category: "undo", purpose: "Undo with an empty history, one, consecutive, past the start, then new operations", ops: ["undo", "pocket:3", "undo", "undo", "safety", "undo", "foul", "switch", "undo", "undo", "pocket:7", "pocket:8", "undo", "switch", "undo", "undo", "undo", "pocket:2"] },
  { id: "simple-recording-mode", category: "boundary", purpose: "simple recording: no pending safety, safety result unclassified, no break prompt at the rack end", state: { recordingModeV611: "simple", goals: pair(500, 500) }, ops: ["safety", "switch", "foul", "switch", ...pockets(range(1, 15)), "undo"] },
  { id: "initial-locked-with-pendings", category: "initial", purpose: "resume with a foul lock, a pending safety and a pending foul", state: { current: 2, foulLocked: true, turnLockReasonV62: "foul", pendingSafetyV62: { player: 2, opponent: 1, rack: 1, inning: 1 }, pendingFoulV63: { player: 2, opponent: 1, rack: 1, inning: 1, scoreAtFoul: 0, opponentScoreAtFoul: 0 }, rotationStateV1: { consecutiveFouls: pair(0, 2) }, fouls: pair(0, 2) }, ops: ["pocket:1", "safety", "foul", "switch", "pocket:2", "switch", "undo", "undo"] },
  { id: "initial-rack-ended", category: "initial", purpose: "resume at a finished rack: the first render opens the next-rack break prompt", state: { usedBalls: range(1, 15), rackEnded: true, nextBreakPlayer: 2, scores: pair(70, 50), rackScores: pair(70, 50), goals: pair(500, 500) }, ops: ["pocket:3", "switch", "undo"] },
  { id: "initial-break-prompt-values-cleared", category: "initial", purpose: "pending break values in the input are cleared by restore()", state: { pendingBreakPlayerV61: 1, pendingBreakRackV61: 3, pendingBreakResultV695: "x", pendingBreakPushOutV695: true, pendingBreakBallsV696: [1, 2], pendingBreakNoInV702: true, pendingBreakPreFoulV1: true, pendingBreakScratchV696: true, pendingBreakIllegalV696: true, pendingBreakStartsNextRackV1: true, rackBreakPromptQueuedV1: true }, ops: ["pocket:1", "undo"] },
  { id: "resume-mid-rack-rows", category: "initial", purpose: "existing rows, used balls in insertion order, same-inning row reuse (forceNewRow false), current 2 / startingPlayer 2", state: { current: 2, startingPlayer: 2, inning: 3, usedBalls: [5, 1, 9], scores: pair(6, 9), rackScores: pair(6, 9), maxRun: pair(5, 9), rows: [{ rack: 1, inning: 1, label: "1", p1: [], p2: [9] }, { rack: 1, inning: 2, label: "2", p1: [5, 1], p2: ["S"] }, { rack: 1, inning: 3, label: "3", p1: [], p2: ["F"] }], forceNewRow: false, rotationStateV1: { consecutiveFouls: pair(0, 1) } }, ops: ["pocket:2", "foul", "switch", "pocket:3", "switch", "pocket:4", "undo", "undo", "undo"] },
  { id: "resume-force-new-row-same-inning", category: "initial", purpose: "forceNewRow true with a row for the same rack and inning: the Web engine still opens a new row (NP3 mutant M7 coverage)", state: { rows: [{ rack: 1, inning: 1, label: "1", p1: [3], p2: [] }], forceNewRow: true, usedBalls: [3], scores: pair(3, 0), rackScores: pair(3, 0), currentRun: pair(3, 0), maxRun: pair(3, 0) }, ops: ["pocket:4", "pocket:5", "switch", "undo", "undo"] },
  { id: "object-event-id-undo", category: "type-edge", purpose: "an event whose id is an object: after the JSON copies of Undo it never matches by reference, so the Web audit lists it as invalidated (Codex NP3 alias review)", state: { commonEventsV7: [{ ...ev(1, "Shot", "ball_pocketed", 1, { player: 1, ball: 9, points: 9 }), id: { x: 1 } }], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1, commonEventJournalV72: [{ journalSequence: 1, status: "active", event: { ...ev(1, "Shot", "ball_pocketed", 1, { player: 1, ball: 9, points: 9 }), id: { x: 1 } } }], commonEventJournalSequenceV72: 1 }, ops: ["pocket:1", "undo", "pocket:2", "safety", "undo"] },
  { id: "restore-normalisation-inputs", category: "type-edge", purpose: "restore(): duplicate used balls, null misses, null nextBreakPlayer, reviewMode 1, recording mode other text, category number", state: { usedBalls: [3, 3, 8], misses: null, nextBreakPlayer: null, reviewMode: 1, recordingModeV611: "other", currentMatchCategoryV38: 7, scores: pair(11, 0), rackScores: pair(11, 0) }, ops: ["pocket:3", "pocket:4", "switch", "undo"] },
  { id: "both-reached-latest-shot", category: "boundary", purpose: "both players at the goal at the start: the latest Shot event decides", state: { scores: pair(120, 121), commonEventsV7: [ev(1, "Shot", "ball_pocketed", 1, { player: 1, ball: 4, points: 4 })], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1 }, ops: ["undo"] },
  { id: "large-numbers-and-sequences", category: "type-edge", purpose: "doubles beyond 2^53, 1e21 sequences, negative sequences restored on Undo, numeric session 1e20 with a game end", state: { currentGameSessionIdV104: 1e20, scores: pair(9007199254740992, 0), goals: pair(9007199254741000, 1e300), commonEventSequenceV7: 1e21, commonEventIdentitySequenceV72: 1e21, analysisEventSequenceV60: -1, commonEventJournalSequenceV72: -1 }, ops: ["pocket:1", "pocket:2", "undo", "pocket:15", "switch", "undo", "pocket:9"] },
  { id: "fractional-goal", category: "type-edge", purpose: "goal 2.5: 2 points stay below, 3 points reach it", state: { goals: pair(2.5, 1000) }, ops: ["pocket:2", "pocket:1", "undo"] },
  { id: "zero-goal-already-reached", category: "type-edge", purpose: "goal 0 for player 2: the first render ends the game for player 2", state: { goals: pair(120, 0) }, ops: ["pocket:2", "undo"] },
  { id: "long-match-undo-cap", category: "long", purpose: "330 operations (3 pockets, then safety/switch/foul/switch) and 305 Undo: the 300-entry limit", ops: longRotation, capture: [1, 3, 100, 299, 300, 301, 330, 331, 630, 631, 635] },
  { id: "web-only-string-scores", category: "web-only", webOnly: true, purpose: "string scores: the Web engine concatenates", state: { scores: pair("3", 0), goals: pair("50", 120) }, ops: ["pocket:5"] },
  { id: "web-only-current-3", category: "web-only", webOnly: true, purpose: "current player 3", state: { current: 3 }, ops: ["pocket:5", "switch"] },
  { id: "web-only-push-out-window", category: "web-only", webOnly: true, purpose: "a push-out window in a Rotation state (push-out is disabled for Rotation)", state: { pushOutStateV730: { stage: "available", rack: 1, breaker: 1, executor: 1, chooser: null, pocketedBalls: [], scratch: false, sourceBreakEventId: null } }, ops: ["pocket:5"] },
  { id: "web-only-object-dead-balls", category: "web-only", webOnly: true, purpose: "deadBallsV1 with two equal-looking objects: the JS Set keeps both references (Codex NP3 alias case)", state: { deadBallsV1: [{ ball: 2 }, { ball: 2 }] }, ops: ["pocket:1", "undo"] },
  { id: "web-only-object-push-out-input-balls", category: "web-only", webOnly: true, purpose: "pushOutInputBallsV730 with two equal-looking objects (Codex NP3 alias case)", state: { pushOutInputBallsV730: [{ ball: 2 }, { ball: 2 }] }, ops: ["pocket:1", "undo"] },
  { id: "web-only-null-session", category: "web-only", webOnly: true, clearGlobalSession: true, purpose: "null session ID: the Web record save assigns a random UUID at the game end (recorded as <uuid>)", state: { currentGameSessionIdV104: null, goals: pair(5, 120) }, ops: ["pocket:5", "undo", "pocket:5"] },
  /* Appended for full-native Gate2 (2026-11-25): the Rotation break screen (match start and next rack). Earlier scenarios unchanged. */
  { id: "gate2-break-legal-scored", category: "break", purpose: "Rotation first break with balls 3 and 5: they score their numbers and stay down, the breaker continues; Undo re-opens the break screen", state: { goals: pair(500, 500) }, ops: ["openBreak:1:1", "break:3.5", "pocket:1", "switch", "undo", "undo", "undo", "break:3.5"] },
  { id: "gate2-break-dry", category: "break", purpose: "Rotation dry break: the turn passes to the opponent (Rotation branch), new row", state: { goals: pair(500, 500) }, ops: ["openBreak:1:1", "break:", "pocket:2", "switch", "undo", "undo", "undo"] },
  { id: "gate2-break-scratch", category: "break", purpose: "Rotation break scratch with ball 4: ball scores and stays down, foul count 1 (incrementRotationFoulV1), break_scratch lock, then the opponent", state: { goals: pair(500, 500) }, ops: ["openBreak:1:1", "break:4|scratch", "switch", "pocket:5", "foul", "switch", "undo", "undo", "undo", "undo"] },
  { id: "gate2-break-prefoul", category: "break", purpose: "Rotation pre-break foul: no score, the turn passes, the break screen re-opens for the opponent; the opponent breaks", state: { goals: pair(500, 500) }, ops: ["openBreak:1:1", "break:|prefoul", "break:2", "pocket:1", "undo", "undo", "undo"] },
  { id: "gate2-break-run-to-rack-end-next-rack", category: "break", purpose: "Rotation first break, the remaining balls to the rack end, the next-rack break screen, the next-rack break (rack start + break) with balls, play, Undo back through the next rack", state: { goals: pair(500, 500) }, ops: ["openBreak:1:1", "break:1.2", ...pockets(range(3, 15)), "break:4.9", "pocket:1", "switch", "undo", "undo", "undo", "undo", "break:"] },
  { id: "gate2-next-rack-scratch-and-dry", category: "break", purpose: "Rotation next-rack break with a scratch, Undo, then a dry next-rack break", state: { goals: pair(500, 500) }, ops: [...pockets(range(1, 15)), "break:7|scratch", "switch", "undo", "undo", "break:", "switch", "pocket:2"] }
];

/* ---------- 14-1 (NP4) ---------- */
const evg = (gameType, seq, type, sourceType, player, data) => ({ ...ev(seq, type, sourceType, player, data), gameType });
const longStraight = [];
for (let i = 0; longStraight.length < 330; i++) { longStraight.push(...pockets(range(1, 14))); longStraight.push("switch"); if (i % 2 === 1) longStraight.push("foul", "switch"); }
longStraight.length = 330;
const longStraightOps = [...longStraight, ...repeat(305, "undo")];
const STRAIGHT = [
  { id: "normal-run-rerack-continues", category: "normal", purpose: "1 point per ball, the 14th ball re-racks (rack+1, run continues, Rerack event), play goes on in the new rack", state: { goals: pair(100, 100) }, ops: [...pockets(range(1, 14)), "pocket:15", "pocket:1", "pocket:2", "switch", "pocket:3", "safety", "switch", "pocket:4"] },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle 14-1 scenario (persistRestore excluded)", state: { goals: pair(100, 100) }, ops: [...pockets(range(1, 14)), "foul", "switch", "undo"] },
  { id: "three-foul-penalty-minus-16", category: "foul", purpose: "single fouls -1; the third consecutive foul adds -15 (total -16), clears the table, rack+1, the fouler breaks again, FoulPenalty event", state: { goals: pair(100, 100) }, ops: ["foul", "switch", "switch", "foul", "switch", "switch", "foul", "pocket:1", "foul", "switch", "undo", "undo"] },
  { id: "three-foul-with-balls-on-table", category: "foul", purpose: "third foul with balls already pocketed: used balls cleared, new rack row, pending foul kept", state: { goals: pair(100, 100) }, ops: [...pockets([2, 5, 9]), "foul", "switch", "switch", "foul", "switch", "switch", "foul", "switch", "pocket:3"] },
  { id: "foul-count-resets", category: "foul", purpose: "a pocket, a safety or an unlocked switch (miss) resets the shooter's consecutive fouls", state: { goals: pair(100, 100) }, ops: ["foul", "switch", "switch", "pocket:1", "foul", "switch", "switch", "safety", "switch", "switch", "foul", "switch", "safety", "switch", "switch", "foul"] },
  { id: "opening-break-rebreak", category: "opening-break", purpose: "opening break decision: re-break (breaker again, table cleared, phase openingBreak), then Undo restores through restore() which forces phase playing", state: { goals: pair(100, 100), usedBalls: [3, 7], scores: pair(-2, 0), fouls: pair(1, 0) }, ops: ["decide:rebreak:1", "pocket:1", "undo", "undo", "decide:accept:1", "pocket:4"] },
  { id: "opening-break-accept-table", category: "opening-break", purpose: "opening break decision: the opponent accepts the table (opponent shoots, phase playing)", state: { goals: pair(100, 100), current: 2, startingPlayer: 2 }, ops: ["decide:accept:2", "pocket:5", "switch", "undo", "undo", "decide:rebreak:2"] },
  { id: "game-end-by-points", category: "end", purpose: "race target reached, operations after the end, Undo across the end", state: { goals: pair(5, 100) }, ops: [...pockets(range(1, 5)), "pocket:6", "foul", "switch", "undo", "pocket:7"] },
  { id: "negative-score-goal", category: "end", purpose: "negative scores: a negative goal reached by pocketing", state: { scores: pair(-30, 0), goals: pair(-27, 100) }, ops: ["foul", "switch", "switch", ...pockets([1, 2, 3, 4])] },
  { id: "rerack-full-rack-edge", category: "rack", purpose: "14 used balls in the input: the 15th ball re-racks with fullRack true and no break ball", state: { usedBalls: range(1, 14), goals: pair(100, 100) }, ops: ["pocket:15", "pocket:1", "undo", "undo"] },
  { id: "rerack-break-ball", category: "rack", purpose: "13 used balls: the 14th leaves ball 14 as the break ball", state: { usedBalls: range(1, 13), goals: pair(100, 100) }, ops: ["pocket:15", "pocket:14", "undo"] },
  { id: "undo-across-rerack-and-penalty", category: "undo", purpose: "Undo 0/1/many across a re-rack and a three-foul penalty", state: { goals: pair(200, 200) }, ops: ["undo", ...pockets(range(1, 14)), "undo", "pocket:14", "foul", "switch", "switch", "foul", "switch", "switch", "foul", "undo", "undo", "undo", "undo", "pocket:1"] },
  { id: "resume-mid-match", category: "initial", purpose: "resume: rack 3, prior re-rack events, two consecutive fouls, rows, current 2", state: { current: 2, rack: 3, inning: 5, scores: pair(25, 30), rackScores: pair(0, 2), usedBalls: [6, 11], straightPoolStateV1: { consecutiveFouls: pair(0, 2), openingBreaker: null, phase: "playing", rackCycle: 3, spotEvents: [], rerackEvents: [{ rack: 1, inning: 2, player: 1, breakBall: 5, fullRack: false, run: 14, at: T }, { rack: 2, inning: 4, player: 2, breakBall: 9, fullRack: false, run: 3, at: T }], openingBreakEvents: [] }, rows: [{ rack: 3, inning: 5, label: "5", p1: [], p2: [6, 11] }], forceNewRow: false, goals: pair(100, 100) }, ops: ["foul", "switch", "pocket:1", "switch", "foul", "undo"] },
  { id: "inconsistent-lock-input", category: "type-edge", purpose: "accepted input with turnLockReasonV62 set but foulLocked false: the third-foul penalty clears the reason, a switch counts it as a locked change (no miss) (NP4 mutant N9b coverage)", state: { foulLocked: false, turnLockReasonV62: "safety", straightPoolStateV1: { consecutiveFouls: pair(2, 0), openingBreaker: null, phase: "playing", rackCycle: 1, spotEvents: [], rerackEvents: [], openingBreakEvents: [] }, goals: pair(100, 100) }, ops: ["foul", "undo", "switch", "undo", "pocket:3"] },
  { id: "restore-forces-14-1-settings", category: "type-edge", purpose: "restore() forces threeFoul true, openingBreak false, phase playing and openingBreaker null", state: { straightPoolSettingsV1: { threeFoul: false, openingBreak: true, recordMode: "simple" }, straightPoolStateV1: { consecutiveFouls: pair(2, 0), openingBreaker: 2, phase: "openingBreak", rackCycle: 1, spotEvents: [], rerackEvents: [], openingBreakEvents: [] }, goals: pair(100, 100) }, ops: ["foul", "undo"] },
  { id: "simple-recording-mode", category: "boundary", purpose: "simple recording: no pending safety, still no break prompt for 14-1", state: { recordingModeV611: "simple", goals: pair(100, 100) }, ops: ["safety", "switch", ...pockets(range(1, 14)), "foul", "undo"] },
  { id: "both-reached-latest-shot", category: "boundary", purpose: "both players at the goal at the start: the latest Shot event decides", state: { scores: pair(100, 101), goals: pair(100, 100), commonEventsV7: [evg("straightPool", 1, "Shot", "ball_pocketed", 2, { player: 2, ball: 4, points: 1 })], commonEventSequenceV7: 1, commonEventIdentitySequenceV72: 1 }, ops: ["undo"] },
  { id: "large-numbers-and-sequences", category: "type-edge", purpose: "doubles beyond 2^53, 1e21 sequences, negative sequences restored on Undo, numeric session 1e20 with a game end", state: { currentGameSessionIdV104: 1e20, scores: pair(9007199254740992, 0), goals: pair(9007199254740996, 1e300), commonEventSequenceV7: 1e21, commonEventIdentitySequenceV72: 1e21, analysisEventSequenceV60: -1, commonEventJournalSequenceV72: -1 }, ops: ["pocket:1", "pocket:2", "undo", "pocket:3", "pocket:4", "undo", "foul"] },
  { id: "long-match-undo-cap", category: "long", purpose: "330 operations (re-racks every 14 balls, switches and fouls) and 305 Undo: the 300-entry limit", state: { goals: pair(5000, 5000) }, ops: longStraightOps, capture: [1, 14, 15, 100, 299, 300, 301, 330, 331, 630, 631, 635] },
  { id: "web-only-string-fouls", category: "web-only", webOnly: true, purpose: "a string consecutive-foul count: the Web engine turns \"2\" into a third foul", state: { straightPoolStateV1: { consecutiveFouls: pair("2", 0), openingBreaker: null, phase: "playing", rackCycle: 1, spotEvents: [], rerackEvents: [], openingBreakEvents: [] } }, ops: ["foul"] },
  { id: "web-only-string-scores", category: "web-only", webOnly: true, purpose: "string scores: the Web engine concatenates", state: { scores: pair("3", 0), goals: pair("50", 120) }, ops: ["pocket:5"] },
  { id: "web-only-current-3", category: "web-only", webOnly: true, purpose: "current player 3", state: { current: 3 }, ops: ["pocket:5", "foul"] },
  { id: "web-only-object-dead-balls", category: "web-only", webOnly: true, purpose: "deadBallsV1 with two equal-looking objects (kept apart by the JS Set)", state: { deadBallsV1: [{ ball: 2 }, { ball: 2 }] }, ops: ["pocket:1", "undo"] },
  { id: "web-only-null-session", category: "web-only", webOnly: true, clearGlobalSession: true, purpose: "null session ID: the Web record save assigns a random UUID at the game end (recorded as <uuid>)", state: { currentGameSessionIdV104: null, goals: pair(2, 120) }, ops: ["pocket:5", "pocket:6", "undo", "pocket:6"] }
];

/* ---------- 9-Ball / 10-Ball (NP5) ----------
 * break:<balls separated by .>|scratch|prefoul|illegal|noin|pushout  sets the break-screen selection, then saveBreakResultV61()
 * openBreak:<player>:<rack>                                          showBreakResultPromptV61(player, rack)
 * pushctx:on       synthetic live context: the 9/10-Ball setting pushOut becomes true (the shipped app fixes it to false)
 * confirmPush:<balls>|scratch / decidePush:<return|play> / openPush  the real push-out functions
 * Every 9/10-Ball scenario waits 0 ms after each operation (the Web engine re-enables the break save and opens the
 * push-out input with setTimeout 0), as a user would before the next tap. */
const rackState = (gameType, over = {}) => gameType === "tenBall"
  ? { tenBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [], spotEvents: [], ...over } }
  : { nineBallStateV1: { consecutiveFouls: pair(0, 0), ballInHandFor: null, initialBreaker: 1, rackResults: [], ...over } };
const longRack = [...Array.from({ length: 330 }, (_, i) => (i % 2 === 0 ? "safety" : "switch")), ...repeat(305, "undo")];
const rackCommon = (g, last) => {
  const others = range(1, last - 1);
  return [
    { id: "three-foul-loss", category: "foul", purpose: "third consecutive foul loses the rack (threeFoulLoss), counts reset, next-rack prompt for the winner", state: { goals: pair(5, 5) }, ops: ["foul", "switch", "switch", "foul", "switch", "switch", "foul", "undo", "safety"] },
    { id: "ball-in-hand-and-resets", category: "foul", purpose: "a foul gives ball in hand; the opponent's pocket, safety or an unlocked switch clears it and resets counts", state: { goals: pair(5, 5) }, ops: ["foul", "switch", "pocket:2", "switch", "foul", "switch", "safety", "switch", "foul", "switch", "switch"] },
    { id: "game-end-by-racks", category: "end", purpose: "the rack win that reaches the race target ends the game (no next-rack prompt), operations after the end, Undo across the end", state: { goals: pair(1, 5) }, ops: [`pocket:${last}`, "pocket:1", "switch", "undo", `pocket:${last}`] },
    { id: "break-first-legal-then-next-rack", category: "break", purpose: "first break (prompt opened at the match start) with balls, run to the rack win, next-rack break (rack start + break), Undo reopens the break screen, second Undo returns to the finished rack", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:3.5", ...pockets(others.filter(b => b !== 3 && b !== 5)), `pocket:${last}`, "break:2", "undo", "undo", "break:", "switch"] },
    { id: "break-dry", category: "break", purpose: "dry break: a miss, the turn passes to the opponent (rack-game branch)", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:", "pocket:4", "switch", "undo", "undo"] },
    { id: "break-scratch-and-counts", category: "break", purpose: "scratch on the break: foul, consecutive count from the break, ball in hand, opponent to shoot; two more fouls lose the rack", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:4|scratch", "switch", "foul", "switch", "switch", "foul", "undo", "undo"] },
    { id: "break-winning-ball-legal", category: "break", purpose: `the ${last} on a legal break wins the rack (legalBreak${last === 10 ? "Ten" : "Nine"})`, state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", `break:${last}.4`, "undo", `break:${last}.4|illegal`] },
    { id: "break-pre-foul", category: "break", purpose: "pre-break foul: no balls, the turn and the next break pass to the opponent, break counts move, the prompt reopens for the opponent; Undo reopens the first screen", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:|prefoul", "break:6", "undo", "undo", "break:|noin"] },
    { id: "push-out-normal-path-disabled", category: "push-out", purpose: "normal path: with the shipped pushOut:false a requested push-out is ignored (no window) and confirm only clears", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:4|pushout", "openPush", "confirmPush:2", "pocket:1"] },
    { id: "push-out-context-play-return", category: "push-out", purpose: "synthetic context: push-out window after a legal break, confirm without scratch (decision stage), chooser plays; Undo turns the context off (restore), return is still decided", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "pushctx:on", "break:4|pushout", "confirmPush:2", "decidePush:play", "undo", "decidePush:return", "pocket:1"] },
    { id: "push-out-context-scratch-three-foul", category: "push-out", purpose: "synthetic context: two earlier fouls, a scratched push-out is the third foul and loses the rack", state: { goals: pair(5, 5), ...rackState(g, { consecutiveFouls: pair(2, 0) }) }, ops: ["openBreak:1:1", "pushctx:on", "break:3|pushout", "confirmPush:|scratch", "undo"] },
    { id: "push-out-context-scratch-turn-passes", category: "push-out", purpose: "synthetic context: a scratched push-out without three fouls passes the turn with ball in hand", state: { goals: pair(5, 5) }, ops: ["openBreak:2:1", "pushctx:on", "break:3|pushout", `confirmPush:${last}.6|scratch`, "pocket:1"] },
    { id: "push-out-context-dry-break-waiting", category: "push-out", purpose: "synthetic context: a dry push-out break waits for the turn change, then the opponent may push out", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "pushctx:on", "break:|pushout", `confirmPush:5.${last}`, "decidePush:return", "switch"] },
    { id: "push-out-context-fouled-break-request", category: "push-out", purpose: "synthetic context: an illegal or scratched break that also requests push-out gets no push-out (request limited to legal breaks) (NP5 mutant P7 coverage)", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "pushctx:on", "break:3|illegal|pushout", "undo", "pushctx:on", "break:3|scratch|pushout"] },
    { id: "break-dry-undo-no-in", category: "break", purpose: "Undo of a dry break saved without no-in: the reopened screen recomputes no-in as true (NP5 mutant P10 coverage)", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "break:", "undo", "break:2"] },
    { id: "push-out-context-window-cleared", category: "push-out", purpose: "synthetic context: a pocket, a safety or a miss clears an available window (before the Undo entry)", state: { goals: pair(5, 5) }, ops: ["openBreak:1:1", "pushctx:on", "break:4|pushout", "pocket:1", "undo", "pushctx:on", "safety", "undo", "pushctx:on", "switch"] },
    { id: "undo-zero-one-multiple", category: "undo", purpose: "Undo 0/1/many with rack wins and fouls", state: { goals: pair(5, 5) }, ops: ["undo", "pocket:1", "undo", "undo", "foul", "switch", "pocket:2", "undo", "undo", "undo", `pocket:${last}`] },
    { id: "simple-recording-mode", category: "boundary", purpose: "simple recording: no pending safety, no break screen at the rack end and openBreak does nothing", state: { recordingModeV611: "simple", goals: pair(5, 5) }, ops: ["openBreak:1:1", "safety", "switch", `pocket:${last}`, "undo"] },
    { id: "initial-rack-ended", category: "initial", purpose: "resume at a finished rack: the first render opens the next-rack break screen", state: { usedBalls: [...others, last], rackEnded: true, nextBreakPlayer: 2, scores: pair(1, 2), goals: pair(5, 5) }, ops: ["pocket:1", "break:1.2", "undo"] },
    { id: "restore-forces-settings", category: "type-edge", purpose: "restore() forces threeFoul true and pushOut false", state: { [g === "tenBall" ? "tenBallSettingsV1" : "nineBallSettingsV1"]: { breakRule: "loser", threeFoul: false, pushOut: true, illegalBreak: false, recordMode: "simple", breakBox: true }, ...rackState(g, { consecutiveFouls: pair(2, 0) }), goals: pair(5, 5) }, ops: ["foul", "undo", "openBreak:1:1", "break:2|pushout"] },
    { id: "large-numbers-and-sequences", category: "type-edge", purpose: "doubles beyond 2^53, 1e21 sequences, negative sequences restored on Undo, numeric session 1e20 with a game end", state: { currentGameSessionIdV104: 1e20, scores: pair(9007199254740992, 0), goals: pair(9007199254740993, 1e300), commonEventSequenceV7: 1e21, commonEventIdentitySequenceV72: 1e21, analysisEventSequenceV60: -1, commonEventJournalSequenceV72: -1 }, ops: ["pocket:1", "undo", `pocket:${last}`, "undo", "foul"] },
    { id: "long-match-undo-cap", category: "long", purpose: "330 operations (safety / switch) and 305 Undo: the 300-entry limit", state: { goals: pair(5, 5) }, ops: longRack, capture: [1, 100, 299, 300, 301, 330, 331, 630, 631, 635] },
    { id: "web-only-string-fouls", category: "web-only", webOnly: true, purpose: "a string consecutive-foul count", state: rackState(g, { consecutiveFouls: pair("2", 0) }), ops: ["foul"] },
    { id: "web-only-string-scores", category: "web-only", webOnly: true, purpose: "string scores: the Web engine concatenates", state: { scores: pair("3", 0), goals: pair("5", 5) }, ops: [`pocket:${last}`] },
    { id: "web-only-current-3", category: "web-only", webOnly: true, purpose: "current player 3", state: { current: 3 }, ops: ["pocket:1", "foul"] },
    { id: "web-only-object-dead-balls", category: "web-only", webOnly: true, purpose: "deadBallsV1 with two equal-looking objects (kept apart by the JS Set)", state: { deadBallsV1: [{ ball: 2 }, { ball: 2 }] }, ops: ["pocket:1", "undo"] },
    { id: "web-only-null-session", category: "web-only", webOnly: true, clearGlobalSession: true, purpose: "null session ID: the Web record save assigns a random UUID at the game end (recorded as <uuid>)", state: { currentGameSessionIdV104: null, goals: pair(1, 5) }, ops: [`pocket:${last}`, "undo", `pocket:${last}`] }
  ].map(s => ({ ...s, yieldBetweenOps: true }));
};
const NINE = [
  { id: "normal-rack-win-on-nine", category: "normal", purpose: "balls score nothing, the run counts balls, the 9 wins the rack (score +1, rackScores 1, next breaker, rack result, next-rack prompt), Undo reopens the rack", state: { goals: pair(5, 5) }, ops: [...pockets([1, 2, 3]), "switch", ...pockets([4, 5, 6, 7, 8]), "pocket:9", "pocket:1", "undo", "pocket:9"], yieldBetweenOps: true },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle 9-Ball scenario (persistRestore excluded)", state: { goals: pair(3, 3) }, ops: ["pocket:1", "safety", "switch", "foul", "switch", "pocket:9", "undo"], yieldBetweenOps: true },
  ...rackCommon("nineBall", 9)
];
const TEN = [
  { id: "normal-rack-win-legal-ten", category: "normal", purpose: "the 10 wins the rack only as the last ball (all ten down)", state: { goals: pair(5, 5) }, ops: [...pockets([1, 2, 3, 4]), "switch", ...pockets([5, 6, 7, 8, 9]), "pocket:10", "undo", "pocket:10"], yieldBetweenOps: true },
  { id: "early-ten-spot", category: "normal", purpose: "an early 10 is spotted (SpotBall, spotEvents) and the shooter continues; the last 10 wins", state: { goals: pair(5, 5) }, ops: ["pocket:10", ...pockets(range(1, 9)), "pocket:10", "undo", "undo"], yieldBetweenOps: true },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle 10-Ball scenario (persistRestore excluded)", state: { goals: pair(3, 3) }, ops: ["pocket:10", "pocket:1", "foul", "switch", "undo"], yieldBetweenOps: true },
  { id: "early-ten-with-nine-left", category: "normal", purpose: "1-8 down, the 10 with the 9 still on the table is early (9 used balls): spotted, not a rack win (NP5 mutant P1 coverage)", state: { goals: pair(5, 5) }, ops: [...pockets(range(1, 8)), "pocket:10", "pocket:9", "pocket:10", "undo", "undo"], yieldBetweenOps: true },
  ...rackCommon("tenBall", 10)
];

/* ---------- JPA 9-Ball (NP6) ---------- (jpaDead = markLastJPA9BallDeadV1) */
const longJpa = [...Array.from({ length: 330 }, (_, i) => (i % 2 === 0 ? "safety" : "switch")), ...repeat(305, "undo")];
const JPA = [
  { id: "normal-points-nine-ends-rack", category: "normal", purpose: "1 point per ball, the 9 scores 2 and ends the rack (next breaker = the 9 shooter, next-rack screen)", state: { goals: pair(38, 38) }, ops: [...pockets([1, 2, 3]), "switch", ...pockets([4, 5]), "pocket:9", "pocket:6", "undo", "pocket:9"] },
  { id: "d3-golden-replica", category: "golden-crosscheck", purpose: "same operations and goals as the D3 web-oracle JPA scenario (persistRestore excluded)", state: { goals: pair(38, 38) }, ops: ["pocket:1", "jpaDead", "pocket:9", "undo", "safety", "switch"] },
  { id: "dead-ball-rewinds", category: "dead", purpose: "dead: score, rack score, run and high run go back, the log item and the Shot / analysis events are rewritten, DeadBall event", state: { goals: pair(38, 38) }, ops: ["pocket:3", "pocket:5", "jpaDead", "pocket:7", "jpaDead", "undo", "undo", "jpaDead"] },
  { id: "dead-ball-refusals", category: "dead", purpose: "dead is refused twice in a row, for the 9, after a turn change, and for an already dead ball", state: { goals: pair(38, 38) }, ops: ["pocket:2", "jpaDead", "jpaDead", "pocket:9", "jpaDead", "undo", "pocket:4", "switch", "jpaDead", "pocket:6", "jpaDead"] },
  { id: "fouls-and-safety", category: "foul", purpose: "JPA fouls only lock the turn (no consecutive count), pending safety / foul resolution", state: { goals: pair(38, 38) }, ops: ["foul", "switch", "safety", "switch", "foul", "switch", "pocket:1", "foul", "switch", "switch"] },
  { id: "break-legal-scores-then-next-rack-same-breaker", category: "break", purpose: "break balls score (9 = 2) and stay down; the 9 on a legal break ends the rack; next rack by the same player continues the run (break run-out)", state: { goals: pair(38, 38) }, ops: ["openBreak:1:1", "break:2.4", ...pockets([1, 3, 5, 6, 7, 8]), "pocket:9", "break:9.3", "break:1", "undo", "undo"] },
  { id: "break-next-rack-other-breaker", category: "break", purpose: "next-rack screen with the breaker changed to the other player (selectBreakPlayerV1): the 9 shooter's run ends and the inning advances; Undo reopens the screen, second Undo returns to the finished rack", state: { goals: pair(38, 38) }, ops: ["openBreak:1:1", "break:1", "switch", ...pockets([2, 3, 4, 5, 6, 7, 8, 9]), "selectBreaker:1", "break:5", "undo", "undo", "break:6"] },
  { id: "dead-after-safety-or-foul", category: "dead", purpose: "dead is still allowed after a safety or a foul of the same player before the turn change (markLastJPA9BallDeadV1 does not check foulLocked)", state: { goals: pair(38, 38) }, ops: ["pocket:3", "safety", "jpaDead", "switch", "pocket:5", "foul", "jpaDead", "undo", "undo", "switch"] },
  { id: "break-foul-dead-balls", category: "break", purpose: "scratch on the break: pocketed balls 1-8 are dead (down, no score), the 9 stays on the table, the opponent shoots", state: { goals: pair(38, 38) }, ops: ["openBreak:1:1", "break:3.9|scratch", "pocket:1", "undo", "undo", "break:|prefoul", "break:4"] },
  { id: "break-dry-and-illegal-flag", category: "break", purpose: "dry break passes the turn; the illegal flag is ignored for JPA (rule illegalBreakEnabled false)", state: { goals: pair(38, 38) }, ops: ["openBreak:2:1", "break:", "undo", "break:6|illegal", "pocket:1"] },
  { id: "game-end-by-points", category: "end", purpose: "race target reached (the 9 counts 2), operations after the end, Undo across the end", state: { goals: pair(4, 38) }, ops: ["pocket:1", "pocket:9", "pocket:2", "switch", "undo", "pocket:9"] },
  { id: "undo-zero-one-multiple", category: "undo", purpose: "Undo 0/1/many with dead balls and rack end", state: { goals: pair(38, 38) }, ops: ["undo", "pocket:1", "undo", "undo", "pocket:2", "jpaDead", "pocket:9", "undo", "undo", "undo", "pocket:9"] },
  { id: "simple-recording-mode", category: "boundary", purpose: "simple recording: no pending safety, no break screen at the rack end", state: { recordingModeV611: "simple", goals: pair(38, 38) }, ops: ["safety", "switch", "pocket:9", "openBreak:1:2", "undo"] },
  { id: "initial-rack-ended", category: "initial", purpose: "resume at a finished rack: the first render opens the next-rack break screen", state: { usedBalls: range(1, 9), rackEnded: true, nextBreakPlayer: 2, scores: pair(4, 6), rackScores: pair(4, 6), goals: pair(38, 38) }, ops: ["pocket:1", "break:2", "undo"] },
  { id: "initial-last-pocket-resume", category: "initial", purpose: "resume with a last-pocket record and dead balls in the input", state: { usedBalls: [4, 7], deadBallsV1: [7], scores: pair(1, 0), rackScores: pair(1, 0), currentRun: pair(1, 0), maxRun: pair(1, 0), rows: [{ rack: 1, inning: 1, label: "1", p1: [{ type: "jpa_dead", ball: 7 }, 4], p2: [] }], forceNewRow: false, jpaLastPocketV1: { ball: 4, player: 1, rack: 1, inning: 1, rowIndex: 0, itemIndex: 1, side: "p1", dead: false, before: { score: 0, rackScore: 0, run: 0, maxRun: 0 } }, jpaDeadEventsV1: [{ player: 1, ball: 7, rack: 1, inning: 1, points: 0, at: T }], goals: pair(38, 38) }, ops: ["jpaDead", "undo", "pocket:5", "jpaDead"] },
  { id: "large-numbers-and-sequences", category: "type-edge", purpose: "doubles beyond 2^53, 1e21 sequences, negative sequences restored on Undo, numeric session 1e20 with a game end", state: { currentGameSessionIdV104: 1e20, scores: pair(9007199254740992, 0), goals: pair(9007199254740996, 1e300), commonEventSequenceV7: 1e21, commonEventIdentitySequenceV72: 1e21, analysisEventSequenceV60: -1, commonEventJournalSequenceV72: -1 }, ops: ["pocket:1", "jpaDead", "undo", "undo", "pocket:9", "undo", "pocket:2", "pocket:9"] },
  { id: "long-match-undo-cap", category: "long", purpose: "330 operations (safety / switch) and 305 Undo: the 300-entry limit", state: { goals: pair(38, 38) }, ops: longJpa, capture: [1, 100, 299, 300, 301, 330, 331, 630, 631, 635] },
  { id: "web-only-string-scores", category: "web-only", webOnly: true, purpose: "string scores: the Web engine concatenates", state: { scores: pair("3", 0), goals: pair("5", 38) }, ops: ["pocket:9"] },
  { id: "web-only-current-3", category: "web-only", webOnly: true, purpose: "current player 3", state: { current: 3 }, ops: ["pocket:1", "jpaDead"] },
  { id: "web-only-string-dead-ball", category: "web-only", webOnly: true, purpose: "a string in deadBallsV1 (never matches the numeric ball)", state: { deadBallsV1: ["2"] }, ops: ["pocket:2", "jpaDead"] },
  { id: "web-only-object-dead-balls", category: "web-only", webOnly: true, purpose: "deadBallsV1 with two equal-looking objects (kept apart by the JS Set)", state: { deadBallsV1: [{ ball: 2 }, { ball: 2 }] }, ops: ["pocket:1", "undo"] },
  { id: "web-only-null-session", category: "web-only", webOnly: true, clearGlobalSession: true, purpose: "null session ID: the Web record save assigns a random UUID at the game end (recorded as <uuid>)", state: { currentGameSessionIdV104: null, goals: pair(2, 38) }, ops: ["pocket:9", "undo", "pocket:9"] },
  { id: "web-only-next-break-player-0", category: "web-only", webOnly: true, purpose: "finished rack with nextBreakPlayer 0: the next rack ends the run of player key \"0\" (currentRun gains a \"0\" key) (Codex NP6 boundary)", state: { rackEnded: true, nextBreakPlayer: 0, usedBalls: [9], goals: pair(30, 30) }, ops: ["break:1", "undo", "undo"] },
  { id: "web-only-next-break-player-1-5", category: "web-only", webOnly: true, purpose: "finished rack with nextBreakPlayer 1.5: currentRun gains a \"1.5\" key (Codex NP6 boundary)", state: { rackEnded: true, nextBreakPlayer: 1.5, usedBalls: [9], goals: pair(30, 30) }, ops: ["break:1", "undo", "undo"] },
  /* Appended for the NP6 mutants that survived the first fixture (accepted inputs, recorded from the real Web engine). */
  { id: "dead-refused-for-nine-record", category: "dead", purpose: "a last-pocket record for the 9 with the rack still open: the Web engine refuses dead for the 9 (NP6 mutant J4 coverage)", state: { usedBalls: [9], scores: pair(2, 0), rackScores: pair(2, 0), currentRun: pair(2, 0), maxRun: pair(2, 0), rows: [{ rack: 1, inning: 1, label: "1", p1: [9], p2: [] }], forceNewRow: false, jpaLastPocketV1: { ball: 9, player: 1, rack: 1, inning: 1, rowIndex: 0, itemIndex: 0, side: "p1", dead: false, before: { score: 0, rackScore: 0, run: 0, maxRun: 0 } }, goals: pair(38, 38) }, ops: ["jpaDead", "pocket:1", "jpaDead"] },
  { id: "dead-refused-for-other-inning-record", category: "dead", purpose: "a last-pocket record from another inning (player, rack and used ball match): the Web engine refuses dead (NP6 mutant J7 coverage)", state: { usedBalls: [4], scores: pair(1, 0), rackScores: pair(1, 0), currentRun: pair(1, 0), maxRun: pair(1, 0), rows: [{ rack: 1, inning: 1, label: "1", p1: [4], p2: [] }], forceNewRow: false, jpaLastPocketV1: { ball: 4, player: 1, rack: 1, inning: 2, rowIndex: 0, itemIndex: 0, side: "p1", dead: false, before: { score: 0, rackScore: 0, run: 0, maxRun: 0 } }, goals: pair(38, 38) }, ops: ["jpaDead", "pocket:5", "jpaDead"] },
  { id: "run-out-refused-opponent-acted", category: "break", purpose: "rack log with player 1's break and a pocket by player 2 but no turn change, rack finished by player 1: the next rack gives no break run-out (NP6 mutant J11 coverage)", state: { usedBalls: range(1, 9), rackEnded: true, nextBreakPlayer: 1, scores: pair(6, 1), rackScores: pair(6, 1), analysisEventsV60: [{ id: "e1", sequence: 1, type: "break_result", occurredAt: T, rack: 1, inning: 1, player: 1, breakPlayer: 1, result: "scored", scratch: false, breakFoul: false, illegalBreak: false, breakFailed: false }, { id: "e2", sequence: 2, type: "ball_pocketed", occurredAt: T, rack: 1, inning: 1, player: 2, ball: 5, points: 1 }], analysisEventSequenceV60: 2, goals: pair(38, 38) }, ops: ["break:2", "undo", "undo"] }
].map(s => ({ ...s, yieldBetweenOps: true }));

const DISCIPLINES = { jpa9Ball: { gameType: "jpa9Ball", scenarios: JPA }, rotation: { gameType: "rotation", scenarios: ROTATION }, straightPool: { gameType: "straightPool", scenarios: STRAIGHT }, nineBall: { gameType: "nineBall", scenarios: NINE }, tenBall: { gameType: "tenBall", scenarios: TEN } };
if (!DISCIPLINES[discipline]) { console.error("--discipline must be one of " + Object.keys(DISCIPLINES).join(", ")); process.exit(2); }
const { gameType, scenarios: SCENARIOS } = DISCIPLINES[discipline];
const committed = path.join(root, `tests/fixtures/polyscias-swiftui/pool-${discipline}-parity.json`);
const outFlag = process.argv.indexOf("--out");
const output = outFlag > 0 && process.argv[outFlag + 1] ? path.resolve(process.argv[outFlag + 1]) : committed;
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT || "../tests/browser/p2-browser-kit.mjs");

const scenarioProgram = spec => `(async()=>{
  const spec=${JSON.stringify(spec)};
  const history=()=>{try{return readMatchRecords().length}catch(_){return -1}};
  const overlay=()=>{const o=el("breakResultOverlayV61");return Boolean(o)&&!o.classList.contains("hidden")&&!o.classList.contains("is-closing-v2")};
  const web=()=>({historyRecordCount:history(),inProgressKeyPresent:localStorage.getItem(inProgressMatchStorageKeyV1())!==null,proGameMode:app.classList.contains("pro-game-mode"),breakPromptOpen:overlay()});
  const point=(step,index)=>({step,index,state:snapshot(),undoDepth:undoHistory.length,web:web()});
  app.classList.remove("pro-game-mode");
  if(spec.clearGlobalSession)currentGameSessionIdV104=null;
  const b=snapshot();Object.assign(b,spec.input);
  restore(b);undoHistory=[];
  const restored=snapshot();
  updateGame();
  const trace=[point("initial",0)];
  const capture=spec.capture?new Set(spec.capture):null;
  const balls=text=>String(text||"").split("|")[0].split(".").filter(Boolean).map(Number);
  const flag=(text,name)=>String(text||"").split("|").slice(1).includes(name);
  for(let i=0;i<spec.ops.length;i++){
    const op=spec.ops[i];
    const [kind,arg]=op.split(":");
    const rest=op.slice(kind.length+1);
    if(kind==="pocket")pocketBall(Number(arg));else if(kind==="switch")switchPlayer();else if(kind==="safety")safetyEvent();else if(kind==="foul")foulEvent();else if(kind==="undo")undo();
    else if(kind==="jpaDead"){markLastJPA9BallDeadV1();}
    else if(kind==="selectBreaker"){selectBreakPlayerV1(Number(arg));}
    else if(kind==="decide"){const breaker=Number(op.split(":")[2]);openStraightBreakDecisionV1(breaker);decideStraightBreakV1(arg);}
    else if(kind==="openBreak"){showBreakResultPromptV61(Number(op.split(":")[1]),Number(op.split(":")[2]));}
    else if(kind==="break"){pendingBreakBallsV696=new Set(balls(rest));pendingBreakScratchV696=flag(rest,"scratch");pendingBreakPreFoulV1=flag(rest,"prefoul");pendingBreakIllegalV696=flag(rest,"illegal");pendingBreakNoInV702=flag(rest,"noin");pendingBreakPushOutV695=flag(rest,"pushout");saveBreakResultV61();}
    else if(kind==="pushctx"){if(isTenBallV1())tenBallSettingsV1={...tenBallSettingsV1,pushOut:true};else nineBallSettingsV1={...nineBallSettingsV1,pushOut:true};}
    else if(kind==="openPush"){openPushOutV730();}
    else if(kind==="confirmPush"){pushOutInputBallsV730=new Set(balls(rest));pushOutInputScratchV730=flag(rest,"scratch");confirmPushOutV730();}
    else if(kind==="decidePush"){decidePushOutV730(arg);}
    else throw new Error("unknown op "+op);
    if(spec.yieldBetweenOps)await new Promise(r=>setTimeout(r,0));
    const index=i+1;
    if(!capture||capture.has(index)||index===spec.ops.length)trace.push(point(String(index)+":"+op,index));
  }
  return {restored,trace,frozenNow:new Date().toISOString(),maxUndoDepth:MAX_UNDO_DEPTH_V111};
})()`;

const app = await startApp({ mode: "free", seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 300000 });
const results = [];
let frozenNow = null, maxUndoDepth = null;
try {
  for (const scenario of SCENARIOS) {
    const input = { ...base(scenario.id, gameType), ...(scenario.state || {}) };
    const value = await app.evalJs(scenarioProgram({ input, ops: scenario.ops, capture: scenario.capture || null, clearGlobalSession: Boolean(scenario.clearGlobalSession), yieldBetweenOps: Boolean(scenario.yieldBetweenOps) }));
    frozenNow = value.frozenNow; maxUndoDepth = value.maxUndoDepth;
    /* Web-only evidence may contain random UUIDs from the Web record save; they are replaced. Parity scenarios are recorded verbatim. */
    if (scenario.webOnly) for (const key of ["restored", "trace"]) value[key] = JSON.parse(JSON.stringify(value[key]).replace(/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/g, "<uuid>"));
    results.push({ id: scenario.id, category: scenario.category, purpose: scenario.purpose, webOnly: Boolean(scenario.webOnly), ops: scenario.ops, ...(scenario.yieldBetweenOps ? { yieldBetweenOps: true } : {}),
      captured: scenario.capture ? "checkpoints" : "every operation", input, restored: value.restored, trace: value.trace });
  }
} finally {
  await app.close();
}

const functions = [...COMMON_FUNCTIONS, ...(DISCIPLINE_FUNCTIONS[discipline] || [])];
const fixture = {
  schemaVersion: 1,
  discipline,
  oracle: {
    kind: "shipped Build 99 Web engine in an isolated headless shell (temporary profile, deleted on close)",
    indexSha256: sha(html), rulesSha256: sha(rulesText()), functions: Object.fromEntries(functions.map(name => [name, sha(fnText(name))])),
    browser: app.version, frozenNow, maxUndoDepth, inProgressSave: "not triggered (pro-game-mode absent)", owner: "Web", swiftWritesProductStorage: false,
    webOnlyNormalization: "UUID strings in web-only scenarios are replaced by <uuid>; parity scenarios are recorded verbatim"
  },
  scenarios: results
};
const text = JSON.stringify(fixture, null, 1) + "\n";
if (process.argv.includes("--check")) {
  const current = fs.readFileSync(committed, "utf8");
  if (current !== text) { console.error("fixture drift"); process.exit(1); }
  console.log("fixture up to date:", discipline, results.length, "scenarios");
} else {
  fs.mkdirSync(path.dirname(output), { recursive: true });
  fs.writeFileSync(output, text);
  console.log(JSON.stringify({ output, discipline, scenarios: results.length, tracePoints: results.reduce((n, s) => n + s.trace.length, 0), indexSha256: fixture.oracle.indexSha256, browser: app.version, frozenNow, maxUndoDepth, bytes: text.length }));
}
