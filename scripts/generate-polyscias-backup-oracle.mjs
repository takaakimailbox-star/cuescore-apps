/*
 * Polyscias full-native Gate3 (G3C, 2026-11-26) oracle: Backup / Restore / Delete data of the public Build99 e755, through the real code paths.
 *  - validate / migrate: window.cueScoreValidateBackup / cueScoreMigrateBackupToCanonicalV170 on crafted backups (result or error class).
 *  - export: the Settings suite "Export" button (#suiteExportJson -> cueScoreExportBackup), the file captured from the blob download.
 *  - restore: the Settings suite restore view (#suiteBackupFile change with a File, mode radio, #suiteRestoreStart), merge and replace, with
 *    confirm / alert intercepted; the stored data are captured at the alert (before the page reload).
 *  - delete: #suiteDeleteRecords / #suiteDeletePlayers / #suiteDeleteAll with confirm answers.
 * Pro simulation as in the kit (entitlement connect), en, frozen time 1800000000000, Asia/Tokyo. Synthetic data only.
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> node scripts/generate-polyscias-backup-oracle.mjs
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const out = path.join(root, "tests/fixtures/polyscias-swiftui/backup-oracle.json");
const { startApp } = await import(process.env.POLYSCIAS_KIT);
const sleep = ms => new Promise(r => setTimeout(r, ms));

const P = (id, name, extra = {}) => ({ id, name, avatar: { type: "default", id: "default_silhouette" }, memo: "", ...extra });
const R = (id, p1, p2, extra = {}) => ({ id, gameType: "rotation", endedAt: "2026-05-01T10:00:00.000Z", result: "win", winner: 1, players: { 1: { name: p1, score: 3 }, 2: { name: p2, score: 1 } }, ...extra });
const U1 = "3f2c1b9a-8d7e-4a6b-9c5d-1e2f3a4b5c6d", U2 = "a1b2c3d4-e5f6-4a7b-8c9d-0e1f2a3b4c5d";
const base = { format: "cuescore-apps-backup", appName: "CueScore Apps", schemaVersion: 2, appVersion: "1.4", gameType: "rotation", exportedAt: "2026-06-01T00:00:00.000Z" };
const B = (over = {}) => ({ ...base, players: [P("p1", "A"), P("p2", "B")], matchRecords: [R("r1", "A", "B")], matchCategories: [{ id: "category_free", name: "フリー", locked: true }], matchSeasons: [], ...over });

const validateCases = {
  validV2: B(),
  legacyV1NoLists: { format: "rotation-scoreboard-backup", players: [P("p1", "A")], matchRecords: [R("r1", "A", "B")] },
  wrongFormat: B({ format: "other" }), playersNotArray: B({ players: {} }), recordsNotArray: B({ matchRecords: "x" }),
  schema3: B({ schemaVersion: 3 }), schema0: B({ schemaVersion: 0 }), schemaString2: B({ schemaVersion: "2" }), schema15: B({ schemaVersion: 1.5 }), schemaNull: B({ schemaVersion: null }),
  categoriesNotArray: B({ matchCategories: {} }), seasonsNull: B({ matchSeasons: null }),
  recordMissingP2: B({ matchRecords: [{ id: "r1", players: { 1: { name: "A" } } }] }), recordArray: B({ matchRecords: [[1]] }), playerArray: B({ players: [[1]] }), playerNull: B({ players: [null] }),
  duplicateRecordIds: B({ matchRecords: [R("r1", "A", "B"), R("r1", "A", "B")] }), idVsMatchIdDuplicate: B({ matchRecords: [R("x", "A", "B"), { ...R("", "A", "B"), id: undefined, matchId: "x" }] }),
  sharedMalformed: B({ matchRecords: [R("r1", "A", "B", { sharedMatchId: "not-a-uuid" })] }),
  sharedDuplicateCase: B({ matchRecords: [R("r1", "A", "B", { sharedMatchId: U1 }), R("r2", "A", "B", { sharedMatchId: U1.toUpperCase() })] }),
  playerBlankId: B({ players: [P("  ", "A")] }), playerNoId: B({ players: [{ name: "A" }, P("p2", "B")] }), duplicatePlayerIds: B({ players: [P("p1", "A"), P("p1", "B")] }),
  matchIdOnly: B({ matchRecords: [{ ...R("", "A", "B"), id: undefined, matchId: "m-7" }] }), blankRecordId: B({ matchRecords: [{ ...R("", "A", "B"), id: "  " }] }),
  registeredNumeric: B({ matchRecords: [R("r1", "A", "B", { players: { 1: { name: "A", registeredPlayerId: 12 }, 2: { name: "B", registeredPlayerId: " p2 " } } })] }),
  normalizeDefaults: B({ matchRecords: [{ id: "r9", players: { 1: { name: "A" }, 2: { name: "B" } }, recordSchemaVersion: "x", gameType: "" }] }),
  playersNormalize: B({ players: [P("p1", "A", { isPrimary: true, race: 120, avatarId: "male_01", memo: "m".repeat(120) }), P("p2", "B", { isPrimary: true, avatar: { type: "preset", id: "animal_03" } }), P("p3", "C", { avatar: { type: "photo", dataUrl: "data:image/png;base64,AAAA" } })] }),
  notObject: [1, 2], nullValue: null, stringValue: "backup"
};

const current = () => ({ players: [P("p1", "A", { isPrimary: true }), P("p2", "B")], records: [R("r1", "A", "B"), R("r2", "B", "A", { sharedMatchId: U1 }), { ...R("", "A", "B"), id: undefined, startedAt: "2026-01-01T00:00:00.000Z" }],
  categories: [{ id: "category_free", name: "フリー", locked: true }, "Club"], seasons: ["2026"] });
const restoreCases = [
  { name: "mergeOverlap", mode: "merge", current: current(), backup: B({ players: [P("p1", "A changed"), P("p3", "C"), { name: "NoId" }, P("P4", "D")],
      matchRecords: [R("r1", "A", "B", { winner: 2 }), R("r3", "A", "C"), R("r4", "A", "B", { sharedMatchId: U1.toUpperCase() }), { ...R("", "A", "B"), id: undefined, startedAt: "2026-01-01T00:00:00.000Z" }, { ...R("", "C", "D"), id: undefined, startedAt: "2026-02-01T00:00:00.000Z" }],
      matchCategories: ["club", { id: "category_free", name: "x" }, { id: "category_new", name: "New" }], matchSeasons: ["2026 ", "2027"] }) },
  { name: "mergeOverlapClean", mode: "merge", current: current(), backup: B({ players: [P("p1", "A changed"), P("p3", "C"), { name: "NoId" }, P("P4", "D", { isPrimary: true })],
      matchRecords: [R("r1", "A", "B", { winner: 2 }), R("r3", "A", "C"), R("r4", "A", "B", { sharedMatchId: U1.toUpperCase() }), { ...R("", "C", "D"), id: undefined, matchId: "m5" }],
      matchCategories: ["club", { id: "category_free", name: "x" }, { id: "category_new", name: "New" }, { name: " Spaced  Name " }], matchSeasons: ["2026 ", "2027", { key: 7 }] }) },
  { name: "mergeIntoEmpty", mode: "merge", current: { players: [], records: [], categories: null, seasons: null }, backup: B() },
  { name: "mergeLegacyV1", mode: "merge", current: current(), backup: { format: "rotation-scoreboard-backup", players: [P("p9", "Z")], matchRecords: [R("r9", "Z", "A")] } },
  { name: "mergeLocalSharedConflict", mode: "merge", current: current(), backup: B({ matchRecords: [R("r2", "B", "A", { sharedMatchId: U2 })] }) },
  { name: "replaceFull", mode: "replace", confirm: true, current: current(), backup: B({ players: [P("p5", "E", { isPrimary: true }), P("p6", "F", { isPrimary: true })], matchRecords: [R("r5", "E", "F")], matchCategories: [{ id: "category_free", name: "フリー", locked: true }], matchSeasons: ["S1"] }) },
  { name: "replaceLegacyKeepsLists", mode: "replace", confirm: true, current: current(), backup: { format: "rotation-scoreboard-backup", players: [P("p9", "Z")], matchRecords: [R("r9", "Z", "A")] } },
  { name: "replaceCancelled", mode: "replace", confirm: false, current: current(), backup: B() },
  { name: "replaceMigrationError", mode: "replace", confirm: true, current: current(), backup: B({ players: [P("  ", "A")] }) },
  { name: "selectInvalidJson", mode: "merge", current: current(), raw: "{not json" },
  { name: "selectInvalidBackup", mode: "merge", current: current(), backup: B({ format: "other" }) }
];
const deleteCases = [
  { name: "records", button: "suiteDeleteRecords", confirms: [true], current: current() },
  { name: "recordsCancelled", button: "suiteDeleteRecords", confirms: [false], current: current() },
  { name: "recordsEmpty", button: "suiteDeleteRecords", confirms: [true], current: { ...current(), records: [] } },
  { name: "players", button: "suiteDeletePlayers", confirms: [true], current: current() },
  { name: "playersEmpty", button: "suiteDeletePlayers", confirms: [true], current: { ...current(), players: [] } },
  { name: "all", button: "suiteDeleteAll", confirms: [true, true], current: current() },
  { name: "allSecondCancelled", button: "suiteDeleteAll", confirms: [true, false], current: current() }
];

const KEYS = ["rotationScoreboard.players.v1", "rotationScoreboard.matchRecords.v1", "rotationScoreboard.matchCategories.v1", "rotationScoreboard.matchSeasons.v1"];
const setup = c => `(()=>{const set=(k,v)=>v==null?localStorage.removeItem(k):localStorage.setItem(k,JSON.stringify(v));
  set(${JSON.stringify(KEYS[0])},${JSON.stringify(c.players)});set(${JSON.stringify(KEYS[1])},${JSON.stringify(c.records)});set(${JSON.stringify(KEYS[2])},${JSON.stringify(c.categories)});set(${JSON.stringify(KEYS[3])},${JSON.stringify(c.seasons)});
  for(const k of Object.keys(localStorage))if(k.includes("beforeDelete"))localStorage.removeItem(k);localStorage.removeItem("__oracle_events");return true})()`;
const hooks = confirms => `(()=>{const q=${JSON.stringify(confirms || [])};const snap=()=>{const o={};for(const k of ${JSON.stringify(KEYS)})o[k]=localStorage.getItem(k);o.backups=Object.keys(localStorage).filter(k=>k.includes("beforeDelete")).map(k=>({key:k,value:localStorage.getItem(k)}));return o};
  const push=e=>{const a=JSON.parse(localStorage.getItem("__oracle_events")||"[]");a.push(e);localStorage.setItem("__oracle_events",JSON.stringify(a))};
  window.confirm=m=>{const v=q.length?q.shift():true;push({type:"confirm",text:String(m),answer:v});return v};window.alert=m=>{push({type:"alert",text:String(m),storage:snap()})};return true})()`;
const readBack = `(()=>{const o={};for(const k of ${JSON.stringify(KEYS)})o[k]=localStorage.getItem(k);o.backups=Object.keys(localStorage).filter(k=>k.includes("beforeDelete")).map(k=>({key:k,value:localStorage.getItem(k)}));return {events:JSON.parse(localStorage.getItem("__oracle_events")||"[]"),storage:o}})()`;

const app = await startApp({ lang: "en", mode: "pro", freezeTime: true, watchdogMs: 900000, blockUrls: ["https://*"], seedData: { script: `try{localStorage.setItem("cueScore.language.v1","en");localStorage.setItem("__p2_seeded","1")}catch(e){}` } });
const result = { validate: {}, export: null, restore: [], delete: [] };
const reconnectPro = async () => app.evalJs(`(async()=>{const w=ms=>new Promise(r=>setTimeout(r,ms));for(let i=0;i<100&&document.documentElement.classList.contains("cue-app-booting-v2");i++)await w(100);await w(600);let cb;await window.CueScoreEntitlement.connect({subscribe(f){cb=f;return()=>{}}});cb({verified:true,isPro:true});await w(300);return window.CueScoreEntitlement.isPro()})()`);
try {
  result.validate = await app.evalJs(`(()=>{const cases=${JSON.stringify(validateCases)};const o={};for(const [k,v] of Object.entries(cases)){let valid=null,migrated=null,error=null;try{valid=window.cueScoreValidateBackup(v)}catch(e){valid="throw:"+e.name}
    try{migrated=window.cueScoreMigrateBackupToCanonicalV170(v)}catch(e){error=e.name+":"+e.message}o[k]={input:v,valid,migrated,error}}return o})()`);
  // export
  await app.evalJs(setup(current()));
  result.export = await app.evalJs(`(async()=>{const w=ms=>new Promise(r=>setTimeout(r,ms));let text=null,name=null;const oc=URL.createObjectURL;URL.createObjectURL=b=>{b.text().then(t=>text=t);return oc.call(URL,b)};
    const ac=HTMLAnchorElement.prototype.click;HTMLAnchorElement.prototype.click=function(){name=this.download};window.openCueScoreSettingsSuiteV2("export");await w(200);
    const players=document.getElementById("suiteExportPlayers")?.textContent,records=document.getElementById("suiteExportRecords")?.textContent;document.getElementById("suiteExportJson").click();await w(600);
    HTMLAnchorElement.prototype.click=ac;URL.createObjectURL=oc;return {text,name,players,records,message:document.getElementById("dataManagementMessage")?.textContent||null}})()`);
  for (const c of restoreCases) {
    await app.evalJs(setup(c.current)); await app.evalJs(hooks(c.confirm === undefined ? [] : [c.confirm]));
    const raw = c.raw ?? JSON.stringify(c.backup);
    let reloaded = false;
    try {
      await app.evalJs(`(async()=>{const w=ms=>new Promise(r=>setTimeout(r,ms));window.openCueScoreSettingsSuiteV2("restore");await w(150);const input=document.getElementById("suiteBackupFile");const dt=new DataTransfer();
        dt.items.add(new File([${JSON.stringify(raw)}],"backup.json",{type:"application/json"}));input.files=dt.files;input.dispatchEvent(new Event("change",{bubbles:true}));await w(400);
        const summary=document.getElementById("suiteBackupSummary")?.innerText||"";localStorage.setItem("__oracle_summary",JSON.stringify({summary,selectedHidden:document.getElementById("suiteSelectedBackup")?.hidden}));
        const radio=document.querySelector('input[name="suiteRestoreMode"][value="${c.mode}"]');if(radio){radio.checked=true}
        if(!document.getElementById("suiteSelectedBackup")?.hidden)document.getElementById("suiteRestoreStart").click();await w(1500);return true})()`);
    } catch (e) { reloaded = true; }
    await sleep(reloaded ? 4500 : 300);
    const back = await app.evalJs(readBack);
    back.summary = JSON.parse(await app.evalJs(`localStorage.getItem("__oracle_summary")||"null"`));
    result.restore.push({ name: c.name, mode: c.mode, current: c.current, raw, reloaded, ...back });
    if (reloaded) await reconnectPro();
  }
  for (const c of deleteCases) {
    await app.evalJs(setup(c.current)); await app.evalJs(hooks(c.confirms));
    await app.evalJs(`(async()=>{const w=ms=>new Promise(r=>setTimeout(r,ms));window.openCueScoreSettingsSuiteV2("delete");await w(150);try{document.getElementById(${JSON.stringify(c.button)}).click()}catch(e){localStorage.setItem("__oracle_throw",String(e))}await w(400);return true})()`);
    const back = await app.evalJs(readBack);
    result.delete.push({ name: c.name, button: c.button, current: c.current, ...back });
  }
} finally { await app.close(); }
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 backup / restore / delete (real Settings suite paths)", indexSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "index.html"))).digest("hex"),
  browser: app.version, timezone: "Asia/Tokyo", now: 1800000000000, lang: "en" }, ...result }, null, 1) + "\n");
console.log(JSON.stringify({ out, validate: Object.keys(result.validate).length, export: !!result.export?.text, restore: result.restore.map(r => r.name + ":" + r.events.map(e => e.type).join("+") + (r.reloaded ? "+reload" : "")),
  delete: result.delete.map(r => r.name + ":" + r.events.map(e => e.type).join("+")) }, null, 1));
