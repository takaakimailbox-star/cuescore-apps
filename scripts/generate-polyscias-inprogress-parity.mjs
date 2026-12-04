/* Polyscias native parity: expected results of the SHIPPED Build 99 in-progress reader for synthetic values.
 * readInProgressMatchV1() and peekInProgressMatchV1() are extracted read-only from index.html and run in a VM with a fake
 * localStorage; the fixture records what each returns and whether the reader removed the value. Nothing here changes a
 * production source. Output: tests/fixtures/polyscias-swiftui/in-progress-snapshot-parity.json
 * Usage: node scripts/generate-polyscias-inprogress-parity.mjs [--check] */
import fs from "node:fs";
import crypto from "node:crypto";
import vm from "node:vm";

const root = new URL("../", import.meta.url);
const html = fs.readFileSync(new URL("index.html", root), "utf8");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const fn = name => {
  const start = html.indexOf(`  function ${name}() {`);
  if (start < 0) throw new Error("function not found: " + name);
  const end = html.indexOf("\n  }\n", start);
  return html.slice(start, end + 4);
};
const reader = fn("readInProgressMatchV1"), peek = fn("peekInProgressMatchV1");
const KEY = "cueScore.inProgressMatch.v1";

function run(raw) {
  const map = new Map();
  if (raw !== null) map.set(KEY, raw);
  const removed = [];
  const ctx = vm.createContext({
    console: { error() {} }, JSON, Number,
    localStorage: { getItem: k => (map.has(k) ? map.get(k) : null), removeItem: k => { removed.push(k); map.delete(k); } },
    IN_PROGRESS_MATCH_SCHEMA_V1: 1,
    ROTATION_GAME_TYPE: "rotation", NINE_BALL_GAME_TYPE: "nineBall", TEN_BALL_GAME_TYPE: "tenBall",
    STRAIGHT_POOL_GAME_TYPE: "straightPool", JPA9_GAME_TYPE: "jpa9Ball", THREE_CUSHION_GAME_TYPE: "threeCushion"
  });
  vm.runInContext(`function inProgressMatchStorageKeyV1() { return ${JSON.stringify(KEY)}; }\n${reader}\n${peek}`, ctx);
  const peekValue = vm.runInContext("peekInProgressMatchV1()", ctx);
  const readValue = vm.runInContext("readInProgressMatchV1()", ctx);
  const session = readValue?.state?.currentGameSessionIdV104;
  return {
    read: { accepted: readValue !== null, removedByWeb: removed.length > 0,
      discipline: readValue ? readValue.state.activeGameTypeV1 : null,
      sessionId: readValue && (typeof session === "string" || typeof session === "number") ? String(session) : null,
      savedAt: readValue && typeof readValue.savedAt === "string" ? readValue.savedAt : null },
    peek: { accepted: peekValue !== null }
  };
}

const state = over => ({ currentGameSessionIdV104: "s-1", activeGameTypeV1: "nineBall", gameEnded: false, currentGameRecordSaved: false, scores: { 1: 3, 2: 3 }, ...over });
const payload = (over = {}, stateOver = {}) => JSON.stringify({ schemaVersion: 1, savedAt: "2026-11-19T09:30:00.000Z", revision: 8, writerId: "w1", sessionId: "s-1", eventCount: 8, state: state(stateOver), undoHistory: [], ...over });
const raw = text => text;
const cases = [
  ["absent", null], ["empty string", raw("")],
  ["valid with wrapper (Gate B form)", payload()],
  ["valid legacy (no wrapper fields)", JSON.stringify({ schemaVersion: 1, savedAt: "2026-11-18T01:02:03.000Z", state: state({}), undoHistory: [] })],
  ...["rotation", "nineBall", "tenBall", "straightPool", "jpa9Ball", "threeCushion"].map(d => [`discipline ${d}`, payload({}, { activeGameTypeV1: d })]),
  ["discipline unknown", payload({}, { activeGameTypeV1: "snooker" })],
  ["discipline missing", JSON.stringify({ schemaVersion: 1, state: { currentGameSessionIdV104: "s-1" } })],
  ["discipline as number", payload({}, { activeGameTypeV1: 1 })],
  ["schema string 1", payload({ schemaVersion: "1" })], ["schema string padded", payload({ schemaVersion: " 1 \n" })],
  ["schema string 1.0", payload({ schemaVersion: "1.0" })], ["schema string 0x1", payload({ schemaVersion: "0x1" })],
  ["schema string 1e0", payload({ schemaVersion: "1e0" })], ["schema true", payload({ schemaVersion: true })],
  ["schema [1]", payload({ schemaVersion: [1] })], ["schema [\"1\"]", payload({ schemaVersion: ["1"] })],
  ["schema 2", payload({ schemaVersion: 2 })], ["schema 0", payload({ schemaVersion: 0 })], ["schema null", payload({ schemaVersion: null })],
  ["schema missing", JSON.stringify({ state: state({}) })], ["schema []", payload({ schemaVersion: [] })], ["schema abc", payload({ schemaVersion: "abc" })],
  ["schema false", payload({ schemaVersion: false })], ["schema object", payload({ schemaVersion: { v: 1 } })], ["schema 1.5", payload({ schemaVersion: 1.5 })],
  ["state missing", JSON.stringify({ schemaVersion: 1 })], ["state null", payload({ state: null })], ["state array", payload({ state: [1, 2] })],
  ["state string", payload({ state: "x" })],
  ["session empty string", payload({}, { currentGameSessionIdV104: "" })], ["session 0", payload({}, { currentGameSessionIdV104: 0 })],
  ["session number 7", payload({}, { currentGameSessionIdV104: 7 })], ["session true", payload({}, { currentGameSessionIdV104: true })],
  ["session object", payload({}, { currentGameSessionIdV104: { a: 1 } })], ["session null", payload({}, { currentGameSessionIdV104: null })],
  // Numeric session IDs written as JSON literals (Codex review 2026-11-20: 1e20 trapped the first Swift candidate). Each literal is
  // parsed by JSON.parse here and by JSONSerialization in Swift; String(number) must agree (rounding to the same double included).
  ...["100000000000000000000", "99999999999999999999", "9223372036854775807", "9223372036854775808", "18446744073709551615",
      "18446744073709551616", "9007199254740993", "9007199254740992", "1e20", "1e21", "123456789012345678901", "12345678901234567890123",
      "1.5", "0.1", "123.456", "0.000001", "1e-7", "2.5e-7", "-5", "-100000000000000000000", "1e300", "5e-324"]
    .map(literal => [`session number literal ${literal}`, `{"schemaVersion":1,"savedAt":"2026-11-19T09:30:00.000Z","state":{"currentGameSessionIdV104":${literal},"activeGameTypeV1":"nineBall","gameEnded":false,"currentGameRecordSaved":false}}`]),
  ["gameEnded true", payload({}, { gameEnded: true })], ["gameEnded 1", payload({}, { gameEnded: 1 })], ["gameEnded string", payload({}, { gameEnded: "no" })],
  ["gameEnded 0", payload({}, { gameEnded: 0 })], ["gameEnded empty string", payload({}, { gameEnded: "" })],
  ["record saved true", payload({}, { currentGameRecordSaved: true })], ["record saved []", payload({}, { currentGameRecordSaved: [] })],
  ["savedAt missing", JSON.stringify({ schemaVersion: 1, state: state({}) })], ["savedAt number", payload({ savedAt: 1763544600000 })],
  ["damaged json", raw("{")], ["json null", raw("null")], ["json number", raw("1")], ["json string", raw("\"x\"")], ["json array", raw("[1]")],
  ["whitespace only", raw("   ")], ["unknown schema 2 with valid state", payload({ schemaVersion: 2 }, { activeGameTypeV1: "rotation" })]
].map(([name, value]) => ({ name, raw: value, ...run(value) }));

const out = {
  generatedFrom: { indexSha256: sha(html), readInProgressMatchV1Sha256: sha(reader), peekInProgressMatchV1Sha256: sha(peek), key: KEY },
  note: "Expected results of the shipped Build 99 reader. removedByWeb records the Web side effect; the Swift port never removes.",
  cases: out_cases()
};
function out_cases() { return cases; }
const target = new URL("tests/fixtures/polyscias-swiftui/in-progress-snapshot-parity.json", root);
const text = JSON.stringify(out, null, 1) + "\n";
if (process.argv.includes("--check")) {
  const current = fs.readFileSync(target, "utf8");
  if (current !== text) { console.error("fixture drift"); process.exit(1); }
  console.log("fixture up to date:", cases.length, "cases");
} else {
  fs.writeFileSync(target, text);
  console.log("cases", cases.length, "accepted", cases.filter(c => c.read.accepted).length, "removedByWeb", cases.filter(c => c.read.removedByWeb).length,
    "peekDiffers", cases.filter(c => c.peek.accepted !== c.read.accepted).length);
}
