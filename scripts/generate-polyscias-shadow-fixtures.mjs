/*
 * Polyscias D3 shadow oracle generator.
 *
 * This boots the shipped Web application in an isolated headless browser and
 * calls its real scoring/save/restore functions.  It writes test fixtures
 * only; it never connects the Swift candidate to product storage.
 *
 * Usage (the browser must be an isolated build with a throw-away profile, never
 * the everyday Chrome app or profile):
 *   CHROME=<chrome-headless-shell> node scripts/generate-polyscias-shadow-fixtures.mjs [--out <file>]
 * `--out` writes a reproduction copy elsewhere so it can be compared with the
 * committed fixture without overwriting it.
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

if (!process.env.CHROME) {
  console.error("CHROME must point to an isolated headless browser (for example Playwright's chrome-headless-shell); the everyday Chrome app is not used.");
  process.exit(2);
}
const { startApp, seed } = await import("../tests/browser/p2-browser-kit.mjs");

const root = path.resolve(import.meta.dirname, "..");
const outFlag = process.argv.indexOf("--out");
const output = outFlag > 0 && process.argv[outFlag + 1]
  ? path.resolve(process.argv[outFlag + 1])
  : path.join(root, "tests/fixtures/shadow/web-oracle.json");
const source = fs.readFileSync(path.join(root, "index.html"));
const sourceSha256 = crypto.createHash("sha256").update(source).digest("hex");

const scenarios = [
  {
    id: "9-ball-score-safety-foul-undo-save-resume",
    discipline: "nineBall",
    goals: [3, 3],
    operations: [
      { kind: "pocket", value: 1 }, { kind: "safety" }, { kind: "switch" },
      { kind: "foul" }, { kind: "switch" }, { kind: "pocket", value: 9 },
      { kind: "undo" }, { kind: "persistRestore" }
    ]
  },
  {
    id: "10-ball-early-spot-foul-undo-save-resume",
    discipline: "tenBall",
    goals: [3, 3],
    operations: [
      { kind: "pocket", value: 10 }, { kind: "pocket", value: 1 },
      { kind: "foul" }, { kind: "switch" }, { kind: "undo" },
      { kind: "persistRestore" }
    ]
  },
  {
    id: "rotation-ball-number-safety-foul-undo-save-resume",
    discipline: "rotation",
    goals: [120, 120],
    operations: [
      { kind: "pocket", value: 1 }, { kind: "pocket", value: 5 },
      { kind: "safety" }, { kind: "switch" }, { kind: "foul" },
      { kind: "switch" }, { kind: "undo" }, { kind: "persistRestore" }
    ]
  },
  {
    id: "14-1-rerack-foul-undo-save-resume",
    discipline: "straightPool",
    goals: [100, 100],
    operations: [
      ...Array.from({ length: 14 }, (_, index) => ({ kind: "pocket", value: index + 1 })),
      { kind: "foul" }, { kind: "switch" }, { kind: "undo" },
      { kind: "persistRestore" }
    ]
  },
  {
    id: "jpa9-dead-ball-nine-undo-save-resume",
    discipline: "jpa9Ball",
    goals: [38, 38],
    operations: [
      { kind: "pocket", value: 1 }, { kind: "jpaDead" },
      { kind: "pocket", value: 9 }, { kind: "undo" },
      { kind: "safety" }, { kind: "switch" }, { kind: "persistRestore" }
    ]
  },
  {
    id: "3-cushion-run-inning-undo-save-resume",
    discipline: "threeCushion",
    goals: [25, 25],
    operations: [
      { kind: "carom" }, { kind: "carom" }, { kind: "caromSwitch" },
      { kind: "carom" }, { kind: "undo" }, { kind: "persistRestore" }
    ]
  }
];

const pageProgram = specs => `(async()=>{
  const specs=${JSON.stringify(specs)};
  const pair=value=>[Number(value?.[1]||0),Number(value?.[2]||0)];
  const cleanJournal=()=>commonEventJournalV72.map(entry=>({status:String(entry?.status||""),type:String(entry?.event?.type||"")}));
  const norm=()=>{
    const s=snapshot();
    const rackState=s.activeGameTypeV1==="tenBall"?s.tenBallStateV1:s.activeGameTypeV1==="nineBall"?s.nineBallStateV1:null;
    const foulState=rackState?.consecutiveFouls||(s.activeGameTypeV1==="rotation"?s.rotationStateV1?.consecutiveFouls:s.activeGameTypeV1==="straightPool"?s.straightPoolStateV1?.consecutiveFouls:{1:0,2:0});
    return {
      discipline:s.activeGameTypeV1,current:Number(s.current),startingPlayer:Number(s.startingPlayer),
      goals:pair(s.goals),rack:Number(s.rack),inning:Number(s.inning),scores:pair(s.scores),rackScores:pair(s.rackScores),
      currentRun:pair(s.currentRun),maxRun:pair(s.maxRun),safety:pair(s.safety),fouls:pair(s.fouls),misses:pair(s.misses),
      usedBalls:[...(s.usedBalls||[])].map(Number).sort((a,b)=>a-b),rackEnded:Boolean(s.rackEnded),foulLocked:Boolean(s.foulLocked),
      nextBreakPlayer:Number(s.nextBreakPlayer),consecutiveFouls:pair(foulState),ballInHandFor:rackState?.ballInHandFor==null?null:Number(rackState.ballInHandFor),
      rackResultCount:Number(rackState?.rackResults?.length||0),spotEventCount:Number((s.tenBallStateV1?.spotEvents||[]).length),
      rackCycle:Number(s.straightPoolStateV1?.rackCycle||1),rerackEventCount:Number((s.straightPoolStateV1?.rerackEvents||[]).length),
      deadBalls:[...(s.deadBallsV1||[])].map(Number).sort((a,b)=>a-b),deadEventCount:Number((s.jpaDeadEventsV1||[]).length),
      threeCurrentRun:Number(s.threeCushionStateV1?.currentRun||0),threeCurrentInning:Number(s.threeCushionStateV1?.currentInning||1),
      threeCompletedTurns:pair(s.threeCushionStateV1?.completedTurns),threeHighRun:pair(s.threeCushionStateV1?.highRun),
      threeInningRowCount:Number((s.threeCushionStateV1?.innings||[]).length),
      eventTypes:(s.commonEventsV7||[]).map(event=>String(event.type||"")),journal:cleanJournal(),undoDepth:undoHistory.length
    };
  };
  const reset=spec=>{
    const b=snapshot();
    Object.assign(b,{
      activeGameTypeV1:spec.discipline,jpa9SkillLevelsV1:{1:5,2:5},deadBallsV1:[],jpaLastPocketV1:null,jpaDeadEventsV1:[],
      nineBallSettingsV1:{breakRule:"winner",threeFoul:true,pushOut:false,illegalBreak:true,recordMode:"detail",nineOnFoot:false,breakBox:false},
      nineBallStateV1:{consecutiveFouls:{1:0,2:0},ballInHandFor:null,initialBreaker:1,rackResults:[]},
      tenBallSettingsV1:{breakRule:"winner",threeFoul:true,pushOut:false,illegalBreak:true,recordMode:"detail",breakBox:false},
      tenBallStateV1:{consecutiveFouls:{1:0,2:0},ballInHandFor:null,initialBreaker:1,rackResults:[],spotEvents:[]},
      rotationStateV1:{consecutiveFouls:{1:0,2:0}},
      straightPoolSettingsV1:{threeFoul:true,openingBreak:false,recordMode:"detail"},
      straightPoolStateV1:{consecutiveFouls:{1:0,2:0},openingBreaker:null,phase:"playing",rackCycle:1,spotEvents:[],rerackEvents:[],openingBreakEvents:[]},
      threeCushionSettingsV1:{variant:"threeCushion",drawAt25:true},
      threeCushionStateV1:{currentRun:0,currentInning:1,startingPlayer:1,completedTurns:{1:0,2:0},highRun:{1:0,2:0},innings:[]},
      current:1,startingPlayer:1,goals:{1:spec.goals[0],2:spec.goals[1]},rack:1,inning:1,scores:{1:0,2:0},rackScores:{1:0,2:0},
      breakCount:{1:1,2:0},currentRun:{1:0,2:0},maxRun:{1:0,2:0},safety:{1:0,2:0},fouls:{1:0,2:0},misses:{1:0,2:0},
      usedBalls:[],rows:[],rackEnded:false,foulLocked:false,forceNewRow:true,gameEnded:false,gameSetDismissed:false,reviewMode:false,nextBreakPlayer:1,
      currentGameRecordSaved:false,currentGameRecordIdV100:null,currentGameSessionIdV104:"shadow-session",currentGameStartedAt:"2027-01-15T08:00:00.000Z",
      selectedRegisteredPlayer:{1:null,2:null},currentMatchCategoryV38:"",currentMatchSeasonV38:"",recordingModeV611:"detail",
      currentGameReflectionV840:{mood:"",mental:[],technicalNote:"",nextFocus:"",freeMemo:""},
      currentPlayerReflectionsV841:{1:{mood:"",mental:[],technicalNote:"",nextFocus:"",freeMemo:""},2:{mood:"",mental:[],technicalNote:"",nextFocus:"",freeMemo:""}},
      analysisEventsV60:[],analysisEventSequenceV60:0,commonEventsV7:[],commonEventSequenceV7:0,commonEventJournalV72:[],
      commonEventJournalSequenceV72:0,commonEventIdentitySequenceV72:0,undoOperationSequenceV72:0,
      pendingBreakPlayerV61:null,pendingBreakRackV61:null,pendingBreakResultV695:null,pendingBreakPushOutV695:false,pendingBreakBallsV696:[],
      pendingBreakNoInV702:false,pendingBreakPreFoulV1:false,pendingBreakScratchV696:false,pendingBreakIllegalV696:false,pendingSafetyV62:null,pendingFoulV63:null,
      turnLockReasonV62:null,pushOutStateV730:null,pushOutInputBallsV730:[],pushOutInputScratchV730:false,breakUndoRestoreV697:null,
      pendingBreakStartsNextRackV1:false,rackBreakPromptQueuedV1:false
    });
    restore(b);undoHistory=[];app.classList.add("pro-game-mode");updateGame();
  };
  const apply=op=>{
    if(op.kind==="pocket")pocketBall(op.value);
    else if(op.kind==="switch")switchPlayer();
    else if(op.kind==="safety")safetyEvent();
    else if(op.kind==="foul")foulEvent();
    else if(op.kind==="undo")undo();
    else if(op.kind==="jpaDead")markLastJPA9BallDeadV1();
    else if(op.kind==="carom")addThreeCushionPointV1();
    else if(op.kind==="caromSwitch")switchThreeCushionPlayerV1();
  };
  const out=[];
  for(const spec of specs){
    reset(spec);const trace=[{step:"initial",state:norm()}];let saved=null;
    for(let index=0;index<spec.operations.length;index++){
      const op=spec.operations[index];
      if(op.kind==="persistRestore"){
        persistInProgressMatchV1();
        const raw=localStorage.getItem(inProgressMatchStorageKeyV1());
        const payload=JSON.parse(raw);
        const before=JSON.stringify(norm());
        const accepted=readInProgressMatchV1();
        restore(accepted.state);undoHistory=JSON.parse(JSON.stringify(accepted.undoHistory||[]));updateGame();
        saved={schemaVersion:Number(payload.schemaVersion),stateFieldCount:Object.keys(payload.state).length,persistedUndoDepth:payload.undoHistory.length,
          readAccepted:Boolean(accepted),restoredEqual:before===JSON.stringify(norm())};
      }else apply(op);
      trace.push({step:String(index+1)+":"+op.kind+(op.value==null?"":"("+op.value+")"),state:norm()});
    }
    out.push({...spec,trace,saved});
  }
  return out;
})()`;

async function getGameplayOracle() {
  const app = await startApp({ mode: "free", seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 360000 });
  try {
    return await app.evalJs(pageProgram(scenarios));
  } finally {
    await app.close();
  }
}

async function getBoundaryAndBackupOracle() {
  const app = await startApp({ mode: "free", seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 240000 });
  try {
    return await app.evalJs(`(()=>{
      const player=(id,name)=>({id,name,avatar:{type:"default",id:"default_silhouette"}});
      const record=id=>({id,gameType:"rotation",players:{1:{name:"A",score:1},2:{name:"B",score:0}}});
      const cases={
        schema1:{format:"cuescore-apps-backup",schemaVersion:1,players:[player("p1","A")],matchRecords:[record("m1")]},
        schema2:{format:"cuescore-apps-backup",schemaVersion:2,players:[player("p1","A")],matchRecords:[record("m1")],matchCategories:[{id:"free",name:"Free"}],matchSeasons:[{id:"s1",name:"2026"}]},
        legacy:{format:"rotation-scoreboard-backup",schemaVersion:1,players:[player("p1","A")],matchRecords:[record("m1")]},
        unknownSchema:{format:"cuescore-apps-backup",schemaVersion:3,players:[player("p1","A")],matchRecords:[record("m1")]},
        duplicatePlayers:{format:"cuescore-apps-backup",schemaVersion:2,players:[player("p1","A"),player("p1","B")],matchRecords:[record("m1")]},
        duplicateRecords:{format:"cuescore-apps-backup",schemaVersion:2,players:[player("p1","A")],matchRecords:[record("m1"),record("m1")]}
      };
      const backupMatrix=Object.entries(cases).map(([id,value])=>{let migrated=null,error=null;const valid=window.cueScoreValidateBackup(value);try{const x=window.cueScoreMigrateBackupToCanonicalV170(value);migrated={schemaVersion:x.schemaVersion,players:x.players.length,records:x.matchRecords.length,hasCategories:Array.isArray(x.matchCategories),hasSeasons:Array.isArray(x.matchSeasons)}}catch(e){error=String(e.message)}return{id,valid,migrated,error}});
      const keys=["shadow.players","shadow.records","shadow.categories","shadow.seasons"];
      keys.forEach(key=>localStorage.setItem(key,"[]"));
      window.CueScoreRestoreSafetyV160.performTransaction(keys,[[keys[0],[{id:"p1"}]],[keys[1],[{id:"m1"}]]]);
      const transactionSuccess=keys.map(key=>localStorage.getItem(key));
      keys.forEach(key=>localStorage.setItem(key,"[]"));
      const originalSet=Storage.prototype.setItem;let writes=0,rollbackError=null;
      Storage.prototype.setItem=function(key,value){writes++;if(writes===2)throw new DOMException("quota","QuotaExceededError");return originalSet.call(this,key,value)};
      try{window.CueScoreRestoreSafetyV160.performTransaction(keys,[[keys[0],[{id:"p1"}]],[keys[1],[{id:"m1"}]]])}catch(e){rollbackError={rollbackVerified:Boolean(e.restoreRollbackVerified),dataUnchanged:Boolean(e.restoreDataUnchanged),quota:window.CueScoreRestoreSafetyV160.isQuotaExceededError(e)}}finally{Storage.prototype.setItem=originalSet}
      const transactionAfterRollback=keys.map(key=>localStorage.getItem(key));keys.forEach(key=>localStorage.removeItem(key));
      const base=snapshot();
      const mk=(over={})=>({schemaVersion:1,savedAt:"2027-01-15T08:00:00.000Z",state:{...base,currentGameSessionIdV104:"s",gameEnded:false,currentGameRecordSaved:false,activeGameTypeV1:"rotation",...over},undoHistory:[]});
      const validatePayload=payload=>{localStorage.setItem(inProgressMatchStorageKeyV1(),JSON.stringify(payload));const accepted=Boolean(readInProgressMatchV1());const remains=localStorage.getItem(inProgressMatchStorageKeyV1())!==null;return{accepted,remains}};
      /* Corrupted bytes go through the app's own reader (not a bare JSON.parse), so the result reflects the shipped rejection path. */
      const validateRaw=raw=>{localStorage.setItem(inProgressMatchStorageKeyV1(),raw);const accepted=Boolean(readInProgressMatchV1());const remains=localStorage.getItem(inProgressMatchStorageKeyV1())!==null;return{accepted,remains}};
      const inProgressMatrix={valid:validatePayload(mk()),unknownSchema:validatePayload({...mk(),schemaVersion:2}),unknownDiscipline:validatePayload(mk({activeGameTypeV1:"unknown"})),finished:validatePayload(mk({gameEnded:true})),saved:validatePayload(mk({currentGameRecordSaved:true})),missingSession:validatePayload(mk({currentGameSessionIdV104:null})),malformedJson:validateRaw("{")};
      localStorage.removeItem(inProgressMatchStorageKeyV1());
      restore({...base,currentGameSessionIdV104:"shadow-session",gameEnded:false,currentGameRecordSaved:false,activeGameTypeV1:"rotation"});undoHistory=[];app.classList.add("pro-game-mode");for(let i=0;i<305;i++)saveAndDo(()=>{});persistInProgressMatchV1();const bounded=JSON.parse(localStorage.getItem(inProgressMatchStorageKeyV1()));
      /* In-progress write failure: the previously saved bytes must survive a quota error and the app must not throw. */
      const keptRaw=localStorage.getItem(inProgressMatchStorageKeyV1());
      saveAndDo(()=>{});
      const setBefore=Storage.prototype.setItem;let persistThrew=false;
      Storage.prototype.setItem=function(){throw new DOMException("quota","QuotaExceededError")};
      try{persistInProgressMatchV1()}catch(_){persistThrew=true}finally{Storage.prototype.setItem=setBefore}
      const persistWriteFailure={threw:persistThrew,previousBytesKept:localStorage.getItem(inProgressMatchStorageKeyV1())===keptRaw};
      localStorage.removeItem(inProgressMatchStorageKeyV1());
      return {backupMatrix,transactionSuccess,rollbackError,transactionAfterRollback,inProgressMatrix,persistWriteFailure,undoBounds:{runtime:undoHistory.length,persisted:bounded.undoHistory.length},malformedJsonRejected:!inProgressMatrix.malformedJson.accepted&&!inProgressMatrix.malformedJson.remains};
    })()`);
  } finally {
    await app.close();
  }
}

async function entitlement(mode) {
  const app = await startApp({ mode, seedData: seed({ synthetic: false, rich: false }), freezeTime: true, watchdogMs: 180000 });
  try {
    return await app.evalJs(`(()=>({isPro:Boolean(window.CueScoreEntitlement?.isPro?.()),backup:Boolean(window.CueScoreFeatureAccess?.canUse("backup")),csvExport:Boolean(window.CueScoreFeatureAccess?.canUse("csvExport")),productId:document.documentElement.innerHTML.includes("com.takaakimailboxstar.cuescoreapps.pro")}))()`);
  } finally {
    await app.close();
  }
}

const gameplay = await getGameplayOracle();
const contracts = await getBoundaryAndBackupOracle();
const entitlementMatrix = { free: await entitlement("free"), pro: await entitlement("pro") };
const fixture = {
  schemaVersion: 1,
  generatedAt: "2026-12-09T00:00:00+09:00",
  oracle: { file: "index.html", sha256: sourceSha256, owner: "Web", swiftWritesProductStorage: false },
  gameplay,
  contracts,
  entitlementMatrix
};
fs.mkdirSync(path.dirname(output), { recursive: true });
fs.writeFileSync(output, JSON.stringify(fixture, null, 2) + "\n");
console.log(JSON.stringify({ output, scenarios: gameplay.length, sourceSha256, undoBounds: contracts.undoBounds, entitlementMatrix }, null, 2));
