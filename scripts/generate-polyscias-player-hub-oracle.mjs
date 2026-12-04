/*
 * Polyscias full-native Gate3 (G3B, 2026-11-26) oracle: the public Build99 e755 player screen as reached by a tap (Players tab -> "Show info"
 * row -> navigation-phase2-6.js player hub), for every library player x 6 disciplines x tabs (Pro: Stats / Matches / Analysis; Free: Stats /
 * Matches, the Analysis tab tap opens the paywall), ja / en / zh-Hans, captured from the DOM after CueScorePro.decorate (Free badges).
 * Records: the kit's synthetic + rich + date-edge records and the completed records of the completion oracle fixture (same set as the match
 * detail oracle).   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> P2_DATE_EDGES=1 node scripts/generate-polyscias-player-hub-oracle.mjs
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const out = path.join(root, "tests/fixtures/polyscias-swiftui/player-hub-oracle.json");
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT);
const completion = JSON.parse(fs.readFileSync(path.join(root, "tests/fixtures/polyscias-swiftui/completion-lifecycle-oracle.json"), "utf8"));
const extra = completion.cases.map((c, i) => ({ ...c.record, id: "completion-" + i + "-" + c.id.replace(/[^a-z0-9]/gi, "-") }));

const program = mode => `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const text=e=>String(e?.textContent||"").replace(/\\s+/g," ").trim();
  const own=e=>e?[...e.childNodes].filter(n=>n.nodeType===3).map(n=>n.textContent).join("").replace(/\\s+/g," ").trim():"";
  const badge=e=>!!e?.querySelector(".cue-pro-badge-v1");
  const records=readMatchRecords(), library=readPlayerLibrary();
  document.querySelector("[data-phase1-tab=player]")?.click(); await wait(400);
  const capture=()=>{
    const body=document.getElementById("playerStatsBody"), hub=body.querySelector(".player-hub-v2"), c=body.querySelector(".hub-content-v2");
    const q=s=>c.querySelector(s), qa=s=>[...c.querySelectorAll(s)];
    const img=hub.querySelector(".hub-profile-v2 img");
    const locked=qa(".cue-pro-locked-card-v1").map(b=>({attr:b.hasAttribute("data-pro-personal-best")?"personalBest":b.dataset.hubTab||"",strong:text(b.querySelector("strong")),small:text(b.querySelector("small")),badge:text(b.querySelector(".cue-pro-badge-v1"))}));
    const now=q(".hub-now-v2");
    const points=q(".hub-points-v2");
    return {title:text(document.getElementById("playerStatsTitle")),action:text(document.getElementById("playerStatsRace")),
      avatar:img?.getAttribute("src")||"",avatarAlt:img?.getAttribute("alt")||"",name:text(hub.querySelector(".hub-profile-v2 strong")),
      nameTitle:hub.querySelector(".hub-profile-v2 strong")?.getAttribute("title")||"",badgeMain:hub.querySelector(".hub-profile-v2 b")?text(hub.querySelector(".hub-profile-v2 b")):null,
      disciplineAria:hub.querySelector(".hub-discipline-v2")?.getAttribute("aria-label")||"",
      disciplines:[...hub.querySelectorAll("[data-hub-discipline]")].map(b=>({id:b.dataset.hubDiscipline,aria:b.getAttribute("aria-label"),selected:b.getAttribute("aria-selected")==="true",icon:b.querySelector("img")?.getAttribute("src")||""})),
      tabsAria:hub.querySelector(".hub-tabs-v2")?.getAttribute("aria-label")||"",
      tabs:[...hub.querySelectorAll(".hub-tabs-v2 [data-hub-tab]")].map(b=>({key:b.dataset.hubTab,label:own(b),selected:b.getAttribute("aria-selected")==="true",badge:badge(b)})),
      summary:qa(".hub-summary-v2 article").map(a=>({label:text(a.querySelector("span")),value:text(a.querySelector("strong"))})),
      bests:qa(".hub-bests-v2 button").map(b=>({match:b.dataset.hubMatch,value:text(b.querySelector("strong")),label:text(b.querySelector("span")),small:text(b.querySelector("small"))})),
      locked,empties:qa(".hub-empty-v2").map(text),
      headings:qa(".hub-heading-v2").map(h=>({text:own(h),badge:badge(h)})),
      matches:qa(".hub-match-row-v2").map(b=>({match:b.dataset.hubMatch,date:text(b.querySelector(".match-card-c-date-v37")),avatar:b.querySelector(".match-card-c-avatar-v37 img")?.getAttribute("src")||"",
        avatarAlt:b.querySelector(".match-card-c-avatar-v37 img")?.getAttribute("alt")||"",opponent:text(b.querySelector(".match-card-c-opponent-v37")),
        result:text(b.querySelector(".match-card-c-result-v37")),win:b.querySelector(".match-card-c-result-v37")?.classList.contains("is-win")||false,score:text(b.querySelector(".match-card-c-score-v37"))})),
      links:qa(".hub-links-v2 button").map(b=>({key:b.hasAttribute("data-hub-all-matches")?"allMatches":b.hasAttribute("data-hub-opponents")?"opponents":b.hasAttribute("data-hub-trends")?"trends":"?",
        strong:own(b.querySelector("strong")),badge:badge(b.querySelector("strong")),small:text(b.querySelector("small"))})),
      now:now?{title:text(now.querySelector("h2")),status:text(now.querySelector("b")),main:text(now.querySelector(":scope > strong")),note:text(now.querySelector(":scope > small"))}:null,
      metrics:qa(".hub-metrics-v2 article").map(a=>({value:text(a.querySelector("strong")),label:text(a.querySelector("span"))})),
      metricsEmpty:q(".hub-metrics-v2")&&!qa(".hub-metrics-v2 article").length?text(q(".hub-metrics-v2")):null,
      points:points?{title:text(points.querySelector("h2")),rows:[...points.querySelectorAll(":scope > div")].map(d=>({label:text(d.querySelector("strong")),text:text(d.querySelector("span"))}))}:null,
      contentText:text(c)};
  };
  const results=[];
  for(const player of library){
    const row=[...document.querySelectorAll("[data-stats-player]")].find(b=>b.dataset.statsPlayer===String(player.id));
    if(!row){results.push({player:player.id,error:"row missing"});continue;}
    row.click(); await wait(300);
    for(const discipline of ["9ball","10ball","rotation","straightPool","jpa9","threeCushion"]){
      for(const tab of (${JSON.stringify(mode)}==="pro"?["results","matches","analysis"]:["results","matches"])){
        window.CueScoreNavigationPhase2To6.render(player.id,{discipline,tab}); await wait(20);
        results.push({player:player.id,discipline,tab,view:capture()});
      }
    }
    document.getElementById("playerStatsBackBtn")?.click(); await wait(300);
  }
  return {records,library,results,language:String(window.CueScoreI18n?.language||""),isPro:!!window.CueScoreEntitlement?.isPro?.()};
})()`;

const runs = [];
let browser = "";
for (const mode of ["pro", "free"]) {
  for (const lang of ["ja", "en", "zh-Hans"]) {
    const sd = seed({ synthetic: true, rich: true, lang, extraRecords: extra });
    sd.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
    const app = await startApp({ lang, mode, seedData: sd, freezeTime: true, watchdogMs: 600000, blockUrls: ["https://*"] });
    browser = app.version;
    try {
      const r = await app.evalJs(program(mode));
      if (r.language !== lang) throw new Error("page language " + r.language);
      if (r.isPro !== (mode === "pro")) throw new Error("entitlement " + r.isPro);
      runs.push({ lang, mode, ...r });
    } finally { await app.close(); }
  }
}
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 player hub DOM (navigation-phase2-6.js)", indexSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "index.html"))).digest("hex"),
  browser, timezone: "Asia/Tokyo" }, runs }) + "\n");
console.log(JSON.stringify({ out, runs: runs.length, records: runs[0].records.length, players: runs[0].library.length, views: runs.reduce((n, r) => n + r.results.length, 0), errors: runs.flatMap(r => r.results.filter(x => x.error)).length, bytes: fs.statSync(out).size }));
