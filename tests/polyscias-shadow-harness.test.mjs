import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import test from "node:test";

const root = new URL("../", import.meta.url);
const read = relative => fs.readFileSync(new URL(relative, root), "utf8");
const fixture = JSON.parse(read("tests/fixtures/shadow/web-oracle.json"));
const coverage = JSON.parse(read("tests/fixtures/shadow/state-field-coverage.json"));

test("shadow fixture is pinned to the current shipped Web oracle", () => {
  const source = fs.readFileSync(new URL("index.html", root));
  assert.equal(crypto.createHash("sha256").update(source).digest("hex"), fixture.oracle.sha256);
  assert.equal(fixture.oracle.owner, "Web");
  assert.equal(fixture.oracle.swiftWritesProductStorage, false);
});

test("six disciplines have Web traces, save/resume proof and no skipped assertion", () => {
  assert.deepEqual(fixture.gameplay.map(item => item.discipline), ["nineBall", "tenBall", "rotation", "straightPool", "jpa9Ball", "threeCushion"]);
  for (const scenario of fixture.gameplay) {
    assert.equal(scenario.trace.length, scenario.operations.length + 1, scenario.id);
    assert.equal(scenario.saved.schemaVersion, 1, scenario.id);
    assert.equal(scenario.saved.stateFieldCount, 73, scenario.id);
    assert.equal(scenario.saved.readAccepted, true, scenario.id);
    assert.equal(scenario.saved.restoredEqual, true, scenario.id);
  }
});

test("73-field inventory is complete and mutually exclusive", () => {
  const all = [...coverage.fields.compared, ...coverage.fields.normalized, ...coverage.fields.intentionalNonTarget];
  assert.equal(all.length, 73);
  assert.equal(new Set(all).size, 73);
});

test("only time, UUID and session-ID fields are normalized (D3 spec §4.4)", () => {
  assert.deepEqual([...coverage.fields.normalized].sort(), ["currentGameRecordIdV100", "currentGameSessionIdV104", "currentGameStartedAt"]);
});

test("every comparison target states what this harness really compares, through trace keys that exist at every step", () => {
  const status = coverage.harness.compared;
  assert.deepEqual(Object.keys(status).sort(), [...coverage.fields.compared].sort());
  const traceKeys = new Set(Object.keys(fixture.gameplay[0].trace[0].state));
  const claimed = new Set(Object.keys(coverage.harness.wrapperTraceKeys));
  for (const [field, entry] of Object.entries(status)) {
    assert.ok(["full", "partial", "notYet"].includes(entry.status), field);
    if (entry.status === "notYet") assert.deepEqual(entry.traceKeys, [], field);
    else assert.ok(entry.traceKeys.length > 0, field);
    for (const key of entry.traceKeys) { assert.ok(traceKeys.has(key), `${field} -> ${key}`); claimed.add(key); }
  }
  for (const scenario of fixture.gameplay) {
    for (const point of scenario.trace) assert.deepEqual(new Set(Object.keys(point.state)), traceKeys, `${scenario.id} ${point.step}`);
  }
  assert.deepEqual([...traceKeys].filter(key => !claimed.has(key)), [], "every compared trace key is attributed to a state field or the wrapper");
});

test("unknown schema, discipline, completed and saved snapshots are rejected", () => {
  const matrix = fixture.contracts.inProgressMatrix;
  assert.equal(matrix.valid.accepted, true);
  for (const key of ["unknownSchema", "unknownDiscipline", "finished", "saved", "missingSession", "malformedJson"]) {
    assert.deepEqual(matrix[key], { accepted: false, remains: false }, key);
  }
  assert.equal(fixture.contracts.malformedJsonRejected, true);
  assert.deepEqual(fixture.contracts.persistWriteFailure, { threw: false, previousBytesKept: true });
  assert.deepEqual(fixture.contracts.undoBounds, { runtime: 300, persisted: 50 });
});

test("the oracle generator rejects corrupted bytes through the app reader and never launches the everyday Chrome", () => {
  const generator = read("scripts/generate-polyscias-shadow-fixtures.mjs");
  assert.match(generator, /malformedJson:validateRaw\("\{"\)/);
  assert.doesNotMatch(generator, /JSON\.parse\("\{"\)/);
  assert.match(generator, /if \(!process\.env\.CHROME\)/);
});

test("backup schemas, rollback and Free/Pro access stay on the Web side", () => {
  const cases = Object.fromEntries(fixture.contracts.backupMatrix.map(item => [item.id, item]));
  assert.equal(cases.schema1.valid, true);
  assert.equal(cases.schema2.valid, true);
  assert.equal(cases.legacy.valid, true);
  assert.equal(cases.unknownSchema.valid, false);
  assert.equal(cases.duplicatePlayers.migrated, null);
  assert.equal(cases.duplicateRecords.valid, false);
  assert.deepEqual(fixture.contracts.transactionSuccess, ['[{"id":"p1"}]', '[{"id":"m1"}]', "[]", "[]"]);
  assert.deepEqual(fixture.contracts.transactionAfterRollback, ["[]", "[]", "[]", "[]"]);
  assert.deepEqual(fixture.contracts.rollbackError, { rollbackVerified: true, dataUnchanged: false, quota: true });
  assert.equal(fixture.entitlementMatrix.free.backup, false);
  assert.equal(fixture.entitlementMatrix.pro.backup, true);
});

test("the harness is isolated from the iOS product target", () => {
  const project = read("ios/App/App.xcodeproj/project.pbxproj");
  assert.doesNotMatch(project, /PolysciasShadowHarness|ShadowHarness\.swift|polyscias-shadow/);
  const swift = fs.readdirSync(new URL("ios/PolysciasShadowHarness/Sources/PolysciasShadowHarness/", root)).filter(name => name.endsWith(".swift")).map(name => read(`ios/PolysciasShadowHarness/Sources/PolysciasShadowHarness/${name}`)).join("\n");
  assert.doesNotMatch(swift, /localStorage|StoreKit|cueScore\.inProgressMatch\.v1|com\.takaakimailboxstar\.cuescoreapps\.pro/);
});
