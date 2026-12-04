/*
 * Polyscias full-native Gate2 (2026-11-25) oracle: RESUMING a saved Build99 match, then Undo and new operations.
 *
 * For each saved in-progress payload (tests/fixtures/polyscias-swiftui/legacy-public-build99-cases.json, Codex's public-Web
 * fixture), the real public Build99 e755 Web engine is booted in an isolated headless shell (throw-away profile) and:
 *   1. the payload is written to the in-progress key and restoreInProgressMatchV1() is called (the function behind the Home
 *      resume card): restore(state), undoHistory = saved Undo states, first render, break prompt re-opened when saved open;
 *   2. "undo chain": Undo is pressed (saved depth + 1) times;
 *   3. the payload is resumed again and "forward" operations are applied (a break when the break prompt is open, turn changes,
 *      safety, a pocket of a ball still on the table, a foul, then Undo).
 * Every point records the complete snapshot(), the Undo depth and whether the break overlay is open. Clock frozen.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<public Build99 e755 root> node scripts/generate-polyscias-resume-parity.mjs [--out <file>]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) {
  console.error("CHROME must point to an existing isolated chrome-headless-shell binary; the everyday Chrome app is never used.");
  process.exit(2);
}
const appRoot = process.env.P2_APP_ROOT;
if (!appRoot || !fs.existsSync(path.join(appRoot, "index.html"))) { console.error("P2_APP_ROOT must be the public Build99 e755 root"); process.exit(2); }
const root = path.resolve(import.meta.dirname, "..");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const casesPath = path.join(root, "tests/fixtures/polyscias-swiftui/legacy-public-build99-cases.json");
const casesText = fs.readFileSync(casesPath, "utf8");
const cases = JSON.parse(casesText); // 51 Pool + 10 3 Cushion (r2: 3 Cushion included)
const outFlag = process.argv.indexOf("--out");
const output = outFlag > 0 ? path.resolve(process.argv[outFlag + 1]) : path.join(root, "tests/fixtures/polyscias-swiftui/pool-resume-parity.json");
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT || "../tests/browser/p2-browser-kit.mjs");

const program = (payload, mode) => `(async()=>{
  const payload=${JSON.stringify(payload)};
  const overlay=()=>{const o=el("breakResultOverlayV61");return Boolean(o)&&!o.classList.contains("hidden")&&!o.classList.contains("is-closing-v2")};
  const point=(step)=>({step,state:snapshot(),undoDepth:undoHistory.length,breakPromptOpen:overlay()});
  app.classList.remove("pro-game-mode");
  undoHistory=[];
  localStorage.setItem(inProgressMatchStorageKeyV1(), JSON.stringify(payload));
  const resumedOk=restoreInProgressMatchV1();
  await new Promise(r=>setTimeout(r,0));
  const trace=[point("resumed")];
  const ops=[];
  if("${mode}"==="undo"){
    const n=undoHistory.length+1;
    for(let i=0;i<n;i++){ops.push("undo");undo();await new Promise(r=>setTimeout(r,0));trace.push(point(String(i+1)+":undo"));}
  }else{
    const ballCount={rotation:15,straightPool:15,nineBall:9,tenBall:10,jpa9Ball:9}[activeGameTypeV1]||15;
    const free=()=>{for(let b=1;b<=ballCount;b++)if(!usedBalls.has(b))return b;return 1};
    const plan=[];
    if(activeGameTypeV1==="threeCushion"){plan.push("carom","caromSwitch","carom","carom","caromSwitch","undo","undo","undo");}
    else{if(overlay())plan.push("break:");plan.push("switch","safety","switch","pocket:*","foul","switch","undo","undo","undo");}
    for(let i=0;i<plan.length;i++){
      let op=plan[i];
      if(op==="pocket:*")op="pocket:"+free();
      ops.push(op);
      const [kind,arg]=op.split(":");
      if(kind==="pocket")pocketBall(Number(arg));else if(kind==="switch")switchPlayer();else if(kind==="safety")safetyEvent();else if(kind==="foul")foulEvent();else if(kind==="undo")undo();
      else if(kind==="carom")addThreeCushionPointV1();else if(kind==="caromSwitch")switchThreeCushionPlayerV1();
      else if(kind==="break"){pendingBreakBallsV696=new Set();pendingBreakScratchV696=false;pendingBreakPreFoulV1=false;pendingBreakIllegalV696=false;pendingBreakNoInV702=false;pendingBreakPushOutV695=false;saveBreakResultV61();}
      await new Promise(r=>setTimeout(r,0));
      trace.push(point(String(i+1)+":"+op));
    }
  }
  app.classList.remove("pro-game-mode");
  return {resumedOk,ops,trace,frozenNow:new Date().toISOString()};
})()`;

const app = await startApp({ mode: "free", seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 600000,
  blockUrls: ["https://*", "http://*.com/*", "http://*.net/*", "http://*.org/*", "http://*.io/*", "http://*.app/*"] });
const results = [];
let frozenNow = null;
try {
  for (const c of cases) {
    const undoRun = await app.evalJs(program(c.payload, "undo"));
    const forwardRun = await app.evalJs(program(c.payload, "forward"));
    frozenNow = undoRun.frozenNow;
    results.push({ id: c.id, discipline: c.payload.state.activeGameTypeV1, payloadSha256: sha(JSON.stringify(c.payload)), savedUndoDepth: (c.payload.undoHistory || []).length,
      breakUndoRestoreInSave: c.payload.state.breakUndoRestoreV697 ?? null, resumedOk: undoRun.resumedOk,
      undoChain: { ops: undoRun.ops, trace: undoRun.trace }, forward: { ops: forwardRun.ops, trace: forwardRun.trace } });
    console.error(c.id, "resumed", undoRun.resumedOk, "depth", undoRun.trace[0].undoDepth, "prompt", undoRun.trace[0].breakPromptOpen, "forward ops", forwardRun.ops.join(","));
  }
} finally {
  await app.close();
}
const indexText = fs.readFileSync(path.join(appRoot, "index.html"), "utf8");
const fixture = { schemaVersion: 1, oracle: { kind: "public Build99 e755 Web engine, restoreInProgressMatchV1 + real game functions, isolated headless shell, temporary profile",
  indexSha256: sha(indexText), browser: app.version, frozenNow, casesSha256: sha(casesText) }, cases: results };
fs.writeFileSync(output, JSON.stringify(fixture) + "\n");
console.log(JSON.stringify({ output, cases: results.length, points: results.reduce((n, r) => n + r.undoChain.trace.length + r.forward.trace.length, 0), indexSha256: fixture.oracle.indexSha256, browser: app.version, frozenNow }));
