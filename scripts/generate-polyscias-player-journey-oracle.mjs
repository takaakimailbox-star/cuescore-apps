/*
 * Polyscias full-native Gate3 (G3B, 2026-11-26) oracle: the screens the public Build99 e755 player hub opens, reached by real clicks on the
 * final hub buttons (data-hub-all-matches / data-hub-opponents / data-hub-trends) and on the opponent rows (data-rival-opponent), after all
 * wrappers (CueScorePlayerJourneyV2 + ui-revision-v12 reviseHistory / reviseRivals / openTrends). Every click records whether its screen opened.
 * Pro: all three screens + every opponent history; Free: All matches only (opponents / trends are Pro gates). ja / en / zh-Hans.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> P2_DATE_EDGES=1 node scripts/generate-polyscias-player-journey-oracle.mjs
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const out = path.join(root, "tests/fixtures/polyscias-swiftui/player-journey-oracle.json");
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT);
const completion = JSON.parse(fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/completion-lifecycle-oracle.json"), "utf8"));
const extra = completion.cases.map((c, i) => ({ ...c.record, id: "completion-" + i + "-" + c.id.replace(/[^a-z0-9]/gi, "-") }));

const program = mode => `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const text=e=>String(e?.textContent||"").replace(/\\s+/g," ").trim();
  const vis=e=>!!e&&!e.classList.contains("hidden")&&e.getAttribute("aria-hidden")!=="true";
  const img=e=>e?{src:e.getAttribute("src")||"",alt:e.getAttribute("alt")||""}:null;
  const records=readMatchRecords(), library=readPlayerLibrary();
  document.querySelector("[data-phase1-tab=player]")?.click(); await wait(400);
  const H=()=>document.getElementById("playerMatchHistoryV2"), R=()=>document.getElementById("playerOpponentRecordsV2"), T=()=>document.getElementById("pd12Trends");
  const history=()=>{const root=H(),h1=root.querySelector(".player-journey-header-v2 h1");return {title:text(h1),titleAria:h1?.getAttribute("aria-label")||"",back:root.querySelector("[data-journey-back]")?.getAttribute("aria-label")||"",
    summary:[...root.querySelectorAll(".page-summary-stats-v1 > div")].map(d=>({label:text(d.querySelector("span")),value:text(d.querySelector("strong")),aria:d.getAttribute("aria-label")||""})),
    summaryAria:root.querySelector(".page-summary-stats-v1")?.getAttribute("aria-label")||"",
    chips:root.querySelectorAll("[data-history-filter]").length,period:root.querySelectorAll("[data-history-period]").length,opponentCard:root.querySelectorAll(".journey-history-opponent-v11").length,
    analysisButtons:root.querySelectorAll("[data-player-analysis-record-id]").length,
    groups:[...root.querySelectorAll(".journey-month-v2")].map(m=>({month:text(m),rows:[...m.nextElementSibling.querySelectorAll("[data-player-record-id]")].map(r=>({id:r.dataset.playerRecordId,aria:r.getAttribute("aria-label")||"",
      game:text(r.querySelector(".journey-game-v2 small")),icon:r.querySelector(".journey-game-v2 img")?.getAttribute("src")||"",date:text(r.querySelector(".journey-match-date-v3")),race:text(r.querySelector(".journey-match-race-v3")),
      result:text(r.querySelector(".journey-match-result-v3")),loss:r.querySelector(".journey-match-result-v3")?.classList.contains("loss")||false,vs:!!r.querySelector(".journey-match-vs-v3"),
      avatar:img(r.querySelector(".journey-match-opponent-avatar-v3 img")),opponent:r.querySelector(".journey-match-opponent-v3>strong")?text(r.querySelector(".journey-match-opponent-v3>strong")):null,
      scores:[...r.querySelectorAll(".journey-match-score-v3 strong")].map(s=>({text:text(s),cls:s.className})),open:text(r.querySelector(".journey-match-open-v3"))}))})),
    empty:root.querySelector(".journey-empty-v2")?text(root.querySelector(".journey-empty-v2")):null};};
  const rivals=()=>{const root=R(),ctx=root.querySelector(".journey-player-v2");return {title:text(root.querySelector(".player-journey-header-v2 h1")),back:root.querySelector("[data-journey-back]")?.getAttribute("aria-label")||"",
    contextAria:ctx?.getAttribute("aria-label")||"",avatar:img(ctx?.querySelector(".journey-avatar-v2 img")),name:text(ctx?.querySelector("strong")),discipline:text(ctx?.querySelector(".pd12-fixed-discipline")),icon:ctx?.querySelector(".journey-discipline-v2 img")?.getAttribute("src")||"",
    heading:text(root.querySelector(".page-journey-heading-v1")),
    rows:[...root.querySelectorAll("[data-rival-opponent]")].map(r=>({key:r.dataset.rivalOpponent,aria:r.getAttribute("aria-label")||"",avatar:img(r.querySelector(".journey-opponent-avatar-v2 img")),name:text(r.querySelector(":scope > span:nth-child(2) > strong")),
      meta:[...r.querySelectorAll(".journey-opponent-meta-v2 > span")].map(text),rateLabel:text(r.querySelector(".journey-opponent-rate-v2 > span")),rate:text(r.querySelector(".journey-opponent-rate-v2 > strong"))})),
    empty:root.querySelector(".journey-empty-v2")?text(root.querySelector(".journey-empty-v2")):null};};
  const trends=()=>{const root=T();return {title:text(root.querySelector("h1")),back:root.querySelector(".pd12-trends-back")?.getAttribute("aria-label")||"",
    cards:[...root.querySelectorAll(".pd12-trend-card")].map(c=>{const svg=c.querySelector("svg");return {label:text(c.querySelector("h2")),small:text(c.querySelector("small")),latest:text(c.querySelector(".pd12-trend-heading > strong")),
      empty:svg?null:text(c.querySelector(".analysis-b4-empty,.pd7-empty")),
      chart:svg?{aria:svg.getAttribute("aria-label")||"",grid:[...svg.querySelectorAll(".analysis-b4-grid")].map(l=>l.getAttribute("y1")),yLabels:[...svg.querySelectorAll(".analysis-b4-y-label")].map(t=>({y:t.getAttribute("y"),text:text(t)})),
        lines:[...svg.querySelectorAll(".analysis-b4-plot-line")].map(p=>p.getAttribute("points")),points:[...svg.querySelectorAll(".analysis-b4-plot-point")].map(p=>({cx:p.getAttribute("cx"),cy:p.getAttribute("cy"),aria:p.getAttribute("aria-label"),date:p.dataset.b4Date,value:p.dataset.b4Value})),
        xLabels:[...svg.querySelectorAll(".analysis-b4-x-label")].map(t=>({x:t.getAttribute("x"),text:text(t)}))}:null};})};};
  const results=[], facts=[];
  for(const player of library){
    const row=[...document.querySelectorAll("[data-stats-player]")].find(b=>b.dataset.statsPlayer===String(player.id));
    if(!row){facts.push({player:player.id,error:"row missing"});continue;}
    row.click(); await wait(300);
    for(const discipline of ["9ball","10ball","rotation","straightPool","jpa9","threeCushion"]){
      window.CueScoreNavigationPhase2To6.render(player.id,{discipline,tab:"matches"}); await wait(20);
      const all=document.querySelector("#playerStatsBody [data-hub-all-matches]"); all?.click(); await wait(120);
      const opened=vis(H()); facts.push({player:player.id,discipline,step:"allMatches",button:!!all,opened});
      if(opened){results.push({player:player.id,discipline,screen:"history",view:history()});H().querySelector("[data-journey-back]")?.click(); await wait(120);}
      facts.push({player:player.id,discipline,step:"historyBack",hubVisible:vis(document.getElementById("playerStatsOverlay"))&&!vis(H())});
      if(${JSON.stringify(mode)}!=="pro")continue;
      window.CueScoreNavigationPhase2To6.render(player.id,{discipline,tab:"matches"}); await wait(20);
      const opp=document.querySelector("#playerStatsBody [data-hub-opponents]"); opp?.click(); await wait(120);
      const ropened=vis(R()); facts.push({player:player.id,discipline,step:"opponents",button:!!opp,opened:ropened});
      if(ropened){
        const rv=rivals(); results.push({player:player.id,discipline,screen:"rivals",view:rv});
        for(const key of rv.rows.map(r=>r.key)){
          const b=[...R().querySelectorAll("[data-rival-opponent]")].find(x=>x.dataset.rivalOpponent===key); b?.click(); await wait(120);
          const hopened=vis(H()); facts.push({player:player.id,discipline,step:"opponentHistory",key,opened:hopened});
          if(hopened){results.push({player:player.id,discipline,screen:"opponentHistory",key,view:history()});H().querySelector("[data-journey-back]")?.click(); await wait(120);}
          facts.push({player:player.id,discipline,step:"opponentHistoryBack",key,rivalsVisible:vis(R())});
        }
        R().querySelector("[data-journey-back]")?.click(); await wait(120);
      }
      window.CueScoreNavigationPhase2To6.render(player.id,{discipline,tab:"analysis"}); await wait(20);
      const tr=document.querySelector("#playerStatsBody [data-hub-trends]"); tr?.click(); await wait(150);
      const topened=vis(T()); facts.push({player:player.id,discipline,step:"trends",button:!!tr,opened:topened});
      if(topened){results.push({player:player.id,discipline,screen:"trends",view:trends()});T().querySelector(".pd12-trends-back")?.click(); await wait(120);}
    }
    document.getElementById("playerStatsBackBtn")?.click(); await wait(300);
  }
  return {records,library,results,facts,language:String(window.CueScoreI18n?.language||""),isPro:!!window.CueScoreEntitlement?.isPro?.()};
})()`;

const runs = [];
let browser = "";
for (const mode of ["pro", "free"]) {
  for (const lang of ["ja", "en", "zh-Hans"]) {
    const sd = seed({ synthetic: true, rich: true, lang, extraRecords: extra });
    sd.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
    const app = await startApp({ lang, mode, seedData: sd, freezeTime: true, watchdogMs: 900000, blockUrls: ["https://*"] });
    browser = app.version;
    try {
      const r = await app.evalJs(program(mode));
      if (r.language !== lang) throw new Error("page language " + r.language);
      if (r.isPro !== (mode === "pro")) throw new Error("entitlement " + r.isPro);
      runs.push({ lang, mode, ...r });
    } finally { await app.close(); }
  }
}
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 player journey DOM (history / rivals / trends)", indexSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "index.html"))).digest("hex"),
  browser, timezone: "Asia/Tokyo" }, runs }) + "\n");
const facts = runs.flatMap(r => r.facts);
console.log(JSON.stringify({ out, runs: runs.length, views: runs.reduce((n, r) => n + r.results.length, 0), byScreen: runs.flatMap(r => r.results).reduce((m, x) => (m[x.screen] = (m[x.screen] || 0) + 1, m), {}),
  notOpened: facts.filter(f => f.opened === false).length, missingButtons: facts.filter(f => f.button === false).length, badBack: facts.filter(f => f.hubVisible === false || f.rivalsVisible === false).length, bytes: fs.statSync(out).size }));
