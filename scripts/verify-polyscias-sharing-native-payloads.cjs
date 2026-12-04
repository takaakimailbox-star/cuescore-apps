/* Polyscias full-native Gate3 (resume 2026-11-27): the public e755 receiver decodes the payloads written by the native encoder
 * (PolysciasMatchSharingParityTests -> POLYSCIAS_SHARING_NATIVE_OUT) and gets the same logical match; the public QR builder accepts them.
 *   node scripts/verify-polyscias-sharing-native-payloads.cjs <e755 root> <native payloads json> */
const fs = require("fs"), path = require("path");
globalThis.window = { cueT: key => key };
const root = process.argv[2];
const format = require(path.join(root, "match-sharing-format-v1.js")), sender = require(path.join(root, "match-sharing-sender-v1.js"));
const receiver = require(path.join(root, "match-sharing-receiver-v1.js"));
(async () => {
  const list = JSON.parse(fs.readFileSync(process.argv[3], "utf8"));
  let ok = 0; const bad = []; let sizes = [];
  for (const item of list) {
    try {
      const r = await receiver.decodeScannedPayload({ payload: item.payload, records: [] });
      const same = format.stableStringify(r.logicalMatch) === format.stableStringify(item.logical);
      const q = sender.createQr(item.payload);
      if (same) ok++; else bad.push(item.name + ": logical differs");
      sizes.push([item.name, item.payload.length, q.version]);
    } catch (e) { bad.push(item.name + ": " + (e.code || e.message)); }
  }
  console.log(JSON.stringify({ payloads: list.length, decodedSame: ok, failures: bad, sizes: sizes.slice(0, 5) }));
  process.exit(bad.length ? 1 : 0);
})();
