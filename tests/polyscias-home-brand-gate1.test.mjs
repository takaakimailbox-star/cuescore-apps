import "./helpers/ja-fs.mjs";
import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";

// Polyscias rebrand Gate 1 (PO approved Home logo size A on 2026-11-13):
// only the Home heading logo, the device display names and the RC check icon change.
const read = (relative) => fs.readFileSync(new URL(`../${relative}`, import.meta.url));
const text = (relative) => read(relative).toString("utf8");
const html = text("index.html");
const sw = text("sw.js");
const wordmark = "src/assets/logo/Polyscias_Wordmark_DeepGreen.png";

test("Home heading uses the adopted Polyscias wordmark through the shared logo hydrator", () => {
  assert.match(html, /<h1 class="cue-home-brand-v1"><span data-cuescore-logo="polyscias-wordmark" data-cuescore-logo-alt="Polyscias"><\/span><\/h1>/);
  assert.match(html, /"polyscias-wordmark":"src\/assets\/logo\/Polyscias_Wordmark_DeepGreen\.png"/);
  assert.equal((html.match(/data-cuescore-logo="polyscias-wordmark"/g) || []).length, 1);
});

test("the splash and shared logo variants use the adopted Polyscias assets", () => {
  assert.match(html, /<img src="src\/assets\/logo\/Polyscias_Wordmark_DeepGreen\.png" alt="Polyscias">/);
  assert.match(html, /<div class="analytics-brand-v1"><span data-cuescore-logo="horizontal-black"><\/span><\/div>/);
  for (const variant of ["horizontal-black", "horizontal-white"]) {
    assert.ok(html.includes(`"${variant}":"${wordmark}"`));
  }
  for (const variant of ["mark-black", "mark-white"]) {
    assert.ok(html.includes(`"${variant}":"icons/cuescore-app-icon-180.png"`));
  }
});

test("the wordmark is a transparent PNG sized for the 52px Home logo slot (size A, about 204 x 50.5 pt)", () => {
  const png = read(wordmark);
  assert.equal(png.subarray(1, 4).toString("ascii"), "PNG");
  const width = png.readUInt32BE(16);
  const height = png.readUInt32BE(20);
  assert.deepEqual([width, height], [907, 230]);
  assert.equal(png[25], 6, "RGBA colour type keeps the background transparent");
  assert.ok(Math.abs((52 * width) / height - 205.1) < 0.2);
  assert.match(text("navigation-phase2-6.css"), /#cueHomeV1:not\(\.match-setup-active-v3\) \.cue-home-brand-v1 \[data-cuescore-logo\] img\{height:52px!important\}/);
});

test("the Service Worker precaches the wordmark for offline Home", () => {
  assert.match(sw, /"\.\/src\/assets\/logo\/Polyscias_Wordmark_DeepGreen\.png",/);
});

test("device display names: production Polyscias, separate check app Polyscias RC", () => {
  assert.match(text("ios/App/App/Info.plist"), /<key>CFBundleDisplayName<\/key>\s*<string>Polyscias<\/string>/);
  assert.match(text("ios/App/App/Info-ScoreRC.plist"), /<key>CFBundleDisplayName<\/key>\s*<string>Polyscias RC<\/string>/);
  assert.match(text("ios/App/ScoreRC.xcconfig"), /PRODUCT_BUNDLE_IDENTIFIER = com\.takaakimailboxstar\.cuescoreapps\.rc12/);
  assert.match(text("ios/App/App.xcodeproj/project.pbxproj"), /PRODUCT_BUNDLE_IDENTIFIER = com\.takaakimailboxstar\.cuescoreapps;/);
});

test("the private A-6 check icon is a 1024 opaque PNG in the separate check app asset set", () => {
  const png = read("ios/App/App/Assets.xcassets/AppIconRC.appiconset/AppIconRC-512@2x.png");
  assert.equal(png.readUInt32BE(16), 1024);
  assert.equal(png.readUInt32BE(20), 1024);
  assert.equal(png[25], 2, "RGB without alpha");
});
