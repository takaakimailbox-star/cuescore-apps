/*
 * Polyscias full-native Gate2 (2026-11-25): copies the three shipped i18n catalogs (ja, en, zh-Hans) of the public Build99 Web
 * source into one JSON resource for the native app. Every key and every text is copied unchanged (no new translation); the lookup
 * rules stay those of i18n-v1.js (language -> ja fallback -> the key itself; {name} placeholders; plural objects by count).
 *   node scripts/extract-native-catalog.mjs <public Build99 root> <out.json>
 */
import fs from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
import { createRequire } from "node:module";
const [root, out] = process.argv.slice(2);
if (!root || !out) { console.error("usage: <public Build99 root> <out.json>"); process.exit(2); }
const require = createRequire(path.join(path.resolve(root), "index.html"));
const sha = file => crypto.createHash("sha256").update(fs.readFileSync(path.join(root, file))).digest("hex");
const files = { ja: "i18n-catalog-ja-v1.js", en: "i18n-catalog-en-v1.js", "zh-Hans": "i18n-catalog-zh-hans-v1.js" };
const catalogs = {};
for (const [language, file] of Object.entries(files)) {
  const value = require(path.resolve(root, file));
  catalogs[language] = JSON.parse(JSON.stringify(value));
}
/* The ball colours of the public source (index.html, CueScoreBallIcon `colors`), read as data. */
const html = fs.readFileSync(path.join(root, "index.html"), "utf8");
const anchor = html.indexOf("window.CueScoreBallIcon = Object.freeze({ colors");
const start = html.lastIndexOf("const colors = Object.freeze({", anchor);
const block = html.slice(html.indexOf("{", start) + 1, html.indexOf("})", start));
const ballColors = Object.fromEntries([...block.matchAll(/(\d+):"(#[0-9A-Fa-f]{6})"/g)].map(m => [m[1], m[2]]));
if (Object.keys(ballColors).length !== 15) throw new Error("ball colours not found");
const resource = { format: "polyscias.native.catalog", version: 1, fallback: "ja", ballColors,
  source: { indexSha256: sha("index.html"), i18nSha256: sha("i18n-v1.js"), catalogs: Object.fromEntries(Object.entries(files).map(([l, f]) => [l, { file: f, sha256: sha(f), keys: Object.keys(catalogs[l]).length }])) },
  catalogs };
fs.writeFileSync(out, JSON.stringify(resource));
console.log(JSON.stringify({ out, keys: Object.fromEntries(Object.entries(catalogs).map(([l, c]) => [l, Object.keys(c).length])), bytes: fs.statSync(out).size }));
