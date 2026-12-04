/*
 * Polyscias full-native Gate2 (2026-11-25) oracle: the SwiftUI score screen's payload as the shipped bridge builds it from the public
 * Build99 Web screen. The bridge's own helper and scorePayload() JavaScript is cut out of ios/App/App/CueScoreBridgeViewController.swift
 * (unchanged) and run in the public Build99 e755 page after restoreInProgressMatchV1() and after each operation, in ja / en / zh-Hans.
 * Only payloads and operations are stored: the native test rebuilds each state with the engine (whose parity on these exact operation
 * lists is proven by pool-resume-parity.json) and compares its native payload with these.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> node scripts/generate-polyscias-score-payload-oracle.mjs [--out <file>]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const sha = text => crypto.createHash("sha256").update(text).digest("hex");
const bridge = fs.readFileSync(path.join(root, "ios/App/App/CueScoreBridgeViewController.swift"), "utf8");
const cut = (from, to) => { const a = bridge.indexOf(from); const b = bridge.indexOf(to, a); if (a < 0 || b < 0) throw new Error("bridge cut failed: " + from); return bridge.slice(a, b); };
const helpers = cut("      const $ = (selector, root = document)", "      const MODALS =");
const payloadFn = cut("      const RACK_ACTIONS = [", "      /* Every visible control on the score screen");
const casesText = fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/legacy-public-build99-cases.json"), "utf8");
const resumeOracle = JSON.parse(fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/pool-resume-parity.json"), "utf8"));
const forwardOps = Object.fromEntries(resumeOracle.cases.map(c => [c.id, c.forward.ops]));
const cases = JSON.parse(casesText).filter(c => c.payload.state.activeGameTypeV1 !== "threeCushion");
const out = (() => { const i = process.argv.indexOf("--out"); return i > 0 ? path.resolve(process.argv[i + 1]) : path.join(root, "tests/fixtures/polyscias-swiftui/score-payload-oracle.json"); })();
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT || "../tests/browser/p2-browser-kit.mjs");

const program = (payload, ops, breakFlow) => `(async()=>{
${helpers}
${payloadFn}
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  /* r3: a break screen left by the previous case is still closing (220 ms animation) and shown() would report it; wait until hidden. */
  try{closeBreakResultPromptV61();}catch(_){}
  for(let i=0;i<40&&shown(document.getElementById("breakResultOverlayV61"));i++)await wait(50);
  app.classList.remove("pro-game-mode"); undoHistory=[];
  localStorage.setItem(inProgressMatchStorageKeyV1(), ${JSON.stringify(JSON.stringify(payload))});
  const ok=restoreInProgressMatchV1(); await wait(60);
  const points=[{step:"resumed",payload:scorePayload()}];
  const ops=${JSON.stringify(ops)};
  for(let i=0;i<ops.length;i++){
    const op=ops[i]; const [kind,arg]=op.split(":");
    if(kind==="pocket")pocketBall(Number(arg));else if(kind==="switch")switchPlayer();else if(kind==="safety")safetyEvent();else if(kind==="foul")foulEvent();else if(kind==="undo")undo();
    else if(kind==="break"){pendingBreakBallsV696=new Set();pendingBreakScratchV696=false;pendingBreakPreFoulV1=false;pendingBreakIllegalV696=false;pendingBreakNoInV702=false;pendingBreakPushOutV695=false;saveBreakResultV61();}
    else if(kind==="openBreak"){showBreakResultPromptV61(Number(op.split(":")[1]),Number(op.split(":")[2]));}
    else if(kind==="clickBall"){document.querySelector('#breakBallGridV696 [data-break-ball="'+arg+'"]')?.click();}
    else if(kind==="clickScratch"){document.getElementById("breakScratchToggleV696")?.click();}
    else if(kind==="clickBreaker"){document.getElementById("breakPlayerP"+arg+"V1")?.click();}
    else throw new Error("unknown op "+op);
    await wait(60);
    points.push({step:String(i+1)+":"+op,payload:scorePayload()});
  }
  app.classList.remove("pro-game-mode");
  return {ok,points,htmlLang:document.documentElement.lang,i18nLanguage:String(window.CueScoreI18n?.language||"")};
})()`;

const languages = ["ja", "en", "zh-Hans"];
const results = [];
let browser = "";
for (const lang of languages) {
  /* r2: the language key is written explicitly for every language (the kit omits it for ja, and the page then fell back to English). */
  const seedData = seed({ synthetic: false, rich: false, lang });
  seedData.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
  const app = await startApp({ lang, mode: "free", seedData, freezeTime: true, watchdogMs: 600000,
    blockUrls: ["https://*", "http://*.com/*", "http://*.net/*", "http://*.org/*", "http://*.io/*", "http://*.app/*"] });
  browser = app.version;
  try {
    for (const c of cases) {
      const r = await app.evalJs(program(c.payload, forwardOps[c.id], false));
      if (r.i18nLanguage !== lang) throw new Error(`page language ${r.i18nLanguage} (html ${r.htmlLang}) is not ${lang}`);
      results.push({ lang, htmlLang: r.htmlLang, id: c.id, kind: "forward", ops: forwardOps[c.id], resumedOk: r.ok, points: r.points });
      if (c.id.endsWith(":start") && c.payload.state.activeGameTypeV1 !== "straightPool") {
        const rack = Number(c.payload.state.rack) || 1;
        const breakOps = [`openBreak:1:${rack}`, "clickBall:2", "clickScratch", "clickBall:2", "clickBreaker:2", "clickBall:3"];
        const b = await app.evalJs(program(c.payload, breakOps, true));
        if (b.i18nLanguage !== lang) throw new Error(`page language ${b.i18nLanguage} is not ${lang}`);
        results.push({ lang, htmlLang: b.htmlLang, id: c.id, kind: "breakScreen", ops: breakOps, resumedOk: b.ok, points: b.points });
      }
    }
  } finally { await app.close(); }
  console.error(lang, "done");
}
const fixture = { schemaVersion: 1, oracle: { kind: "bridge scorePayload() (cut unchanged from CueScoreBridgeViewController.swift) on the public Build99 e755 screen",
  indexSha256: sha(fs.readFileSync(path.join(appRoot, "index.html"), "utf8")), bridgeSha256: sha(bridge), helpersSha256: sha(helpers), payloadFnSha256: sha(payloadFn),
  casesSha256: sha(casesText), browser, timezone: "Asia/Tokyo", frozenNow: "2027-01-15T08:00:00.000Z", viewport: "430x932" }, runs: results };
fs.writeFileSync(out, JSON.stringify(fixture) + "\n");
console.log(JSON.stringify({ out, runs: results.length, points: results.reduce((n, r) => n + r.points.length, 0), bytes: fs.statSync(out).size }));
