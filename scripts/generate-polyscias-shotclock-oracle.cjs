/* Polyscias full-native Gate3 (resume 2026-11-26) oracle: the public shotclock-v1.js state machine and storage loaded as its own UMD module
 * (no browser). Deterministic operation sequences (toggle / reset / extend / undoExtend / expireUndo / setBase / sync / snapshot+restore) with
 * explicit times; the full observable state after every step. Storage read/write cases.   node scripts/generate-polyscias-shotclock-oracle.cjs <e755 root> */
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const api = require(path.join(process.argv[2], "shotclock-v1.js"));
let seed = 7; const rnd = () => (seed = (seed * 1103515245 + 12345) % 2147483648) / 2147483648;
const ops = ["toggle", "reset", "extend", "undoExtend", "expireUndo", "setBase", "sync", "persist"];
const cases = [];
const view = (c, now) => ({ state: c.state, base: c.base, ext: c.ext, extCount: c.extCount, refMs: c.refMs, remaining: c.remaining(now), seconds: c.seconds(now),
  fraction: Math.round(c.fraction(now) * 1e9) / 1e9, undo: c.undo ? { wasExpired: c.undo.wasExpired, at: c.undo.at, added: c.undo.added, prevRef: c.undo.prevRef } : null });
for (let k = 0; k < 60; k++) {
  const base = [30, 35, 40, 45, 60, 50][k % 6], ext = [25, 30, 45, 60, 99][k % 5];
  let c = api.createClock(base, ext), now = 1800000000000 + k * 1000;
  const steps = [];
  for (let i = 0; i < 30; i++) {
    now += Math.floor(rnd() * (k % 3 === 0 ? 70000 : 9000));
    const op = ops[Math.floor(rnd() * ops.length)];
    let arg = null, result = null;
    if (op === "setBase") { arg = [30, 35, 40, 45, 60, 33][Math.floor(rnd() * 6)]; result = c.setBase(arg); }
    else if (op === "persist") { const snap = c.snapshot(now); const fresh = api.createClock(c.base, ext); now += Math.floor(rnd() * 5000); result = fresh.restore(snap, now); arg = snap; c = fresh; }
    else result = c[op](now);
    steps.push({ op, arg, now, result, view: view(c, now) });
  }
  cases.push({ base, ext, steps });
}
const level = [];
for (const st of ["idle", "running", "paused", "expired"]) for (const n of [0, 3, 5, 6, 10, 11, 30]) for (const ec of [0, 1]) level.push({ st, n, ec });
const storeCases = [null, "", "{}", "not json", '{"v":2,"enabled":true}', '{"v":1,"enabled":true,"base":30,"ext":25}', '{"v":1,"enabled":"yes","base":33,"ext":99}',
  '{"v":1,"enabled":true,"base":60,"ext":45,"clock":{"key":"m1","state":"running","remainMs":12000,"extCount":1,"refMs":60000,"extSec":45}}', '{"v":1,"clock":{"state":"x"}}']
  .map(raw => { const st = { getItem: () => raw }; return { raw, read: api.readStore(st) }; });
const writeCases = [{ enabled: true, base: 40, ext: 30, clock: null }, { enabled: false, base: 45, ext: 77, clock: { key: "m2", state: "paused" } }].map(d => { let out = null; api.writeStore({ setItem: (k, v) => { out = v; } }, d); return { data: d, written: out }; });
const out = path.join(__dirname, "..", "tests/fixtures/polyscias-swiftui/shotclock-oracle.json");
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 shotclock-v1.js (UMD module)", sha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(process.argv[2], "shotclock-v1.js"))).digest("hex") }, cases, storeCases, writeCases }) + "\n");
console.log(JSON.stringify({ out, cases: cases.length, steps: cases.reduce((n, c) => n + c.steps.length, 0), store: storeCases.length }));
