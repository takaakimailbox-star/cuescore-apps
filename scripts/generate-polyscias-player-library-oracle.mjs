/*
 * Polyscias full-native Gate3 (G3A, 2026-11-26) oracle: the public Build99 e755 player library run in an isolated chrome-headless-shell.
 *  - normalize: window.cueScoreNormalizePlayersToDefaultAvatarV4 on crafted lists (legacy fields, missing id/name, several main players,
 *    photo / preset / unknown avatars, memo over 100 UTF-16 units including a surrogate pair at the cut);
 *  - editor: openPlayerEditor + field values + savePlayerEditor (+ the add confirmation's save / cancel), toasts captured, library read back;
 *  - delete: deletePlayerByIdV1(id, {confirmed:true}) -> destructive backup key / value + library; refused for a saved in-progress participant;
 *  - dates: formatRecordListDate in ja / en / zh-Hans (Asia/Tokyo, frozen clock).
 *   CHROME=<chrome-headless-shell> P2_APP_ROOT=<e755 root> POLYSCIAS_KIT=<kit> node scripts/generate-polyscias-player-library-oracle.mjs [--out f]
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
const chrome = process.env.CHROME || "";
if (!chrome || /Google Chrome\.app/i.test(chrome) || path.basename(chrome) !== "chrome-headless-shell" || !fs.existsSync(chrome)) { console.error("isolated chrome-headless-shell required"); process.exit(2); }
const appRoot = process.env.P2_APP_ROOT;
const root = path.resolve(import.meta.dirname, "..");
const out = (() => { const i = process.argv.indexOf("--out"); return i > 0 ? path.resolve(process.argv[i + 1]) : path.join(root, "tests/fixtures/polyscias-swiftui/player-library-oracle.json"); })();
const { startApp, seed } = await import(process.env.POLYSCIAS_KIT);

const emojiMemo = "a".repeat(99) + "😀" + "tail";           // the 100th unit is the first half of the surrogate pair
const photo = "data:image/png;base64,iVBORw0KGgo=";
const normalizeCases = [
  [{ id: "a", name: "A", race: 120, avatarId: "x", avatarPath: "y", avatarType: "z", avatarImage: "w", photoUrl: "v", memo: emojiMemo, isPrimary: true, skillLevel: 3 },
   { id: "b", name: "B", isPrimary: true, avatar: { type: "preset", id: "animal_03" } }, { id: "", name: "noid" }, { id: "c" }, null,
   { id: "d", name: "D", isPrimary: "yes", avatar: { type: "photo", dataUrl: photo } }, { id: "e", name: "E", avatar: { type: "photo", dataUrl: "http://x/y.png" } },
   { id: "f", name: "F", avatar: { type: "preset", id: "ball_cue" }, memo: 12345 }, { id: "g", name: "G", avatar: { id: "nope" }, memo: null }],
  [{ id: 7, name: "seven", isPrimary: false }, { id: "x", name: 0 }, { id: "y", name: "  " }]
];

const program = lang => `(async()=>{
  const wait=ms=>new Promise(r=>setTimeout(r,ms));
  const KEY="rotationScoreboard.players.v1";
  const lib=()=>JSON.parse(localStorage.getItem(KEY)||"[]");
  const result={lang:${JSON.stringify(lang)},dates:{}};
  const dateValues=["2027-01-15T08:00:00.000Z","2026-12-31T14:59:59.000Z","2026-12-31T15:00:00.000Z","2024-02-29T03:04:05.000Z","2026-03-07T23:59:00+09:00",null,undefined,"","not a date",1767225600000,0];
  result.dates=dateValues.map(v=>({value:v===undefined?"__undefined__":v,label:formatRecordListDate(v)}));
  if(${JSON.stringify(lang)}!=="ja")return result;
  result.normalize=${JSON.stringify(normalizeCases)}.map(c=>window.cueScoreNormalizePlayersToDefaultAvatarV4(JSON.parse(JSON.stringify(c))));
  const toasts=[];showToast=(t,m)=>{toasts.push([String(t),String(m)])};
  let n=0;crypto.randomUUID=()=>"70000000-0000-4000-8000-"+String(++n).padStart(12,"0");
  const steps=[];
  const editor=async(label,id,f,confirm)=>{
    openPlayerEditor(id);await wait(20);
    const before=lib();
    el("playerEditorName").value=f.name;el("playerEditorMemoV2").value=f.memo;el("playerEditorPrimaryV1").checked=f.primary;playerEditorAvatarV2=f.avatar;
    toasts.length=0;savePlayerEditor();await wait(20);
    const c=document.getElementById("playerEditorConfirmV2");const shown=Boolean(c&&!c.classList.contains("hidden"));
    if(shown){c.querySelector(confirm?"[data-player-confirm-save-v2]":"[data-player-confirm-cancel-v2]").click();await wait(20);}
    steps.push({label,id,input:f,confirm,confirmShown:shown,toasts:toasts.slice(),nameFieldAfter:el("playerEditorName").value,before,after:lib()});
  };
  await editor("add-unicode-emoji-memo",null,{name:"  Zoë 李  ",memo:${JSON.stringify(emojiMemo)},primary:false,avatar:{type:"preset",id:"animal_03"}},true);
  await editor("add-duplicate-case",null,{name:lib()[0].name.toUpperCase(),memo:"",primary:false,avatar:{type:"default",id:"default_silhouette"}},true);
  await editor("add-empty",null,{name:"   ",memo:"",primary:false,avatar:{type:"default",id:"default_silhouette"}},true);
  await editor("add-too-long",null,{name:"あいうえおかきくけこさしすせそたちつてとな",memo:"",primary:false,avatar:{type:"default",id:"default_silhouette"}},true);
  await editor("add-cancel",null,{name:"Cancelled",memo:"m",primary:true,avatar:{type:"default",id:"default_silhouette"}},false);
  await editor("add-main",null,{name:"New Main",memo:"  memo  ",primary:true,avatar:{type:"photo",dataUrl:${JSON.stringify(photo)}}},true);
  await editor("edit-p2-main",lib()[1].id,{name:"Renamed",memo:"edited",primary:true,avatar:{type:"preset",id:"ball_05"}},true);
  await editor("edit-p2-unset-main",lib()[1].id,{name:"Renamed",memo:"edited",primary:false,avatar:{type:"preset",id:"nope"}},true);
  await editor("edit-same-name-self",lib()[2].id,{name:lib()[2].name,memo:"x",primary:false,avatar:{type:"default",id:"default_silhouette"}},true);
  // delete
  const deletes=[];
  const del=async(label,id)=>{const keysBefore=Object.keys(localStorage);const before=lib();const ok=deletePlayerByIdV1(id,{confirmed:true});await wait(20);
    const newKeys=Object.keys(localStorage).filter(k=>!keysBefore.includes(k));deletes.push({label,id,ok,before,after:lib(),backups:newKeys.map(k=>({key:k,value:JSON.parse(localStorage.getItem(k))}))});};
  await del("delete-normal",lib()[3].id);
  const victim=lib()[0].id;
  const st=snapshot();st.currentGameSessionIdV104="g3-probe-session";st.gameEnded=false;st.currentGameRecordSaved=false;st.activeGameTypeV1="rotation";st.selectedRegisteredPlayer={1:null,2:victim};
  localStorage.setItem(inProgressMatchStorageKeyV1(),JSON.stringify({schemaVersion:1,savedAt:new Date().toISOString(),state:st,undoHistory:[]}));
  await del("delete-in-progress-participant",victim);
  localStorage.removeItem(inProgressMatchStorageKeyV1());
  result.steps=steps;result.deletes=deletes;
  return result;
})()`;

const runs = [];
let browser = "";
for (const lang of ["ja", "en", "zh-Hans"]) {
  const sd = seed({ synthetic: false, rich: false, lang });
  sd.script += `;try{localStorage.setItem("cueScore.language.v1",${JSON.stringify(lang)});}catch(e){}`;
  const app = await startApp({ lang, mode: "free", seedData: sd, freezeTime: true, watchdogMs: 300000, blockUrls: ["https://*"] });
  browser = app.version;
  try { runs.push(await app.evalJs(program(lang))); } finally { await app.close(); }
}
const fixture = { schemaVersion: 1, oracle: { kind: "public Build99 e755 player library / editor / delete / record list dates", indexSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "index.html"))).digest("hex"),
  browser, timezone: "Asia/Tokyo", frozenNowMillis: 1800000000000 }, runs };
fs.writeFileSync(out, JSON.stringify(fixture) + "\n");
console.log(JSON.stringify({ out, runs: runs.length, steps: runs[0].steps?.length, deletes: runs[0].deletes?.length, bytes: fs.statSync(out).size }));
