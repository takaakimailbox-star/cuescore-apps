/*
 * Polyscias full-native Gate2 resume (2026-11-25): compacts Codex's independent completion oracles (public Build99 e755, normal UI:
 * Home -> setup -> start -> finish -> result -> Return -> Undo -> finish again -> Home; JA, fixed 2027-01-15T08:00:00.000Z, 18 synthetic
 * history records) into one test fixture. Values are copied unchanged; the in-progress raw text is replaced by its parsed payload's
 * presence/undo length (the native save has its own format). Inputs (read only, by path):
 *   completion-ui-oracle-final.json (sha256 43d70cbc...), completion-ui-oracle-3c-draw.json, completion-ui-oracle-winner2-r2.json (record winner 2),
 *   completion-ui-oracle-winner2.json (despite its name, record winner 1: an empty break hands the table back to Player 1)
 *   node scripts/compact-polyscias-completion-oracle.mjs <dir with the oracle files> <out.json>
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const [dir, out] = process.argv.slice(2);
const files = ["completion-ui-oracle-final.json", "completion-ui-oracle-3c-draw.json", "completion-ui-oracle-winner2-r2.json", "completion-ui-oracle-winner2.json"];
const cases = [], sources = {};
for (const file of files) {
  const text = fs.readFileSync(path.join(dir, file), "utf8");
  sources[file] = crypto.createHash("sha256").update(text).digest("hex");
  for (const c of JSON.parse(text)) {
    if (c.error) throw new Error(file + " " + c.sport + " " + c.error);
    const byLabel = Object.fromEntries(c.points.map(p => [p.label, p]));
    const point = label => {
      const p = byLabel[label];
      let rawUndo = null;
      if (p.raw) { try { rawUndo = JSON.parse(p.raw).undoHistory.length; } catch (_) { rawUndo = -1; } }
      return { state: p.state, undoLength: p.undo.length, historyIds: p.history.map(r => r.id), historyLength: p.history.length, rawPresent: Boolean(p.raw), rawUndoLength: rawUndo };
    };
    cases.push({
      id: file.replace(/^completion-ui-oracle-|\.json$/g, "") + ":" + c.sport, sport: c.sport, winningAction: c.winningAction, actions: c.actions,
      resumeAtHome: c.resumeAtHome, controls: c.controls,
      beforeFinish: { state: byLabel["before-finish"].state, undo: byLabel["before-finish"].undo },
      beforeWinning: { state: byLabel["before-winning"].state, undo: byLabel["before-winning"].undo },
      historyBefore: byLabel["before-winning"].history,
      record: byLabel["completed-result"].history.at(-1),
      historyAfterFinish: byLabel["completed-result"].history,
      points: Object.fromEntries(["completed-result", "returned-review", "undo-after-result", "completed-again", "home-after-completed"].map(l => [l, point(l)])),
      recordAgain: byLabel["completed-again"].history.at(-1)
    });
  }
}
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, sources, frozenNow: "2027-01-15T08:00:00.000Z", language: "ja", cases }) + "\n");
console.log(JSON.stringify({ cases: cases.length, bytes: fs.statSync(out).size, sources }));
