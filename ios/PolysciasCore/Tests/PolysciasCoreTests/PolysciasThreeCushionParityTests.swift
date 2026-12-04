import Foundation
import XCTest
@testable import PolysciasCore

/// Parity of `PolysciasThreeCushion.Engine` with the shipped Build 99 Web engine (3 Cushion score / turn / Undo).
/// Fixture: tests/fixtures/polyscias-swiftui/three-cushion-score-undo-parity.json, recorded from the real functions in an
/// isolated headless shell by scripts/generate-polyscias-three-cushion-parity.mjs. Every captured step is compared on the
/// complete snapshot (73 fields) except the two Web-owned record-save fields, plus the Undo depth.
final class PolysciasThreeCushionParityTests: XCTestCase {
    struct Fixture: Decodable {
        struct Oracle: Decodable {
            let indexSha256: String
            let functions: [String: String]
            let frozenNow: String
            let maxUndoDepth: Int
            let inProgressSave: String
            let owner: String
            let swiftWritesProductStorage: Bool
        }
        struct Web: Decodable { let historyRecordCount: Int; let inProgressKeyPresent: Bool; let proGameMode: Bool }
        struct Point: Decodable { let step: String; let index: Int; let state: [String: PolysciasJSONValue]; let undoDepth: Int; let web: Web }
        struct Scenario: Decodable {
            let id: String
            let category: String
            let webOnly: Bool
            let ops: [String]
            let restored: [String: PolysciasJSONValue]
            let trace: [Point]
        }
        let oracle: Oracle
        let scenarios: [Scenario]
    }

    static let fixture: Fixture = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/fixtures/polyscias-swiftui/three-cushion-score-undo-parity.json")
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    struct Replay { var points = 0; var fieldValues = 0; var mismatches: [String] = [] }

    static func replay(_ scenario: Fixture.Scenario) -> Replay {
        var replay = Replay()
        guard var engine = PolysciasThreeCushion.Engine(restoredSnapshot: scenario.restored, now: fixture.oracle.frozenNow) else {
            replay.mismatches.append("\(scenario.id): refused by the port")
            return replay
        }
        let points = Dictionary(uniqueKeysWithValues: scenario.trace.map { ($0.index, $0) })
        func check(_ point: Fixture.Point) {
            replay.points += 1
            let actual = engine.snapshot()
            let keys = Set(point.state.keys).union(actual.keys).subtracting(PolysciasThreeCushion.webOwnedRecordFields)
            for key in keys.sorted() {
                replay.fieldValues += 1
                if point.state[key] != actual[key] {
                    replay.mismatches.append("\(scenario.id) \(point.step) \(key): web=\(String(describing: point.state[key]).prefix(300)) swift=\(String(describing: actual[key]).prefix(300))")
                }
            }
            if point.undoDepth != engine.undoDepth { replay.mismatches.append("\(scenario.id) \(point.step) undoDepth: web=\(point.undoDepth) swift=\(engine.undoDepth)") }
        }
        engine.settle() // the updateGame() that follows restore()
        if let initial = points[0] { check(initial) } else { replay.mismatches.append("\(scenario.id): no initial point") }
        for (offset, operation) in scenario.ops.enumerated() {
            switch operation {
            case "carom": engine.addPoint()
            case "switch": engine.switchPlayer()
            case "undo": engine.undo()
            default: replay.mismatches.append("\(scenario.id): unknown operation \(operation)")
            }
            if let point = points[offset + 1] { check(point) }
        }
        return replay
    }

    func testFixtureIsPinnedToTheShippedBuild99Engine() {
        let oracle = Self.fixture.oracle
        XCTAssertEqual(oracle.indexSha256, "d220d1cbcabe9a0c760d730aee144f116390a599114dae6b55061ddbd42b87d1")
        XCTAssertEqual(oracle.frozenNow, "2027-01-15T08:00:00.000Z")
        XCTAssertEqual(oracle.maxUndoDepth, PolysciasThreeCushion.undoLimit)
        XCTAssertEqual(oracle.owner, "Web")
        XCTAssertFalse(oracle.swiftWritesProductStorage)
        XCTAssertTrue(oracle.inProgressSave.hasPrefix("not triggered"))
        XCTAssertEqual(oracle.functions.count, 18)
    }

    func testScenarioCoverage() {
        let categories = Set(Self.fixture.scenarios.map(\.category))
        XCTAssertEqual(categories, ["normal", "golden-crosscheck", "undo", "end", "initial", "boundary", "type-edge", "long", "web-only"])
        XCTAssertGreaterThanOrEqual(Self.fixture.scenarios.filter { !$0.webOnly }.count, 20)
        let long = Self.fixture.scenarios.first { $0.id == "long-match-undo-cap" }
        XCTAssertEqual(long?.ops.filter { $0 == "carom" }.count, 330)
        XCTAssertEqual(long?.ops.filter { $0 == "undo" }.count, 305)
    }

    func testEveryCapturedStepMatchesTheWebEngine() {
        var points = 0, values = 0, mismatches: [String] = []
        for scenario in Self.fixture.scenarios where !scenario.webOnly {
            let replay = Self.replay(scenario)
            points += replay.points; values += replay.fieldValues; mismatches += replay.mismatches
            print("NP2-PARITY \(scenario.id) [\(scenario.category)] ops=\(scenario.ops.count) points=\(replay.points) fieldValues=\(replay.fieldValues) mismatches=\(replay.mismatches.count)")
        }
        print("NP2-PARITY TOTAL points=\(points) fieldValues=\(values) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(12).joined(separator: "\n"))
        XCTAssertGreaterThan(points, 100)
    }

    func testFieldInventory() {
        let keys = Set(Self.fixture.scenarios[0].restored.keys)
        XCTAssertEqual(keys.count, 73)
        for scenario in Self.fixture.scenarios {
            XCTAssertEqual(Set(scenario.restored.keys), keys, scenario.id)
            for point in scenario.trace where !scenario.webOnly { XCTAssertEqual(Set(point.state.keys), keys, "\(scenario.id) \(point.step)") }
        }
        let computed = Set(PolysciasThreeCushion.computedFields), webOwned = Set(PolysciasThreeCushion.webOwnedRecordFields)
        XCTAssertEqual(computed.count, 17)
        XCTAssertEqual(webOwned.count, 2)
        XCTAssertTrue(computed.isSubset(of: keys) && webOwned.isSubset(of: keys) && computed.isDisjoint(with: webOwned))
        XCTAssertEqual(keys.subtracting(computed).subtracting(webOwned).count, 54, "fields carried unchanged")
        let engine = PolysciasThreeCushion.Engine(restoredSnapshot: Self.fixture.scenarios[0].restored, now: Self.fixture.oracle.frozenNow)
        XCTAssertEqual(engine.map { Set($0.snapshot().keys) }, keys)
    }

    func testWebOwnedRecordFieldsChangeOnlyWhileTheGameHasEnded() {
        for scenario in Self.fixture.scenarios where !scenario.webOnly {
            for point in scenario.trace {
                let changed = PolysciasThreeCushion.webOwnedRecordFields.contains { point.state[$0] != scenario.restored[$0] }
                if changed { XCTAssertEqual(point.state["gameEnded"], .bool(true), "\(scenario.id) \(point.step)") }
            }
        }
    }

    func testWebOnlyInputsAreRefusedNotGuessed() {
        let webOnly = Self.fixture.scenarios.filter(\.webOnly)
        XCTAssertEqual(webOnly.count, 4)
        for scenario in webOnly {
            XCTAssertNil(PolysciasThreeCushion.Engine(restoredSnapshot: scenario.restored, now: Self.fixture.oracle.frozenNow), scenario.id)
        }
    }

    func testFalsySessionIDsAreRefused() throws {
        let restored = try XCTUnwrap(Self.fixture.scenarios.first { $0.id == "normal-run-switch-inning" }?.restored)
        for falsy: PolysciasJSONValue in [.null, .string(""), .number(0), .bool(false)] {
            var snapshot = restored; snapshot["currentGameSessionIdV104"] = falsy
            XCTAssertNil(PolysciasThreeCushion.Engine(restoredSnapshot: snapshot, now: Self.fixture.oracle.frozenNow), "\(falsy)")
        }
        for truthy: PolysciasJSONValue in [.string("s"), .number(1e20)] {
            var snapshot = restored; snapshot["currentGameSessionIdV104"] = truthy
            XCTAssertNotNil(PolysciasThreeCushion.Engine(restoredSnapshot: snapshot, now: Self.fixture.oracle.frozenNow), "\(truthy)")
        }
    }

    /// The restore() sequence fallbacks are applied on entry: idempotent for every restored snapshot, and equal to the Web
    /// restore() result when the snapshot has not been restored yet (sequences 0 with prior events).
    func testRestoreSequenceFallbacksOnEntry() throws {
        let sequences = ["analysisEventSequenceV60", "commonEventSequenceV7", "commonEventIdentitySequenceV72", "commonEventJournalSequenceV72", "undoOperationSequenceV72"]
        for scenario in Self.fixture.scenarios where !scenario.webOnly {
            let engine = try XCTUnwrap(PolysciasThreeCushion.Engine(restoredSnapshot: scenario.restored, now: Self.fixture.oracle.frozenNow), scenario.id)
            let entered = engine.snapshot()
            for field in PolysciasThreeCushion.computedFields { XCTAssertEqual(entered[field], scenario.restored[field], "\(scenario.id) \(field)") }
        }
        let zero = try XCTUnwrap(Self.fixture.scenarios.first { $0.id == "zero-sequences-with-prior-events" })
        var unrestored = zero.restored
        for field in sequences where field != "undoOperationSequenceV72" { unrestored[field] = .number(0) }
        XCTAssertNotEqual(unrestored["commonEventSequenceV7"], zero.restored["commonEventSequenceV7"], "the Web restore() changed the zeros")
        let engine = try XCTUnwrap(PolysciasThreeCushion.Engine(restoredSnapshot: unrestored, now: Self.fixture.oracle.frozenNow))
        for field in sequences { XCTAssertEqual(engine.snapshot()[field], zero.restored[field], field) }
    }

    func testTheOracleTriggeredNoInProgressSave() {
        for scenario in Self.fixture.scenarios {
            for point in scenario.trace {
                XCTAssertFalse(point.web.proGameMode, "\(scenario.id) \(point.step)")
                XCTAssertFalse(point.web.inProgressKeyPresent, "\(scenario.id) \(point.step)")
            }
        }
    }

    func testUndoLimitAndEmptyHistory() throws {
        let long = try XCTUnwrap(Self.fixture.scenarios.first { $0.id == "long-match-undo-cap" })
        var engine = try XCTUnwrap(PolysciasThreeCushion.Engine(restoredSnapshot: long.restored, now: Self.fixture.oracle.frozenNow))
        engine.settle()
        XCTAssertFalse(engine.undo().applied, "empty history")
        for _ in 0..<330 { XCTAssertTrue(engine.addPoint().applied) }
        XCTAssertEqual(engine.undoDepth, 300)
        for _ in 0..<300 { XCTAssertTrue(engine.undo().applied) }
        XCTAssertEqual(engine.undoDepth, 0)
        XCTAssertFalse(engine.undo().applied, "nothing left after the limit")
        XCTAssertEqual(engine.state.scores.p1, 30, "the 30 oldest steps fell out of the 300-entry history")
    }

    func testJSONValueKeepsBooleansAndNumbersApart() throws {
        let decoded = try JSONDecoder().decode([PolysciasJSONValue].self, from: Data("[true,1,0,false,1e20,9007199254740993,null,\"1\"]".utf8))
        XCTAssertEqual(decoded, [.bool(true), .number(1), .number(0), .bool(false), .number(1e20), .number(9007199254740992), .null, .string("1")])
    }

    /// Superseded in full-native Gate2 (2026-11-25; was testTheAppTargetDoesNotCompileThisPort). The App target now compiles this port.
    func testTheAppTargetCompilesThisPortForTheNativeSession() throws {
        let project = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("App/App.xcodeproj/project.pbxproj")
        let text = try String(contentsOf: project, encoding: .utf8)
        XCTAssertTrue(text.contains("PolysciasThreeCushionEngine.swift in Sources"))
        XCTAssertFalse(text.contains("FileSystemSynchronized"))
        XCTAssertTrue(text.contains("PolysciasCoreDomain.swift"), "the App target lists Core files one by one")
    }
}
