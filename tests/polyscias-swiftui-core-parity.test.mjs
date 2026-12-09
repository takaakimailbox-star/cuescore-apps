import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import { computeParity, PARITY_TIME_ZONE } from "./helpers/polyscias-core-parity.mjs";
import { read } from "./helpers/p2-source.mjs";

/* The Swift ports in ios/PolysciasCore are verified (swift test) against this fixture. The fixture is
 * regenerated only deliberately: POLYSCIAS_WRITE_PARITY=1 node --test tests/polyscias-swiftui-core-parity.test.mjs */
const fixtureUrl = new URL("./fixtures/polyscias-swiftui/core-parity.json", import.meta.url);

test("core parity fixture equals the result of the shipped JavaScript (no drift)", () => {
  const computed = computeParity();
  const text = JSON.stringify(computed, null, 1) + "\n";
  if (process.env.POLYSCIAS_WRITE_PARITY === "1") {
    fs.mkdirSync(new URL("./fixtures/polyscias-swiftui/", import.meta.url), { recursive: true });
    fs.writeFileSync(fixtureUrl, text);
  }
  assert.equal(fs.existsSync(fixtureUrl), true, "fixture missing: generate once with POLYSCIAS_WRITE_PARITY=1 and review");
  assert.equal(fs.readFileSync(fixtureUrl, "utf8"), text);
});

test("fixture covers the Free limit, every discipline and every identity path", () => {
  const { expected, input, generatedFrom } = computeParity();
  assert.equal(generatedFrom.freeLimit, 20);
  assert.equal(generatedFrom.timeZone, PARITY_TIME_ZONE);
  assert.ok(input.records.length > 20, "more records than the Free limit");
  assert.equal(expected.eligible.free.length, 20);
  assert.equal(expected.eligible.pro.length, input.records.length);
  for (const discipline of ["9ball", "10ball", "rotation", "straightPool", "jpa9", "threeCushion"]) {
    assert.ok(expected.disciplines.includes(discipline), discipline);
  }
  assert.ok(expected.profiles.flat().includes(null), "unregistered side");
  assert.ok(expected.dateTimes.includes(null), "invalid date");
  assert.ok(Object.keys(expected.presetAvatarSources).length >= 55, "every preset avatar");
});

test("shipped Web expressions and adopted native race presets match their specifications", () => {
  const src = read("index.html");
  assert.ok(src.includes("const raceLabelV2 = goal1V2 === goal2V2 ? `Race to ${goal1V2}` : `Race ${goal1V2}/${goal2V2}`;"), "history race label");
  assert.ok(src.includes(".filter(row => !query || row.player.name.toLocaleLowerCase(CueScoreDomainV1.IDENTITY_LOCALE).includes(query))"), "player search");
  assert.ok(src.includes("const query = (el(\"playerLibrarySearch\")?.value || \"\").trim().toLocaleLowerCase(CueScoreDomainV1.IDENTITY_LOCALE);"), "player search query");
  /* The Web race picker retains its original presets. */
  for (const anchor of [
    "Array.from({length:10},(_,index)=>index+1).map(value=>`<button type=\"button\" data-race-value=\"${value}\">${value}</button>`)",
    "[25,50,75,100,125,150].map(value=>",
    "Array.from({length:34},(_,index)=>index+7).map(value=>",
    "[61,90,120,150,180,240,300].map(value=>",
    "const after = Array.from(options.querySelectorAll(\"[data-race-value]\")).filter(b => b !== otherButton && Number(b.dataset.raceValue) < current).pop();"
  ]) assert.ok(src.includes(anchor), anchor);
  assert.match(src, /JPA9_SL_TARGETS\s*=\s*Object\.freeze\(\{1:14,2:19,3:25,4:31,5:38,6:46,7:55,8:65,9:75\}\)|JPA9_SL_TARGETS\s*=\s*\{1:14,2:19,3:25,4:31,5:38,6:46,7:55,8:65,9:75\}/);
  const swift = read("ios/PolysciasCore/Sources/PolysciasCore/PolysciasCoreDomain.swift");
  assert.match(swift, /\[1: 14, 2: 19, 3: 25, 4: 31, 5: 38, 6: 46, 7: 55, 8: 65, 9: 75\]/);
  // SCORE-PO-REVIEW-20261130-2358 adopted separate native presets for these disciplines.
  assert.match(swift, /case \.straightPool: return \[30, 60, 90\]/);
  assert.match(swift, /case \.rotation: return \[61, 120, 180, 300\]/);
  assert.match(swift, /case \.threeCushion: return Array\(7\.\.\.40\)/);
  assert.match(swift, /case \.eightBall, \.nineBall, \.tenBall: return Array\(1\.\.\.10\)/);
});

test("the Swift core stays Foundation-only and read-side (no storage writes, no product identifiers)", () => {
  const swift = read("ios/PolysciasCore/Sources/PolysciasCore/PolysciasCoreDomain.swift");
  assert.match(swift, /^import Foundation$/m);
  assert.doesNotMatch(swift, /import (UIKit|SwiftUI|WebKit|StoreKit)/);
  assert.doesNotMatch(swift, /UserDefaults\b|FileManager\b|\.write\(|localStorage\.(setItem|removeItem|clear)|evaluateJavaScript/);
  assert.doesNotMatch(swift, /com\.takaakimailboxstar/);
});
