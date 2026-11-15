/* Polyscias SwiftUI core parity: expected results computed by the SHIPPED JavaScript (record-access-v1.js,
 * player-library-order-v1.js and functions extracted read-only from index.html) for synthetic data.
 * The Swift ports in ios/PolysciasCore are tested against the fixture written from this module
 * (tests/fixtures/polyscias-swiftui/core-parity.json). Nothing here changes a production source. */
import { createRequire } from "node:module";
import { read, extractFunction, matchClose, run, domain } from "./p2-source.mjs";

/* Date-time strings without an offset are local time in JavaScript; the fixture is generated and verified in one fixed zone
 * (the Swift test runs with the same TZ). Node applies a runtime TZ change to subsequent Date operations. */
export const PARITY_TIME_ZONE = "Asia/Tokyo";
process.env.TZ = PARITY_TIME_ZONE;

const require = createRequire(import.meta.url);
const recordAccess = require("../../record-access-v1.js");
const playerOrder = require("../../player-library-order-v1.js");

/* `const NAME = <expression>;` from index.html (object / array / call expressions). */
function extractConst(src, name) {
  const start = src.indexOf(`const ${name} =`);
  if (start < 0) throw new Error("const not found: " + name);
  const equals = src.indexOf("=", start);
  let open = equals + 1;
  while (/\s/.test(src[open])) open++;
  let end;
  if (src.startsWith("Object.freeze(", open)) end = matchClose(src, open + "Object.freeze".length);
  else if ("{[(".includes(src[open])) end = matchClose(src, open);
  else end = src.indexOf(";", open) - 1;
  if (end < 0) throw new Error("unbalanced const: " + name);
  return `const ${name} = ${src.slice(open, end + 1)};`;
}

export const players = [
  { id: "p_main", name: "Score 1", isPrimary: true, memo: "", avatar: { type: "preset", id: "male_03" } },
  { id: "p_two", name: "Score 2", memo: "", avatar: { type: "default", id: "default_silhouette" } },
  { id: "p_alice", name: "Alice", memo: "left", avatar: { type: "preset", id: "female_10" } },
  { id: "p_bob", name: "Bob", memo: "", avatar: { type: "photo", dataUrl: "data:image/png;base64,iVBORw0KGgo=" } },
  { id: "p_carol", name: "ＣＡＲＯＬ", memo: "", avatar: { type: "preset", id: "ball_cue" } },
  { id: "p_dan", name: "Dan", memo: "", avatar: { type: "preset", id: "animal_11" } },
  { id: "p_eve", name: "Eve", memo: "", avatar: { type: "preset", id: "flower_01" } }
];

const side = (name, score, goal, registeredPlayerId) => ({ name, score, goal, ...(registeredPlayerId === undefined ? {} : { registeredPlayerId }) });

/* Summary shape (the shape the Swift layer receives from the bridge: rulesEngine.ruleId is flattened to ruleId). */
export const records = [
  { id: "g_1", gameType: "9ball", endedAt: "2026-11-01T10:00:00.000Z", winner: 1, players: { 1: side("Score 1", 5, 5, "p_main"), 2: side("Score 2", 3, 5, "p_two") } },
  { id: "g_2", gameType: "nineBall", endedAt: "2026-11-02T10:00:00Z", winner: 2, players: { 1: side("alice", 2, 5), 2: side("Score 1", 5, 5, "p_main") } },
  { id: "g_3", gameType: "NINE-BALL", playedAt: "2026-11-03T09:30:00.000+09:00", winner: 1, players: { 1: side("Bob", 7, 7, "p_bob"), 2: side("ALICE", 1, 7) } },
  { id: "g_10", gameType: "10ball", endedAt: "2026-11-04T10:00:00.000Z", winner: 1, players: { 1: side("Score 2", 6, 6, "p_two"), 2: side("Dan", 4, 5) } },
  { id: "g_9", gameType: 10, endedAt: "2026-11-04T10:00:00.000Z", winner: 2, players: { 1: side("Score 2", 2, 6), 2: side("carol", 6, 6) } },
  { id: "g_11", gameType: "14-1", endedAt: "2026-11-05", winner: 1, players: { 1: side("Score 1", 100, 100, "p_main"), 2: side("Eve", 40, 75, "p_eve") } },
  { id: "g_12", gameType: "3C", endedAt: 1762500000000, winner: 0, players: { 1: side("Dan", 25, 25), 2: side("Bob", 25, 30, "p_bob") } },
  { id: "g_13", gameType: "carom", endedAt: "2026-11-06T08:00:00Z", winner: 2, players: { 1: side("Eve", 10, 25), 2: side("Score 1", 25, 25, "p_main") } },
  { id: "g_14", gameType: "Ｒｏｔａｔｉｏｎ", endedAt: "2026-11-07T08:00:00Z", winner: 1, players: { 1: side("Score 1", 120, 120, "p_main"), 2: side("Score 2", 90, 120, "p_two") } },
  { id: "g_15", disciplineId: "jpa9", endedAt: "2026-11-08T08:00:00Z", winner: 1, players: { 1: side("Alice", 38, 38), 2: side("Bob", 20, 31, "p_bob") } },
  { id: "g_16", ruleId: "jpa9ball", endedAt: "2026-11-09T08:00:00Z", winner: 2, players: { 1: side("Score 2", 10, 14, "p_two"), 2: side("Score 1", 14, 14, "p_main") } },
  { id: "g_17", gameType: "", disciplineId: "straightPool", endedAt: "2026-11-10T08:00:00Z", winner: 1, players: { 1: side("Score 1", 50, 50, "p_main"), 2: side("Dan", 12, 50) } },
  { id: "g_18", gameType: "rotation", endedAt: "not a date", playedAt: "2026-11-11T08:00:00Z", winner: 1, players: { 1: side("Score 1", 61, 61, "p_main"), 2: side("Eve", 30, 61) } },
  { id: "g_19", gameType: "rotation", endedAt: "not a date", winner: 2, players: { 1: side("Alice", 30, 61), 2: side("Score 2", 61, 61, "p_two") } },
  { id: "g_20", gameType: "9ball", startedAt: "2026-10-01T08:00:00Z", winner: 1, players: { 1: side("Score 1", 5, 5, "p_main"), 2: side("Bob", 1, 5) } },
  { id: "g_21", gameType: "9ball", createdAt: "2026-09-01T08:00:00Z", winner: 2, players: { 1: side("Dan", 1, 5), 2: side("Eve", 5, 5, "p_eve") } },
  { matchId: "m_22", gameType: "9ball", endedAt: "2026-10-15T08:00:00Z", winner: 1, players: { 1: side("Eve", 5, 5), 2: side("Dan", 4, 5) } },
  { id: "g_23", gameType: "10ball", endedAt: "2026-10-16T08:00:00Z", inProgress: true, winner: 1, players: { 1: side("Score 1", 3, 6, "p_main"), 2: side("Bob", 2, 6) } },
  { id: "g_24", gameType: "10ball", endedAt: "2026-10-17T08:00:00Z", status: "in-progress", winner: 1, players: { 1: side("Dan", 3, 6), 2: side("Score 2", 2, 6) } },
  { id: "g_25", gameType: "10ball", endedAt: "2026-10-18T08:00:00Z", completed: false, winner: 1, players: { 1: side("Alice", 3, 6), 2: side("Eve", 2, 6) } },
  { id: "g_26", gameType: "rotation", endedAt: "2026-10-19T08:00:00Z", winner: 1, players: { 1: side("Score 2", 120, 120, ""), 2: side("Dan", 1, 120) } },
  { id: "g_27", gameType: "rotation", endedAt: "2026-10-20T08:00:00", winner: 1, players: { 1: side("score 2", 120, 120), 2: side("Eve", 1, 90) } },
  { id: "g_28", gameType: "jpa9", endedAt: "2026/10/21 08:00", winner: 2, players: { 1: side("Bob", 20, 25), 2: side("Alice", 25, 25) } },
  { id: "g_29", gameType: "14-1", endedAt: "2026-10-22T08:00:00.123Z", winner: 1, players: { 1: side("Dan", 75, 75), 2: side("Score 1", 70, 75, "p_main") } },
  { id: "g_30", gameType: "3cushion", endedAt: "2026-10-23T08:00:00Z", winner: 2, players: { 1: side("Score 1", 20, 30, "p_main"), 2: side("Bob", 30, 30, "p_bob") } },
  { id: "g_31", gameType: "9ball", endedAt: "2026-10-24T08:00:00Z", winner: 1, players: { 1: side("Score 1", 5, 5, "p_main"), 2: side("Alice", 0, 5) } },
  { id: "g_32", gameType: "9ball", endedAt: "2026-10-25T08:00:00Z", winner: 2, players: { 1: side("Eve", "3", "5"), 2: side("Score 1", "5", "5", "p_main") } },
  { id: "g_33", gameType: "9ball", endedAt: "2026-10-26T08:00:00Z", winner: 1, players: { 1: side("Score 2", 5, 5, "p_two"), 2: side("Eve", 2, 5) } },
  { id: "a_33", gameType: "9ball", endedAt: "2026-10-26T08:00:00Z", winner: 1, players: { 1: side("Score 2", 5, 5, "p_two"), 2: side("Eve", 3, 5) } }
];

export const dateValues = [
  "2026-11-01T10:00:00.000Z", "2026-11-02T10:00:00Z", "2026-11-03T09:30:00.000+09:00", "2026-11-05",
  1762500000000, "2026-10-20T08:00:00", "2026/10/21 08:00", "2026-10-22T08:00:00.123Z", "not a date", "", null,
  "2026-11-14T24:00:00Z", "2026-11"
];

export const searchQueries = ["", "score", "SCORE 1", " ali ", "ｃａｒｏｌ", "zzz", "e"];

const toRaw = record => {
  const { ruleId, ...rest } = record;
  return ruleId === undefined ? { ...rest } : { ...rest, rulesEngine: { ruleId } };
};

export function computeParity() {
  const src = read("index.html");
  const rawRecords = records.map(toRaw);

  /* history list: recordDisciplineV2 + filteredMatchRecordsV31 with the History-tab state (no month / category / season / search) */
  const historyContext = run(
    [
      "let recordsActiveFilterV31='all',recordsSearchQueryV31='',recordsCategoryFilterV38='',recordsSeasonFilterV38='',recordsDisciplineV2='all';",
      "function readMatchRecords(){return [];}",
      extractFunction(src, "recordDisciplineV2"),
      extractFunction(src, "normalizeRecordSearchTextV31"),
      extractFunction(src, "formatRecordListDate"),
      extractFunction(src, "filteredMatchRecordsV31"),
      "globalThis.__history=(records,discipline)=>{recordsDisciplineV2=discipline;return filteredMatchRecordsV31(records).filtered.map(r=>String(r.id||r.matchId||''));};",
      "globalThis.__discipline=record=>recordDisciplineV2(record);"
    ].join("\n"),
    { window: { recordsSpecificMonthV34: null } }
  );

  const policy = isPro => recordAccess.createRecordPolicy(() => isPro);
  const idOf = record => String(record.id || record.matchId || "");

  /* player identity / order: recordsForRegisteredPlayer + historicalPlayerProfileV1 + orderPlayers */
  const identityContext = isPro => run(
    [
      "const DEFAULT_PLAYER_AVATAR_V4=Object.freeze({type:'default',id:'default_silhouette'});",
      "let __records=[],__players=[];",
      "function readMatchRecords(){return __records.slice();}",
      "function readPlayerLibrary(){return __players.slice();}",
      extractFunction(src, "recordsForRegisteredPlayer"),
      extractFunction(src, "historicalPlayerProfileV1"),
      "globalThis.__set=(records,players)=>{__records=records;__players=players;};",
      "globalThis.__recordsFor=player=>recordsForRegisteredPlayer(player);",
      "globalThis.__profile=(data,players)=>historicalPlayerProfileV1(data,players);"
    ].join("\n"),
    { window: { CueScoreRecordAccess: policy(isPro) } }
  );

  const playerOrderFor = isPro => {
    const context = identityContext(isPro);
    context.__set(rawRecords, players);
    const ordered = playerOrder.orderPlayers(players, player => context.__recordsFor(player));
    const latest = Object.fromEntries(players.map(player => [player.id, playerOrder.latestCompletedMatchTime(context.__recordsFor(player))]));
    return { order: ordered.map(player => player.id), latest };
  };

  const profileContext = identityContext(false);
  const profiles = rawRecords.map(record => [1, 2].map(n => {
    const profile = profileContext.__profile(record.players[n], players);
    return players.some(player => player === profile) ? profile.id : null;
  }));

  /* avatar source: normalizePlayerAvatarV2 + playerAvatarSourceV2 with the shipped preset registry */
  const avatarContext = run(
    [
      extractConst(src, "DEFAULT_PLAYER_AVATAR_ID_V4"),
      extractConst(src, "DEFAULT_PLAYER_AVATAR_SOURCE_V4"),
      extractConst(src, "DEFAULT_PLAYER_AVATAR_V4"),
      extractConst(src, "PLAYER_AVATAR_CATEGORY_V5"),
      extractConst(src, "PLAYER_AVATAR_PRESETS_V5"),
      extractConst(src, "PLAYER_AVATAR_BY_ID_V5"),
      extractFunction(src, "normalizePlayerAvatarV2"),
      extractFunction(src, "playerAvatarSourceV2"),
      "globalThis.__avatar=player=>playerAvatarSourceV2(player);",
      "globalThis.__presetIds=()=>PLAYER_AVATAR_PRESETS_V5.map(item=>item.id);"
    ].join("\n"),
    { window: { cueT: key => key } }
  );

  /* race label: the inline expression in renderMatchRecords (asserted to still be present in the source) */
  const raceLabel = record => {
    const goal1 = Number(record.players?.[1]?.goal) || 0, goal2 = Number(record.players?.[2]?.goal) || 0;
    return goal1 === goal2 ? `Race to ${goal1}` : `Race ${goal1}/${goal2}`;
  };

  const disciplines = ["all", "9ball", "10ball", "rotation", "straightPool", "jpa9", "threeCushion"];
  const freeEligible = policy(false).getEligibleRecords(rawRecords);
  const proEligible = policy(true).getEligibleRecords(rawRecords);

  return {
    generatedFrom: {
      recordAccess: "record-access-v1.js",
      playerOrder: "player-library-order-v1.js",
      indexFunctions: ["recordDisciplineV2", "filteredMatchRecordsV31", "recordsForRegisteredPlayer", "historicalPlayerProfileV1", "normalizePlayerAvatarV2", "playerAvatarSourceV2"],
      freeLimit: recordAccess.FREE_LIMIT,
      identityLocale: domain.IDENTITY_LOCALE,
      sortLocale: domain.SORT_LOCALE,
      timeZone: PARITY_TIME_ZONE,
      note: "Engine-divergent date strings (for example day overflow such as 2026-02-31, where V8 and JavaScriptCore differ) are intentionally not part of the fixture."
    },
    input: { players, records, dateValues, searchQueries },
    expected: {
      dateTimes: dateValues.map(value => { const time = new Date(value).getTime(); return Number.isFinite(time) ? time : null; }),
      disciplines: rawRecords.map(record => historyContext.__discipline(record)),
      eligible: { free: freeEligible.map(idOf), pro: proEligible.map(idOf) },
      history: {
        free: Object.fromEntries(disciplines.map(d => [d, historyContext.__history(freeEligible, d)])),
        pro: Object.fromEntries(disciplines.map(d => [d, historyContext.__history(proEligible, d)]))
      },
      playerOrder: { free: playerOrderFor(false), pro: playerOrderFor(true) },
      profiles,
      raceLabels: rawRecords.map(raceLabel),
      search: Object.fromEntries(searchQueries.map(query => {
        const normalized = query.trim().toLocaleLowerCase(domain.IDENTITY_LOCALE);
        return [query, players.filter(player => !normalized || player.name.toLocaleLowerCase(domain.IDENTITY_LOCALE).includes(normalized)).map(player => player.id)];
      })),
      avatarSources: Object.fromEntries(players.map(player => [player.id, avatarContext.__avatar(player)])),
      presetAvatarSources: Object.fromEntries(avatarContext.__presetIds().map(id => [id, avatarContext.__avatar({ avatar: { type: "preset", id } })]))
    }
  };
}
