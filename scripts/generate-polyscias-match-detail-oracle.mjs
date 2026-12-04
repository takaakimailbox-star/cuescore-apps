/*
 * Polyscias full-native Gate3 (G3B, 2026-11-26) oracle: what the public Build99 e755 match detail screen shows (openMatchDetailV1, history and
 * result modes) for every stored record, in ja / en / zh-Hans (Pro, so no Free cut), captured from the DOM: title, back / share, date line, game
 * icon, result line (names, SL, scores + winner/loser classes, middle text / aria, avatar src / alt), conditions, summary rows (+ winner classes),
 * chart (aria, grid labels, both paths, x labels, axis, legend), game history (rack dividers, rows, items), delete section, result footer.
 * Records: the kit's synthetic + rich + date-edge records and the completed records of the completion oracle fixture.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> P2_DATE_EDGES=1 node scripts/generate-polyscias-match-detail-oracle.mjs
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const out = path.join(root, "tests/fixtures/polyscias-swiftui/match-detail-oracle.json");
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT);
const completion = JSON.parse(fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/completion-lifecycle-oracle.json"), "utf8"));
const extra = completion.cases.map((c, i) => ({ ...c.record, id: "completion-" + i + "-" + c.id.replace(/[^a-z0-9]/gi, "-") }));

const program = `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const text=e=>String(e?.textContent||"").replace(/\\s+/g," ").trim();
  const records=readMatchRecords();
  const library=readPlayerLibrary();
  const capture=()=>{
    const o=document.getElementById("recordDetailOverlay"); const q=s=>o.querySelector(s); const qa=s=>[...o.querySelectorAll(s)];
    const line=q(".match-detail-result-line-v2");
    const players=qa(".match-detail-result-player-v3").map(p=>{const name=p.querySelector(".match-detail-result-name-v2");const small=name?.querySelector("small");
      return {avatar:p.querySelector("img")?.getAttribute("src")||"",avatarAlt:p.querySelector("img")?.getAttribute("alt")||"",name:text(name?.childNodes[0]),skill:small?text(small):null}});
    const scores=line?[...line.querySelectorAll(":scope > strong")].map(s=>({text:text(s),cls:s.className})):[];
    const middleOuter=line?[...line.children][2]:null; const middleInner=middleOuter?.querySelector(".match-detail-match-points-v3");
    const chartSection=q(".match-detail-chart-v1"); const svg=chartSection?.querySelector("svg");
    const chart=svg?{title:text(chartSection.querySelector("h2")),legend:[...chartSection.querySelectorAll(".match-detail-legend-v1 span")].map(text),aria:svg.getAttribute("aria-label"),
      grid:[...svg.querySelectorAll('text[text-anchor="end"]')].map(t=>({y:t.getAttribute("y"),label:text(t)})),
      p1:svg.querySelector(".score-progress-line-p1-v1")?.getAttribute("d"),p2:svg.querySelector(".score-progress-line-p2-v1")?.getAttribute("d"),
      xLabels:[...svg.querySelectorAll('text[text-anchor="middle"]')].slice(0,-1).map(t=>({x:t.getAttribute("x"),text:text(t)})),
      axis:text([...svg.querySelectorAll('text[text-anchor="middle"]')].pop())}:null;
    const hist=q(".match-detail-game-history-v1");
    const history=hist?{title:text(hist.querySelector("h2")),aria:hist.getAttribute("aria-label"),items:[...hist.children].filter(c=>c.tagName!=="H2").map(c=>{
      if(c.classList.contains("match-detail-rack-divider-v1"))return {divider:text(c),aria:c.getAttribute("aria-label")};
      const cell=side=>[...c.querySelectorAll(".match-detail-log-cell-v1."+side+" > *")].map(i=>i.classList.contains("jpa-dead-ball-v1")?{dead:text(i)}:i.classList.contains("match-detail-mini-ball-v1")?{ball:text(i)}:{symbol:text(i)});
      return {label:text(c.querySelector(".match-detail-inning-v1")),p1:cell("left"),p2:cell("right")};})}:null;
    return {title:text(q("h1")),back:q("#recordDetailBackBtn")?.getAttribute("aria-label")||null,share:q("#matchDetailShareV1")?text(q("#matchDetailShareV1")):null,
      scrollAria:q(".match-detail-scroll-v1")?.getAttribute("aria-label"),date:text(q(".match-detail-date-v1 span")),icon:q(".match-detail-game-icon-v4")?.getAttribute("src"),
      iconAlt:q(".match-detail-game-icon-v4")?.getAttribute("alt"),players,scores,middle:middleInner?text(middleInner):text(middleOuter),middleAria:middleInner?.getAttribute("aria-label")||null,
      conditions:qa(".match-detail-race-v2").map(text),
      summary:qa(".match-detail-summary-row-v1").map(r=>{const st=r.querySelectorAll("strong");return {left:text(st[0]),leftWinner:st[0].classList.contains("winner"),label:text(r.querySelector("span")),right:text(st[1]),rightWinner:st[1].classList.contains("winner")}}),
      chart,history,deleteLabel:q("#matchDetailDeleteV1")?text(q("#matchDetailDeleteV1")):null,deleteNote:q(".match-detail-delete-section-v1 p")?text(q(".match-detail-delete-section-v1 p")):null,
      footer:qa(".match-detail-result-footer-v5 button").map(text)};
  };
  const results=[];
  for(const [i,record] of records.entries()){
    for(const mode of (i<3?["history","result"]:["history"])){
      openMatchDetailV1(record.id,mode==="result"?{source:"result"}:{});await wait(30);
      results.push({id:record.id,mode,view:capture()});
      cleanupHistoricalRecordV159?.();document.getElementById("recordDetailOverlay")?.classList.add("hidden");
    }
  }
  return {records,library,results,language:String(window.CueScoreI18n?.language||"")};
})()`;

const runs = [];
let browser = "";
for (const lang of ["ja", "en", "zh-Hans"]) {
  const sd = seed({ synthetic: true, rich: true, lang, extraRecords: extra });
  sd.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
  const app = await startApp({ lang, mode: "pro", seedData: sd, freezeTime: true, watchdogMs: 600000, blockUrls: ["https://*"] });
  browser = app.version;
  try {
    const r = await app.evalJs(program);
    if (r.language !== lang) throw new Error("page language " + r.language);
    runs.push({ lang, ...r });
  } finally { await app.close(); }
}
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 openMatchDetailV1 DOM", indexSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "index.html"))).digest("hex"),
  browser, timezone: "Asia/Tokyo" }, runs }) + "\n");
console.log(JSON.stringify({ out, runs: runs.length, records: runs[0].records.length, views: runs.reduce((n, r) => n + r.results.length, 0), bytes: fs.statSync(out).size }));
