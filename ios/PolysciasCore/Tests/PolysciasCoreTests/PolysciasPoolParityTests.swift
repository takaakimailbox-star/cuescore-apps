import Foundation
import XCTest
@testable import PolysciasCore

/// Parity of `PolysciasPool.Engine` with the shipped Build 99 Web engine, one fixture per enabled discipline:
/// tests/fixtures/polyscias-swiftui/pool-<discipline>-parity.json, recorded from the real functions in an isolated headless
/// shell by scripts/generate-polyscias-pool-parity.mjs. Every captured point is compared on the complete snapshot
/// (73 fields) except the two Web-owned record-save fields, plus the Undo depth.
final class PolysciasPoolParityTests: XCTestCase {
    struct Fixture: Decodable {
        struct Oracle: Decodable {
            let indexSha256: String
            let rulesSha256: String
            let functions: [String: String]
            let frozenNow: String
            let maxUndoDepth: Int
            let inProgressSave: String
            let owner: String
            let swiftWritesProductStorage: Bool
        }
        struct Web: Decodable { let historyRecordCount: Int; let inProgressKeyPresent: Bool; let proGameMode: Bool; let breakPromptOpen: Bool }
        struct Point: Decodable { let step: String; let index: Int; let state: [String: PolysciasJSONValue]; let undoDepth: Int; let web: Web }
        struct Scenario: Decodable {
            let id: String
            let category: String
            let webOnly: Bool
            let ops: [String]
            let input: [String: PolysciasJSONValue]
            let restored: [String: PolysciasJSONValue]
            let trace: [Point]
        }
        let discipline: String
        let oracle: Oracle
        let scenarios: [Scenario]
    }

    static func fixtureURL(_ discipline: PolysciasPool.Discipline) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/fixtures/polyscias-swiftui/pool-\(discipline.rawValue)-parity.json")
    }

    static let fixtures: [PolysciasPool.Discipline: Fixture] = {
        var out: [PolysciasPool.Discipline: Fixture] = [:]
        // Only disciplines shipped in the Build99 web oracle have frozen fixtures.
        for discipline in PolysciasPool.Discipline.allCases where discipline != .eightBall {
            out[discipline] = try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: fixtureURL(discipline)))
        }
        return out
    }()

    struct Replay { var points = 0; var fieldValues = 0; var mismatches: [String] = [] }

    static func apply(_ operation: String, to engine: inout PolysciasPool.Engine) -> Bool {
        let parts = operation.split(separator: ":")
        let rest = operation.firstIndex(of: ":").map { String(operation[operation.index(after: $0)...]) } ?? ""
        let segments = rest.split(separator: "|", omittingEmptySubsequences: false)
        let balls = (segments.first ?? "").split(separator: ".").compactMap { Int($0) }
        let flags = Set(segments.dropFirst().map(String.init))
        switch parts.first {
        case "pocket": engine.pocket(Int(parts[1])!)
        case "switch": engine.switchPlayer()
        case "safety": engine.safety()
        case "foul": engine.foul()
        case "undo": engine.undo()
        case "decide": engine.decideOpeningBreak(breaker: Int(parts[2])!, choice: String(parts[1]))
        case "openBreak": engine.openBreakPrompt(player: Int(parts[1])!, rack: Double(parts[2])!)
        case "break":
            engine.saveBreak(.init(balls: balls, scratch: flags.contains("scratch"), preBreakFoul: flags.contains("prefoul"),
                                   illegalBreak: flags.contains("illegal"), noIn: flags.contains("noin"), pushOut: flags.contains("pushout")))
        case "pushctx": engine.setPushOutContext(enabled: true)
        case "openPush": engine.openPushOut()
        case "confirmPush": engine.confirmPushOut(balls: balls, scratch: flags.contains("scratch"))
        case "decidePush": engine.decidePushOut(choice: String(parts[1]))
        case "jpaDead": engine.markJPADead()
        case "selectBreaker": engine.selectBreakPlayer(Int(parts[1])!)
        default: return false
        }
        return true
    }

    static func replay(_ scenario: Fixture.Scenario, now: String) -> Replay {
        var replay = Replay()
        guard var engine = PolysciasPool.Engine(snapshot: scenario.restored, now: now) else {
            replay.mismatches.append("\(scenario.id): refused by the port")
            return replay
        }
        let points = Dictionary(uniqueKeysWithValues: scenario.trace.map { ($0.index, $0) })
        func check(_ point: Fixture.Point) {
            replay.points += 1
            let actual = engine.snapshot()
            for key in Set(point.state.keys).union(actual.keys).subtracting(PolysciasPool.webOwnedRecordFields).sorted() {
                replay.fieldValues += 1
                if point.state[key] != actual[key] {
                    replay.mismatches.append("\(scenario.id) \(point.step) \(key): web=\(String(describing: point.state[key]).prefix(400)) swift=\(String(describing: actual[key]).prefix(400))")
                }
            }
            if point.undoDepth != engine.undoDepth { replay.mismatches.append("\(scenario.id) \(point.step) undoDepth: web=\(point.undoDepth) swift=\(engine.undoDepth)") }
        }
        engine.settle() // the updateGame() that follows restore()
        if let initial = points[0] { check(initial) } else { replay.mismatches.append("\(scenario.id): no initial point") }
        for (offset, operation) in scenario.ops.enumerated() {
            if !apply(operation, to: &engine) { replay.mismatches.append("\(scenario.id): unknown operation \(operation)") }
            if let point = points[offset + 1] { check(point) }
        }
        return replay
    }

    func testFixturesArePinnedToTheShippedBuild99Engine() {
        for (discipline, fixture) in Self.fixtures {
            XCTAssertEqual(fixture.discipline, discipline.rawValue)
            XCTAssertEqual(fixture.oracle.indexSha256, "d220d1cbcabe9a0c760d730aee144f116390a599114dae6b55061ddbd42b87d1")
            XCTAssertEqual(fixture.oracle.frozenNow, "2027-01-15T08:00:00.000Z")
            XCTAssertEqual(fixture.oracle.maxUndoDepth, PolysciasPool.undoLimit)
            XCTAssertEqual(fixture.oracle.owner, "Web")
            XCTAssertFalse(fixture.oracle.swiftWritesProductStorage)
            XCTAssertTrue(fixture.oracle.inProgressSave.hasPrefix("not triggered"))
            XCTAssertGreaterThanOrEqual(fixture.oracle.functions.count, 38)
        }
    }

    func testEveryCapturedPointMatchesTheWebEngine() {
        for (discipline, fixture) in Self.fixtures.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            var points = 0, values = 0, mismatches: [String] = []
            for scenario in fixture.scenarios where !scenario.webOnly {
                let replay = Self.replay(scenario, now: fixture.oracle.frozenNow)
                points += replay.points; values += replay.fieldValues; mismatches += replay.mismatches
                print("POOL-PARITY \(discipline.rawValue) \(scenario.id) [\(scenario.category)] ops=\(scenario.ops.count) points=\(replay.points) fieldValues=\(replay.fieldValues) mismatches=\(replay.mismatches.count)")
            }
            print("POOL-PARITY \(discipline.rawValue) TOTAL points=\(points) fieldValues=\(values) mismatches=\(mismatches.count)")
            XCTAssertEqual(mismatches.count, 0, mismatches.prefix(12).joined(separator: "\n"))
            XCTAssertGreaterThan(points, 100)
        }
    }

    /// The Swift `restore()` gives the Web restore() result for every recorded input (the page added playerNames).
    func testRestorePortMatchesTheWebRestoreForEveryInput() {
        for (_, fixture) in Self.fixtures {
            for scenario in fixture.scenarios where !scenario.webOnly {
                var input = scenario.input
                input["playerNames"] = scenario.restored["playerNames"]
                XCTAssertEqual(PolysciasPool.restore(input), scenario.restored, scenario.id)
                XCTAssertEqual(PolysciasPool.restore(scenario.restored), scenario.restored, "idempotent: \(scenario.id)")
            }
        }
    }

    func testWebOnlyInputsAreRefusedNotGuessed() {
        for (_, fixture) in Self.fixtures {
            let webOnly = fixture.scenarios.filter(\.webOnly)
            XCTAssertGreaterThanOrEqual(webOnly.count, 4)
            for scenario in webOnly {
                XCTAssertNil(PolysciasPool.Engine(snapshot: scenario.restored, now: fixture.oracle.frozenNow), scenario.id)
            }
        }
    }

    func testTheBreakPromptIsOpenExactlyWhilePendingBreakPlayerIsSet() {
        for (_, fixture) in Self.fixtures {
            for scenario in fixture.scenarios {
                for point in scenario.trace {
                    XCTAssertEqual(point.web.breakPromptOpen, point.state["pendingBreakPlayerV61"] != .null, "\(scenario.id) \(point.step)")
                }
            }
        }
    }

    func testFieldInventory() {
        for (_, fixture) in Self.fixtures {
            for scenario in fixture.scenarios {
                XCTAssertEqual(Set(scenario.restored.keys), Set(PolysciasPool.snapshotKeys), scenario.id)
                for point in scenario.trace where !scenario.webOnly { XCTAssertEqual(Set(point.state.keys), Set(PolysciasPool.snapshotKeys)) }
            }
        }
        XCTAssertEqual(PolysciasPool.snapshotKeys.count, 73)
        XCTAssertEqual(Set(PolysciasPool.snapshotKeys).count, 73)
    }

    func testWebOwnedRecordFieldsChangeOnlyWhileTheGameHasEnded() {
        for (_, fixture) in Self.fixtures {
            for scenario in fixture.scenarios where !scenario.webOnly {
                for point in scenario.trace where PolysciasPool.webOwnedRecordFields.contains(where: { point.state[$0] != scenario.restored[$0] }) {
                    XCTAssertEqual(point.state["gameEnded"], .bool(true), "\(scenario.id) \(point.step)")
                }
            }
        }
    }

    func testTheOracleTriggeredNoInProgressSave() {
        for (_, fixture) in Self.fixtures {
            for scenario in fixture.scenarios {
                for point in scenario.trace {
                    XCTAssertFalse(point.web.proGameMode, "\(scenario.id) \(point.step)")
                    XCTAssertFalse(point.web.inProgressKeyPresent, "\(scenario.id) \(point.step)")
                }
            }
        }
    }

    func testUndoLimitAndEmptyHistory() throws {
        let fixture = try XCTUnwrap(Self.fixtures[.rotation])
        let long = try XCTUnwrap(fixture.scenarios.first { $0.id == "long-match-undo-cap" })
        var engine = try XCTUnwrap(PolysciasPool.Engine(snapshot: long.restored, now: fixture.oracle.frozenNow))
        engine.settle()
        XCTAssertFalse(engine.undo().applied, "empty history")
        for operation in long.ops where operation != "undo" { _ = Self.apply(operation, to: &engine) }
        XCTAssertEqual(engine.undoDepth, 300)
        for _ in 0..<300 { XCTAssertTrue(engine.undo().applied) }
        XCTAssertEqual(engine.undoDepth, 0)
        XCTAssertFalse(engine.undo().applied, "nothing left after the limit")
    }

    func testFalsySessionAndStartTimeAreRefused() throws {
        let fixture = try XCTUnwrap(Self.fixtures[.rotation])
        let restored = fixture.scenarios[0].restored
        for key in ["currentGameSessionIdV104", "currentGameStartedAt"] {
            for falsy: PolysciasJSONValue in [.null, .string(""), .number(0), .bool(false)] {
                var snapshot = restored; snapshot[key] = falsy
                XCTAssertNil(PolysciasPool.Engine(snapshot: snapshot, now: fixture.oracle.frozenNow), "\(key) \(falsy)")
            }
        }
        var incomplete = restored; incomplete.removeValue(forKey: "rows")
        XCTAssertNil(PolysciasPool.Engine(snapshot: incomplete, now: fixture.oracle.frozenNow), "incomplete snapshot")
    }

    /// Codex NP3 alias review: a JS Set keeps equal-looking objects apart by reference, so such Sets are refused;
    /// legal number balls (with duplicates removed, insertion order kept) stay accepted.
    func testSetsWithObjectElementsAreRefusedButNumberBallsAreKept() throws {
        let fixture = try XCTUnwrap(Self.fixtures[.rotation])
        let restored = fixture.scenarios[0].restored
        for key in ["deadBallsV1", "pushOutInputBallsV730", "pendingBreakBallsV696"] {
            var snapshot = restored; snapshot[key] = .array([.object(["ball": .number(2)]), .object(["ball": .number(2)])])
            XCTAssertNil(PolysciasPool.Engine(snapshot: snapshot, now: fixture.oracle.frozenNow), key)
            snapshot[key] = .array([.array([.number(2)])])
            XCTAssertNil(PolysciasPool.Engine(snapshot: snapshot, now: fixture.oracle.frozenNow), "\(key) nested array")
        }
        var numbers = restored
        numbers["usedBalls"] = .array([.number(5), .number(1), .number(5)])
        numbers["deadBallsV1"] = .array([.number(2), .number(2)])
        let engine = try XCTUnwrap(PolysciasPool.Engine(snapshot: numbers, now: fixture.oracle.frozenNow))
        XCTAssertEqual(engine.snapshot()["usedBalls"], .array([.number(5), .number(1)]))
        XCTAssertEqual(engine.snapshot()["deadBallsV1"], .array([.number(2)]))
        XCTAssertEqual(fixture.scenarios.filter { $0.id.hasPrefix("web-only-object-") }.count, 2, "the Web behaviour of both alias cases is recorded")
    }

    /// The opening break decision exists only for 14-1 and only for players 1/2 (no state change otherwise).
    func testOpeningBreakDecisionIsOnlyFor14_1() throws {
        let rotation = try XCTUnwrap(Self.fixtures[.rotation])
        var engine = try XCTUnwrap(PolysciasPool.Engine(snapshot: rotation.scenarios[0].restored, now: rotation.oracle.frozenNow))
        let before = engine.snapshot()
        XCTAssertFalse(engine.decideOpeningBreak(breaker: 1, choice: "rebreak").applied)
        XCTAssertEqual(engine.snapshot(), before)
        let straight = try XCTUnwrap(Self.fixtures[.straightPool])
        var pool = try XCTUnwrap(PolysciasPool.Engine(snapshot: straight.scenarios[0].restored, now: straight.oracle.frozenNow))
        XCTAssertFalse(pool.decideOpeningBreak(breaker: 3, choice: "rebreak").applied)
        XCTAssertEqual(pool.undoDepth, 0)
        XCTAssertTrue(pool.decideOpeningBreak(breaker: 1, choice: "accept").applied)
        XCTAssertEqual(pool.snapshot()["current"], .number(2))
    }

    /// Superseded in full-native Gate2 (2026-11-25; was testTheAppTargetDoesNotCompileThisPort, which asserted the opposite while the
    /// Web engine still owned scoring). The App target now compiles this port, file by file, for the native score session.
    func testTheAppTargetCompilesThisPortForTheNativeSession() throws {
        let project = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("App/App.xcodeproj/project.pbxproj")
        let text = try String(contentsOf: project, encoding: .utf8)
        XCTAssertTrue(text.contains("PolysciasPoolEngine.swift in Sources"))
        XCTAssertFalse(text.contains("FileSystemSynchronized"))
    }
}
