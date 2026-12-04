/* Polyscias full-native Gate3 (resume 2026-11-27) oracle: CueScore Match Sharing v1 from the public e755 modules loaded as their own UMD
 * modules in node (match-sharing-validation / adapters / format / persistence / player-drafts / transaction / sender / receiver, vendor fflate
 * 0.8.3 + qrcodegen 1.8.0). Synthetic records only (the 49-record Gate3 seed + mutations).
 *   node scripts/generate-polyscias-sharing-oracle.cjs <e755 root> <seed json> <out json> */
const fs = require("fs"), path = require("path"), nodeCrypto = require("crypto");
globalThis.window = { cueT: key => key };
const root = process.argv[2];
const req = name => require(path.join(root, name));
const validation = req("match-sharing-validation-v1.js"), adapters = req("match-sharing-adapters-v1.js"), format = req("match-sharing-format-v1.js");
const persistence = req("match-sharing-persistence-v1.js"), drafts = req("match-sharing-player-drafts-v1.js"), transaction = req("match-sharing-transaction-v1.js");
const sender = req("match-sharing-sender-v1.js"), receiver = req("match-sharing-receiver-v1.js"), fflate = req("vendor/fflate-0.8.3.js");
const seed = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
const clone = v => JSON.parse(JSON.stringify(v));
const uuid = i => { const h = nodeCrypto.createHash("sha256").update("polyscias-share-" + i).digest("hex"); return `${h.slice(0, 8)}-${h.slice(8, 12)}-4${h.slice(13, 16)}-${"89ab"[parseInt(h[16], 16) % 4]}${h.slice(17, 20)}-${h.slice(20, 32)}`; };
const codeOf = e => (e && e.code) || (e && e.name) || String(e);
const rows = q => { const out = []; for (let y = 0; y < q.size; y++) { let s = ""; for (let x = 0; x < q.size; x++) s += q.getModule(x, y) ? "1" : "0"; out.push(s); } return out; };

(async () => {
  // 1. records -> logical / compact / payload / QR / decode
  const records = clone(seed.records);
  const variants = [];
  records.forEach((r, i) => variants.push({ name: r.id, record: r }));
  const mutate = (name, base, fn) => { const r = clone(base); fn(r); variants.push({ name, record: r }); };
  const byType = t => records.find(r => r.gameType === t);
  mutate("demo-like-memo", byType("nineBall"), r => { r.players[1].memo = "secret"; r.players[1].avatar = { type: "photo" }; r.category = "c"; });
  mutate("no-progress", byType("tenBall"), r => { delete r.progress; });
  mutate("string-winner", byType("rotation"), r => { r.winner = String(r.winner); });
  mutate("loss-result", byType("rotation"), r => { r.result = "loss"; });
  mutate("no-endedAt", byType("rotation"), r => { delete r.endedAt; });
  mutate("draw-3c", byType("threeCushion"), r => { r.result = "draw"; r.winner = 0; if (r.threeCushion) delete r.threeCushion.draw; });
  mutate("jpa9-legacy-type", byType("jpa9Ball"), r => { r.gameType = "jpa9"; });
  mutate("long-name", byType("nineBall"), r => { r.players[2].name = "x".repeat(101); });
  mutate("negative-score", byType("nineBall"), r => { r.players[1].score = -1; });
  mutate("no-events-analysis-only", byType("tenBall"), r => { r.eventLog = { events: [] }; r.analysis = { events: (r.eventLog && r.eventLog.events) || [], summary: { schemaVersion: 2, eventCount: 3, players: { 1: { safety: { total: 2, success: "1" }, foul: { total: null } }, 2: {} } } }; });
  mutate("extra-event-fields", records.find(r => r.eventLog && r.eventLog.events && r.eventLog.events.length), r => { r.eventLog.events = r.eventLog.events.map(e => ({ ...e, category: "x", undoMeta: 1 })); });
  mutate("unknown-event-type", records.find(r => r.eventLog && r.eventLog.events && r.eventLog.events.length), r => { r.eventLog.events.push({ sequence: 99, type: "mystery", rack: 1, inning: 1, player: 1 }); });
  mutate("huge-events", byType("straightPool"), r => { r.eventLog = { events: Array.from({ length: 900 }, (_, i) => ({ sequence: i, type: "ball_pocketed", rack: 1 + (i >> 4), inning: i, player: 1 + (i % 2), ball: 1 + (i % 15), points: 1, pocketCount: 1 })) }; });
  const recordCases = [];
  for (const [i, v] of variants.entries()) {
    const sharedMatchId = uuid(i);
    const c = { name: v.name, record: v.record, sharedMatchId };
    try {
      const logical = adapters.buildSharedMatchV1(clone(v.record), { sharedMatchId });
      c.logical = logical;
      c.compact = format.stableStringify(adapters.compactSharedMatchV1(logical));
      try {
        const payload = await format.encodeSharedMatchV1(logical, sender.runtimeCodec);
        c.payload = payload;
        try { const q = sender.createQr(payload); c.qr = { version: q.version, size: q.size, mask: q.matrix.mask, rows: rows(q.matrix) }; } catch (e) { c.qrError = codeOf(e); }
        c.decoded = await format.decodeSharedMatchV1(payload, sender.runtimeCodec);
      } catch (e) { c.encodeError = codeOf(e); }
    } catch (e) { c.buildError = codeOf(e); }
    try { sender.assertSenderEligible(clone(v.record)); c.senderEligible = true; } catch (e) { c.senderEligible = codeOf(e); }
    recordCases.push(c);
  }

  // 2. bad packets through decodeScannedPayload (receiver)
  const good = recordCases.find(c => c.payload && c.qr);
  const goodBytes = format.base45Decode(good.payload.slice(5));
  const sha = b => new Uint8Array(nodeCrypto.createHash("sha256").update(b).digest());
  const envelopeOf = (plainText, { version = 1, comp = 1, declared, raw } = {}) => {
    const plain = raw || new TextEncoder().encode(plainText);
    const compressed = fflate.deflateSync(plain, { level: 9 });
    const header = new Uint8Array(10); header.set([0x43, 0x53, 0x4d, 0x31]); header[4] = version; header[5] = comp;
    const n = declared ?? plain.length; header[6] = (n >>> 24) & 255; header[7] = (n >>> 16) & 255; header[8] = (n >>> 8) & 255; header[9] = n & 255;
    const out = new Uint8Array(10 + 32 + compressed.length); out.set(header); out.set(sha(compressed), 10); out.set(compressed, 42); return out;
  };
  const p = bytes => "CSM1:" + format.base45Encode(bytes);
  const compactGood = JSON.parse(good.compact);
  const withCompact = fn => { const c = clone(compactGood); fn(c); return p(envelopeOf(JSON.stringify(c))); };
  const flip = (bytes, at) => { const b = Uint8Array.from(bytes); b[at] ^= 0x5a; return b; };
  const bad = [
    ["not-prefix", "HELLO"], ["empty", ""], ["prefix-only", "CSM1:"], ["base45-bad-char", "CSM1:abc"], ["base45-len-mod3", "CSM1:AAAA"],
    ["base45-overflow", "CSM1:::::::"], ["truncated", p(goodBytes.slice(0, 30))], ["bad-magic", p(flip(goodBytes, 0))],
    ["version-2", p(Uint8Array.from(goodBytes, (v, i) => i === 4 ? 2 : v))], ["compression-2", p(Uint8Array.from(goodBytes, (v, i) => i === 5 ? 2 : v))],
    ["digest-mismatch", p(flip(goodBytes, goodBytes.length - 1))], ["declared-huge", p(Uint8Array.from(goodBytes, (v, i) => i === 6 ? 0x7f : v))],
    ["declared-one", p(Uint8Array.from(goodBytes, (v, i) => i === 6 || i === 7 || i === 8 ? 0 : i === 9 ? 1 : v))],
    ["declared-longer", p(envelopeOf(good.compact, { declared: new TextEncoder().encode(good.compact).length + 7 }))],
    ["declared-shorter", p(envelopeOf(good.compact, { declared: new TextEncoder().encode(good.compact).length - 5 }))],
    ["not-json", p(envelopeOf("not json at all"))], ["bad-utf8", p(envelopeOf("", { raw: Uint8Array.from([0x7b, 0xff, 0xfe, 0x7d]) }))],
    ["bom-json", p(envelopeOf("", { raw: Uint8Array.from([0xef, 0xbb, 0xbf, ...new TextEncoder().encode(good.compact)]) }))],
    ["compact-bad-m", withCompact(c => { c.m = "XYZ"; })], ["compact-game-9", withCompact(c => { c.g = 9; })],
    ["compact-forbidden-memo", withCompact(c => { c.d = { ...(c.d || {}), memo: "x" }; })], ["compact-bad-event", withCompact(c => { c.ev = [[1, 99, 1, 1, 1, []]]; })],
    ["compact-event-len", withCompact(c => { c.ev = [[1, 4, 1, 1]]; })], ["compact-bad-player", withCompact(c => { c.p = [c.p[0]]; })],
    ["compact-dates-swapped", withCompact(c => { const s = c.s; c.s = c.e + 1000; c.e = s; })], ["compact-bad-uuid", withCompact(c => { c.i = "not-a-uuid"; })],
    ["compact-version-2", withCompact(c => { c.v = 2; })], ["compact-draw-winner", withCompact(c => { c.r = 0; c.w = 1; })],
    ["compact-ev-object", withCompact(c => { c.ev = { a: 1 }; })], ["compact-ae-string", withCompact(c => { c.ae = "x"; })],
    ["compact-generic-event", withCompact(c => { c.ev = [[5, "custom_type", 1, 2, 1, { note: "n", extra: [1, 2] }]]; })],
    ["oversize-text", "CSM1:" + "0".repeat(5000)], ["duplicate", good.payload],
  ];
  const badCases = [];
  for (const [name, payload] of bad) {
    const records = name === "duplicate" ? [{ ...clone(good.record), sharedMatchId: good.sharedMatchId }] : [];
    const out = { name, payload, records };
    try { const r = await receiver.decodeScannedPayload({ payload, records }); out.ok = true; out.logical = r.logicalMatch; } catch (e) { out.error = codeOf(e); }
    try { out.formatDecode = await format.decodeSharedMatchV1(payload, sender.runtimeCodec); } catch (e) { out.formatError = codeOf(e); }
    badCases.push(out);
  }

  // 3. import transaction (in-memory store, fixed factories)
  const importCases = [];
  const basePlayers = clone(seed.players);
  const logicalFor = idx => recordCases.find((c, i) => c.logical && i >= idx).logical;
  const logicalNamed = name => recordCases.find(c => c.name === name && c.logical).logical;
  const plans = [
    ["existing-existing", logicalFor(0), { bySide: { 1: { kind: "existing", playerId: basePlayers[0].id }, 2: { kind: "existing", playerId: basePlayers[1].id } } }],
    ["new-existing", logicalFor(3), { bySide: { 1: { kind: "new", pendingKey: "side-1-x", draft: { name: " 新しい人 ", memo: "", avatar: { type: "default", id: "default_silhouette" } } }, 2: { kind: "existing", playerId: basePlayers[2].id } } }],
    ["new-new", logicalFor(8), { bySide: { 1: { kind: "new", pendingKey: "side-1-y", draft: { name: "Alpha" } }, 2: { kind: "new", pendingKey: "side-2-y", draft: { name: "Beta", avatar: { type: "preset", id: "p3" } } } } }],
    ["same-existing", logicalFor(0), { bySide: { 1: { kind: "existing", playerId: basePlayers[0].id }, 2: { kind: "existing", playerId: basePlayers[0].id } } }],
    ["duplicate-name", logicalFor(0), { bySide: { 1: { kind: "new", pendingKey: "a", draft: { name: basePlayers[1].name.toUpperCase() } }, 2: { kind: "existing", playerId: basePlayers[3].id } } }],
    ["same-pending", logicalFor(0), { bySide: { 1: { kind: "new", pendingKey: "k", draft: { name: "A1" } }, 2: { kind: "new", pendingKey: "k", draft: { name: "A2" } } } }],
    ["missing-player", logicalFor(0), { bySide: { 1: { kind: "existing", playerId: "nope" }, 2: { kind: "existing", playerId: basePlayers[1].id } } }],
    ["name-too-long", logicalFor(0), { bySide: { 1: { kind: "new", pendingKey: "q", draft: { name: "あ".repeat(21) } }, 2: { kind: "existing", playerId: basePlayers[1].id } } }],
    ["ok-existing-existing", logicalNamed("huge-events"), { bySide: { 1: { kind: "existing", playerId: basePlayers[0].id }, 2: { kind: "existing", playerId: basePlayers[1].id } } }],
    ["ok-new-existing", logicalNamed("no-events-analysis-only"), { bySide: { 1: { kind: "new", pendingKey: "side-1-z", draft: { name: " 新しい人 ", memo: " メモ ", avatar: { type: "photo", dataUrl: "data:image/png;base64,AAAA" } } }, 2: { kind: "existing", playerId: basePlayers[2].id } } }],
    ["ok-new-new", logicalNamed("draw-3c"), { bySide: { 1: { kind: "new", pendingKey: "side-1-w", draft: { name: "Alpha" } }, 2: { kind: "new", pendingKey: "side-2-w", draft: { name: "Beta", avatar: { type: "preset", id: "p3" } } } } }],
    ["already-imported", logicalFor(0), { bySide: { 1: { kind: "existing", playerId: basePlayers[0].id }, 2: { kind: "existing", playerId: basePlayers[1].id } } }, true],
  ];
  for (const [name, logical, plan, preImported] of plans) {
    let players = clone(basePlayers), matches = clone(seed.records.slice(0, 5));
    if (preImported) matches.push({ ...clone(seed.records[6]), sharedMatchId: logical.sharedMatchId });
    let pid = 0;
    const out = { name, logical, plan, players: clone(players), matches: clone(matches) };
    try {
      const result = transaction.importSharedMatch({
        logicalMatch: clone(logical), mappingPlan: clone(plan), readPlayers: () => clone(players), readMatches: () => clone(matches),
        playerIdFactory: () => `pnew-${++pid}`, matchIdFactory: () => "m-imported-1", now: 1795000000000, appVersion: "1.4",
        recordSchemaVersion: 4, eventSchemaVersion: 5, analysisSchemaVersion: 2,
        transaction: { perform(np, nm) { const snapshot = { players, matches }; players = clone(np); matches = clone(nm); return { snapshot }; },
                       restore(s) { players = s.players; matches = s.matches; return true; }, matchesSnapshot() { return true; } },
      });
      out.result = { ...result }; out.afterPlayers = players; out.afterMatches = matches;
    } catch (e) { out.error = codeOf(e); }
    importCases.push(out);
  }

  // 4. drafts / persistence
  const draftCases = [[{ name: "  " }], [{ name: "a".repeat(20) }], [{ name: "😀".repeat(20) }], [{ name: "😀".repeat(21) }], [{ name: "ＡＢＣ", memo: "m".repeat(150) }],
    [{ name: "なおき" }], [{ name: "NaOkI" }, [{ id: "x", name: "naoki" }]], [{ name: "dup" }, [{ id: "e1", name: "Dup" }], "e1"],
    [{ name: "photo", avatar: { type: "photo", dataUrl: "data:image/png;base64,AAAA" } }], [{ name: "bad", avatar: { type: "photo", dataUrl: "http://x" } }]]
    .map(([input, existing = [], editing = null]) => { try { return { input, existing, editing, ok: drafts.validatePlayerDraft(input, existing, editing) }; } catch (e) { return { input, existing, editing, error: codeOf(e) }; } });
  const persistCases = [];
  for (const [name, mutateRecords, matchId] of [["fresh", r => r, "completion-0-final-rotation"], ["existing-id", r => { r[0].sharedMatchId = uuid(900); return r; }, "completion-0-final-rotation"],
    ["malformed-id", r => { r[0].sharedMatchId = "nope"; return r; }, "completion-0-final-rotation"], ["missing", r => r, "nope"], ["in-progress", r => { delete r[0].endedAt; return r; }, "completion-0-final-rotation"]]) {
    let stored = mutateRecords(clone(seed.records.slice(0, 3)));
    const out = { name, matchId, records: clone(stored) };
    try {
      const id = persistence.prepareSharedMatchId({ matchId, readRecords: () => clone(stored), uuidFactory: () => uuid(777) });
      out.prepared = id;
      out.persisted = persistence.persistSharedMatchId({ matchId, sharedMatchId: id, readRecords: () => clone(stored), replaceRecords: next => { stored = clone(next); } });
      out.after = stored;
    } catch (e) { out.error = codeOf(e); }
    persistCases.push(out);
  }
  const outPath = process.argv[4];
  fs.writeFileSync(outPath, JSON.stringify({ source: "public e755 match-sharing-*-v1.js + vendor fflate 0.8.3 / qrcodegen 1.8.0 (node " + process.version + ")",
    recordCases, badCases, importCases, draftCases, persistCases }));
  console.log("records", recordCases.length, "payloads", recordCases.filter(c => c.payload).length, "qr", recordCases.filter(c => c.qr).length,
    "bad", badCases.length, "imports", importCases.length, "drafts", draftCases.length, "persist", persistCases.length, "->", outPath);
})().catch(e => { console.error(e); process.exit(1); });
