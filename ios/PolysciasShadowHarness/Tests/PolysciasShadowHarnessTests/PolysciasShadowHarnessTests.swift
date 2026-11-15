import Foundation
import XCTest
@testable import PolysciasShadowHarness

final class PolysciasShadowHarnessTests: XCTestCase {
    private func repositoryRoot() throws -> URL {
        var cursor = URL(fileURLWithPath: #filePath)
        while cursor.lastPathComponent != "PolysciasShadowHarness" && cursor.path != "/" {
            cursor.deleteLastPathComponent()
        }
        // A missing fixture must fail, never skip: the harness has no skipped assertion.
        struct RepositoryRootNotFound: Error {}
        guard cursor.lastPathComponent == "PolysciasShadowHarness" else { throw RepositoryRootNotFound() }
        return cursor.deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture() throws -> ShadowFixture {
        let url = try repositoryRoot().appendingPathComponent("tests/fixtures/shadow/web-oracle.json")
        return try ShadowComparator.decode(Data(contentsOf: url))
    }

    func testAllSixWebOracleTracesMatchSwift() throws {
        let value = try fixture()
        let report = ShadowComparator.compare(value)
        XCTAssertEqual(Set(value.gameplay.map(\.discipline)), Set(["nineBall", "tenBall", "rotation", "straightPool", "jpa9Ball", "threeCushion"]))
        XCTAssertEqual(report.mismatchCount, 0, "\(report.failures)")
        XCTAssertGreaterThanOrEqual(report.comparedStates, 50)
    }

    func testSaveRestoreAndUndoContractsComeFromWebOracle() throws {
        let value = try fixture()
        XCTAssertEqual(value.contracts.undoBounds, ShadowUndoBounds(runtime: 300, persisted: 50))
        for scenario in value.gameplay {
            XCTAssertEqual(scenario.saved.schemaVersion, 1, scenario.id)
            XCTAssertEqual(scenario.saved.stateFieldCount, 73, scenario.id)
            XCTAssertLessThanOrEqual(scenario.saved.persistedUndoDepth, 50, scenario.id)
            XCTAssertTrue(scenario.saved.readAccepted, scenario.id)
            XCTAssertTrue(scenario.saved.restoredEqual, scenario.id)
        }
    }

    func testInvalidAndCompletedSnapshotsAreRejectedByWeb() throws {
        let matrix = try fixture().contracts.inProgressMatrix
        XCTAssertTrue(matrix.valid.accepted)
        for result in [matrix.unknownSchema, matrix.unknownDiscipline, matrix.finished, matrix.saved, matrix.missingSession, matrix.malformedJson] {
            XCTAssertFalse(result.accepted)
            XCTAssertFalse(result.remains)
        }
        XCTAssertTrue(try fixture().contracts.malformedJsonRejected)
        XCTAssertEqual(try fixture().contracts.persistWriteFailure, ShadowPersistWriteFailure(threw: false, previousBytesKept: true))
    }

    func testDecodedStateModelsEveryWebTraceKey() throws {
        // JSONDecoder ignores unknown keys, so a Web trace key that Swift does not model would never be compared.
        let url = try repositoryRoot().appendingPathComponent("tests/fixtures/shadow/web-oracle.json")
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let modelled = Set(Mirror(reflecting: try fixture().gameplay[0].trace[0].state).children.compactMap(\.label))
        let gameplay = try XCTUnwrap(raw["gameplay"] as? [[String: Any]])
        var checked = 0
        for scenario in gameplay {
            for point in try XCTUnwrap(scenario["trace"] as? [[String: Any]]) {
                let state = try XCTUnwrap(point["state"] as? [String: Any])
                XCTAssertEqual(Set(state.keys), modelled, "\(scenario["id"] ?? "?") \(point["step"] ?? "?")")
                checked += 1
            }
        }
        XCTAssertGreaterThanOrEqual(checked, 50)
    }

    func testComparatorReportsTheDivergingField() throws {
        var value = try fixture()
        let scenarioIndex = try XCTUnwrap(value.gameplay.firstIndex { $0.discipline == "rotation" })
        value.gameplay[scenarioIndex].trace[1].state.scores[0] += 1
        let report = ShadowComparator.compare(value)
        XCTAssertEqual(report.mismatchCount, 1)
        XCTAssertEqual(report.failures.first?.scenario, value.gameplay[scenarioIndex].id)
        XCTAssertEqual(report.failures.first?.fields, ["scores"])
    }

    func testReloadKeepsOnlyThePersistedUndoBound() throws {
        let value = try fixture()
        let first = try XCTUnwrap(value.gameplay.first { $0.discipline == "rotation" }).trace[0].state
        var engine = PolysciasShadowEngine(initial: first)
        for _ in 0..<60 { XCTAssertTrue(engine.apply(.init(kind: "switch", value: nil))) }
        XCTAssertEqual(engine.state.undoDepth, 60)
        XCTAssertEqual(engine.persistedUndoDepth, value.contracts.undoBounds.persisted)
        XCTAssertTrue(engine.apply(.init(kind: "persistRestore", value: nil)))
        XCTAssertEqual(engine.state.undoDepth, value.contracts.undoBounds.persisted)
    }

    func testBackupCompatibilityRollbackAndEntitlementBoundaries() throws {
        let value = try fixture()
        let cases = Dictionary(uniqueKeysWithValues: value.contracts.backupMatrix.map { ($0.id, $0) })
        XCTAssertTrue(cases["schema1"]?.valid == true)
        XCTAssertTrue(cases["schema2"]?.valid == true)
        XCTAssertTrue(cases["legacy"]?.valid == true)
        XCTAssertFalse(cases["unknownSchema"]?.valid ?? true)
        XCTAssertNil(cases["duplicatePlayers"]?.migrated)
        XCTAssertFalse(cases["duplicateRecords"]?.valid ?? true)
        XCTAssertTrue(value.contracts.rollbackError.rollbackVerified)
        XCTAssertTrue(value.contracts.rollbackError.quota)
        XCTAssertEqual(value.contracts.transactionAfterRollback, ["[]", "[]", "[]", "[]"])
        XCTAssertFalse(value.entitlementMatrix.free.isPro)
        XCTAssertFalse(value.entitlementMatrix.free.backup)
        XCTAssertTrue(value.entitlementMatrix.pro.isPro)
        XCTAssertTrue(value.entitlementMatrix.pro.backup)
    }

    func testUnknownOperationsAndBallBoundsDoNotMutateSwiftState() throws {
        let first = try fixture().gameplay.first { $0.discipline == "rotation" }!.trace[0].state
        var engine = PolysciasShadowEngine(initial: first)
        let baseline = engine.state
        XCTAssertFalse(engine.apply(.init(kind: "pocket", value: 0)))
        XCTAssertFalse(engine.apply(.init(kind: "pocket", value: 16)))
        XCTAssertFalse(engine.apply(.init(kind: "unknown", value: nil)))
        XCTAssertEqual(engine.state, baseline)
        XCTAssertTrue(engine.apply(.init(kind: "pocket", value: 1)))
        let once = engine.state
        XCTAssertFalse(engine.apply(.init(kind: "pocket", value: 1)))
        XCTAssertEqual(engine.state, once)
    }

    func testStateFieldInventoryClassifiesExactly73UniqueFields() throws {
        struct Coverage: Decodable { struct Groups: Decodable { let compared: [String]; let normalized: [String]; let intentionalNonTarget: [String] }; let fields: Groups }
        let url = try repositoryRoot().appendingPathComponent("tests/fixtures/shadow/state-field-coverage.json")
        let coverage = try JSONDecoder().decode(Coverage.self, from: Data(contentsOf: url))
        let all = coverage.fields.compared + coverage.fields.normalized + coverage.fields.intentionalNonTarget
        XCTAssertEqual(all.count, 73)
        XCTAssertEqual(Set(all).count, 73)
        XCTAssertFalse(coverage.fields.compared.isEmpty)
        XCTAssertFalse(coverage.fields.normalized.isEmpty)
    }

    func testSwiftHarnessHasNoProductStorageOrStoreKitWriter() throws {
        let sources = try repositoryRoot().appendingPathComponent("ios/PolysciasShadowHarness/Sources")
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
        let text = try enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        XCTAssertFalse(text.contains("localStorage"))
        XCTAssertFalse(text.contains("StoreKit"))
        XCTAssertFalse(text.contains("com.takaakimailboxstar.cuescoreapps.pro"))
        XCTAssertFalse(text.contains("cueScore.inProgressMatch.v1"))
    }
}
