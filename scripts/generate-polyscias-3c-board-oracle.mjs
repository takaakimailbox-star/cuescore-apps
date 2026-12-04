/*
 * Polyscias full-native Gate2 resume (2026-11-25) oracle: what the public Build99 e755 3 Cushion board SHOWS (DOM text, labels,
 * disabled states, innings table) after restoreInProgressMatchV1() and after each operation, in ja / en / zh-Hans, for the 10 public-Web
 * 3 Cushion saves. Used to check the native 3 Cushion board payload field by field. States are rebuilt natively with the engine.
 * Section "goalLabels": the Rotation / 14-1 goal labels (consecutive-foul warnings written by updateGame()) after a foul cycle.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> node scripts/generate-polyscias-3c-board-oracle.mjs [--out <file>]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const casesText = fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/legacy-public-build99-cases.json"), "utf8");
const cases = JSON.parse(casesText).filter(c => c.payload.state.activeGameTypeV1 === "threeCushion");
const ops = ["carom", "caromSwitch", "carom", "carom", "caromSwitch", "undo", "undo", "undo"];
const foulOps = ["foul", "switch", "foul", "switch", "foul", "switch", "foul", "switch", "foul", "switch", "foul", "switch", "foul", "switch", "pocket:6", "foul", "undo", "undo"];
const labelCases = JSON.parse(casesText).filter(c => ["rotation:start", "rotation:resumed", "straightPool:start", "straightPool:resumed"].includes(c.id));
const out = (() => { const i = process.argv.indexOf("--out"); return i > 0 ? path.resolve(process.argv[i + 1]) : path.join(root, "tests/fixtures/polyscias-swiftui/three-cushion-board-oracle.json"); })();
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT || "../tests/browser/p2-browser-kit.mjs");

const program = payload => `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const text=e=>String(e?.textContent||"").replace(/\\s+/g," ").trim();
  const $=s=>document.querySelector(s);
  const board=()=>({
    title:text($("#proGameTitleV1")), startTime:text($("#proStartTime")),
    players:[1,2].map(n=>({name:text($("#proP"+n+"Name")),score:text($("#proP"+n+"Score")),goalLabel:text($("#proP"+n+"GoalLabelV1")),goal:text($("#proP"+n+"Goal"))})),
    runLabel:text($("#threeCushionRunV1 span")), runValue:text($("#threeCushionRunValueV1")), runHidden:$("#threeCushionRunV1")?.hidden,
    head:[...document.querySelectorAll("#proTurnLog .three-cushion-head-v1 span")].map(text),
    rows:[...document.querySelectorAll("#proTurnLog .three-cushion-row-v1")].map(r=>{const c=r.children;return {p1:text(c[0]),inning:text(c[1]),p2:text(c[2]),current:c[1].classList.contains("current-v1")}}),
    actions:["threeCushionAddV1","threeCushionSwitchV1","threeCushionUndoV1"].map(id=>{const b=document.getElementById(id);return {id,strong:text(b?.querySelector("strong")),span:text(b?.querySelector("span")),aria:b?.getAttribute("aria-label")||"",disabled:Boolean(b?.disabled)}}),
    turnArrowToward:Number(current)===2?2:1
  });
  try{closeBreakResultPromptV61();}catch(_){}
  app.classList.remove("pro-game-mode"); undoHistory=[];
  localStorage.setItem(inProgressMatchStorageKeyV1(), ${JSON.stringify(JSON.stringify(payload))});
  const ok=restoreInProgressMatchV1(); await wait(80);
  const points=[{step:"resumed",board:board()}];
  const ops=${JSON.stringify(ops)};
  for(let i=0;i<ops.length;i++){
    const op=ops[i];
    if(op==="carom")addThreeCushionPointV1();else if(op==="caromSwitch")switchThreeCushionPlayerV1();else if(op==="undo")undo();
    await wait(80);
    points.push({step:String(i+1)+":"+op,board:board()});
  }
  app.classList.remove("pro-game-mode");
  return {ok,points,i18nLanguage:String(window.CueScoreI18n?.language||""),htmlLang:document.documentElement.lang};
})()`;

const labelProgram = payload => `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const text=e=>String(e?.textContent||"").replace(/\\s+/g," ").trim();
  const labels=()=>[1,2].map(n=>text(document.getElementById("proP"+n+"GoalLabelV1")));
  try{closeBreakResultPromptV61();}catch(_){}
  app.classList.remove("pro-game-mode"); undoHistory=[];
  localStorage.setItem(inProgressMatchStorageKeyV1(), ${JSON.stringify(JSON.stringify(payload))});
  const ok=restoreInProgressMatchV1(); await wait(60);
  const points=[{step:"resumed",labels:labels()}];
  const ops=${JSON.stringify(foulOps)};
  for(let i=0;i<ops.length;i++){
    const op=ops[i];
    try{closeStraightPoolNoticeV1();}catch(_){}
    if(op==="foul")foulEvent();else if(op==="switch")switchPlayer();else if(op==="undo")undo();else if(op.startsWith("pocket:"))pocketBall(Number(op.slice(7)));
    await wait(60);
    points.push({step:String(i+1)+":"+op,labels:labels()});
  }
  app.classList.remove("pro-game-mode");
  return {ok,points,i18nLanguage:String(window.CueScoreI18n?.language||"")};
})()`;
const labelRuns = [];
const results = [];
let browser = "";
for (const lang of ["ja", "en", "zh-Hans"]) {
  const seedData = seed({ synthetic: false, rich: false, lang });
  seedData.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
  const app = await startApp({ lang, mode: "free", seedData, freezeTime: true, watchdogMs: 600000,
    blockUrls: ["https://*", "http://*.com/*", "http://*.net/*", "http://*.org/*", "http://*.io/*", "http://*.app/*"] });
  browser = app.version;
  try {
    for (const c of cases) {
      const r = await app.evalJs(program(c.payload));
      if (r.i18nLanguage !== lang) throw new Error(`page language ${r.i18nLanguage} is not ${lang}`);
      results.push({ lang, htmlLang: r.htmlLang, id: c.id, ops, resumedOk: r.ok, points: r.points });
    }
    for (const c of labelCases) {
      const r = await app.evalJs(labelProgram(c.payload));
      if (r.i18nLanguage !== lang) throw new Error(`page language ${r.i18nLanguage} is not ${lang}`);
      labelRuns.push({ lang, id: c.id, ops: foulOps, resumedOk: r.ok, points: r.points });
    }
  } finally { await app.close(); }
}
const fixture = { schemaVersion: 1, oracle: { kind: "public Build99 e755 3 Cushion board DOM after restoreInProgressMatchV1 and each operation",
  indexSha256: sha(fs.readFileSync(path.join(appRoot, "index.html"), "utf8")), casesSha256: sha(casesText), browser, timezone: "Asia/Tokyo", frozenNow: "2027-01-15T08:00:00.000Z" }, runs: results, goalLabels: labelRuns };
fs.writeFileSync(out, JSON.stringify(fixture) + "\n");
console.log(JSON.stringify({ out, runs: results.length, points: results.reduce((n, r) => n + r.points.length, 0), labelPoints: labelRuns.reduce((n, r) => n + r.points.length, 0), bytes: fs.statSync(out).size }));
