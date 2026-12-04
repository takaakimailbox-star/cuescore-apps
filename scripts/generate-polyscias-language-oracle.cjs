/* Polyscias full-native Gate3 (G3C, 2026-11-26) oracle: the public i18n-v1.js language rules loaded as its own UMD module (no browser):
 * resolve({storage, languages}) for device lists x stored values, and requestLanguageChange with a guard sequence and a fake storage.
 *   node scripts/generate-polyscias-language-oracle.cjs <e755 root> */
const fs = require("fs"), path = require("path"), crypto = require("crypto");
const appRoot = process.argv[2];
const api = require(path.join(appRoot, "i18n-v1.js"));
const lists = [[], ["ja-JP"], ["en-US"], ["en_GB"], ["zh-Hans-CN"], ["zh-CN"], ["zh"], ["zh-SG"], ["zh-TW"], ["zh-HK"], ["zh-MO"], ["zh-Hant"], ["zh-Hant-TW", "ja-JP"],
  ["fr-FR", "zh-TW", "zh-CN"], ["fr-FR", "zh-CN"], ["fr-FR", "de"], ["ko-KR", "en-US"], ["ZH-hans"], ["  ja  "], [""], ["zh-419"], ["zh-Latn-HK"], ["es-419", "ja"]];
const stored = [null, "auto", "ja", "en", "zh-Hans", "xx", "", "zh-hans"];
const storage = init => { const m = new Map(init == null ? [] : [["cueScore.language.v1", init]]); return { getItem: k => m.has(k) ? m.get(k) : null, setItem: (k, v) => m.set(k, String(v)), removeItem: k => m.delete(k), dump: () => m.get("cueScore.language.v1") ?? null }; };
const resolveCases = [];
for (const s of stored) for (const l of lists) { const r = api.resolve ? api.resolve({ storage: storage(s), languages: l }) : null; resolveCases.push({ stored: s, languages: l, language: r && r.language }); }
const guards = { C: { state: "S-C" }, A: { state: "S-A" }, B: { state: "S-B", allowSavedInterrupted: false } };
const changeCases = [];
for (const s of stored) for (const pref of ["auto", "ja", "en", "zh-Hans", "bogus"]) for (const seq of [["C", "C"], ["A"], ["B"], ["C", "A"], ["C", "B"]]) {
  const st = storage(s); let i = 0; let reloaded = false;
  const r = api.requestLanguageChange(pref, { guard: { state: () => guards[seq[Math.min(i++, seq.length - 1)]] }, storage: st, reload: () => { reloaded = true; } });
  changeCases.push({ stored: s, preference: pref, guards: seq, result: { ok: r.ok, code: r.code || null, changed: r.changed ?? null }, after: st.dump(), reloaded });
}
const out = path.join(__dirname, "..", "tests/fixtures/polyscias-swiftui/language-oracle.json");
fs.writeFileSync(out, JSON.stringify({ schemaVersion: 1, oracle: { kind: "public Build99 e755 i18n-v1.js (UMD module)", i18nSha256: crypto.createHash("sha256").update(fs.readFileSync(path.join(appRoot, "i18n-v1.js"))).digest("hex") }, resolveCases, changeCases }) + "\n");
console.log(JSON.stringify({ out, resolve: resolveCases.length, change: changeCases.length, hasResolve: !!api.resolve }));
