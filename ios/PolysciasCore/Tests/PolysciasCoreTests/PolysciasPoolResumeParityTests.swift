import XCTest
@testable import PolysciasCore

// Polyscias full-native Gate2 (2026-11-25): resuming saved Build99 matches natively, compared with the public Build99 e755 Web
// engine (tests/fixtures/polyscias-swiftui/pool-resume-parity.json, recorded by scripts/generate-polyscias-resume-parity.mjs from
// Codex's 51 public-Web Pool saves). Every point compares the complete snapshot (except the two Web-owned record-save fields)
// and the Undo depth: the resumed state, each Undo of the saved chain, and new operations after the resume.

final class PolysciasPoolResumeParityTests: XCTestCase {
    struct Fixture: Decodable {
        struct Oracle: Decodable { let indexSha256: String; let browser: String; let frozenNow: String; let casesSha256: String }
        struct Point: Decodable { let step: String; let state: [String: PolysciasJSONValue]; let undoDepth: Int; let breakPromptOpen: Bool }
        struct Run: Decodable { let ops: [String]; let trace: [Point] }
        struct Case: Decodable {
            let id: String; let discipline: String; let payloadSha256: String; let savedUndoDepth: Int
            let breakUndoRestoreInSave: PolysciasJSONValue; let resumedOk: Bool; let undoChain: Run; let forward: Run
        }
        let oracle: Oracle
        let cases: [Case]
    }
    struct LegacyCase: Decodable { let id: String; let payload: PolysciasJSONValue }

    static func url(_ name: String) -> URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/fixtures/polyscias-swiftui/\(name)")
    }
    static let fixture = try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url("pool-resume-parity.json")))
    static let legacy: [String: PolysciasJSONValue] = {
        let cases = try! JSONDecoder().decode([LegacyCase].self, from: Data(contentsOf: url("legacy-public-build99-cases.json")))
        return Dictionary(uniqueKeysWithValues: cases.map { ($0.id, $0.payload) })
    }()

    static var poolCases: [Fixture.Case] { fixture.cases.filter { $0.discipline != "threeCushion" } }
    static var threeCushionCases: [Fixture.Case] { fixture.cases.filter { $0.discipline == "threeCushion" } }

    static func payloadText(_ payload: PolysciasJSONValue) -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return String(data: try! encoder.encode(payload), encoding: .utf8)!
    }

    func testOracleIsPinnedToPublicBuild99() {
        XCTAssertEqual(Self.fixture.oracle.indexSha256, "8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c")
        XCTAssertEqual(Self.fixture.oracle.casesSha256, "694168a1ee5b17a339d80d190dadd6060e686d2f45d61fe06794301bc3dd29f7")
        XCTAssertEqual(Self.fixture.cases.count, 61)
        XCTAssertEqual(Self.poolCases.count, 51)
        XCTAssertEqual(Self.threeCushionCases.count, 10)
        XCTAssertTrue(Self.fixture.cases.allSatisfy(\.resumedOk), "the Web engine resumes every saved case")
        XCTAssertEqual(Self.poolCases.filter { $0.breakUndoRestoreInSave != .null }.count, 37)
    }

    struct Tally { var points = 0; var values = 0; var mismatches: [String] = [] }

    func compare(_ id: String, _ point: Fixture.Point, _ engine: PolysciasPool.Engine, _ tally: inout Tally) {
        tally.points += 1
        let actual = engine.snapshot()
        for key in Set(point.state.keys).union(actual.keys).subtracting(PolysciasPool.webOwnedRecordFields).sorted() {
            tally.values += 1
            if point.state[key] != actual[key] { tally.mismatches.append("\(id) \(point.step) \(key): web=\(String(describing: point.state[key]).prefix(300)) swift=\(String(describing: actual[key]).prefix(300))") }
        }
        if point.undoDepth != engine.undoDepth { tally.mismatches.append("\(id) \(point.step) undoDepth web=\(point.undoDepth) swift=\(engine.undoDepth)") }
        let promptOpen = engine.snapshot()["pendingBreakPlayerV61"].map { $0 != .null } ?? false
        if point.breakPromptOpen != promptOpen { tally.mismatches.append("\(id) \(point.step) breakPrompt web=\(point.breakPromptOpen) swift=\(promptOpen)") }
    }

    func resume(_ c: Fixture.Case) throws -> PolysciasPool.Engine {
        let text = Self.payloadText(try XCTUnwrap(Self.legacy[c.id], c.id))
        XCTAssertEqual(PolysciasDigest.sha256Hex(Data(text.utf8)).isEmpty, false)
        let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text), "\(c.id): Build99 reader acceptance")
        XCTAssertEqual(payload.undoHistory.count, c.savedUndoDepth, c.id)
        return try XCTUnwrap(PolysciasPool.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: Self.fixture.oracle.frozenNow), "\(c.id): refused by the port")
    }

    func testEverySavedPoolMatchResumesUndoesAndContinuesLikeTheWebEngine() throws {
        var tally = Tally()
        var accepted = 0
        for c in Self.poolCases {
            var engine = try resume(c)
            accepted += 1
            compare(c.id, c.undoChain.trace[0], engine, &tally)
            for (index, op) in c.undoChain.ops.enumerated() {
                XCTAssertTrue(PolysciasPoolParityTests.apply(op, to: &engine), "\(c.id) \(op)")
                compare(c.id, c.undoChain.trace[index + 1], engine, &tally)
            }
            var forward = try resume(c)
            compare(c.id, c.forward.trace[0], forward, &tally)
            for (index, op) in c.forward.ops.enumerated() {
                XCTAssertTrue(PolysciasPoolParityTests.apply(op, to: &forward), "\(c.id) \(op)")
                compare(c.id, c.forward.trace[index + 1], forward, &tally)
            }
            print("POOL-RESUME \(c.id) memo=\(c.breakUndoRestoreInSave != .null) savedUndo=\(c.savedUndoDepth) undoOps=\(c.undoChain.ops.count) forwardOps=\(c.forward.ops.count)")
        }
        print("POOL-RESUME TOTAL accepted=\(accepted)/\(Self.poolCases.count) points=\(tally.points) fieldValues=\(tally.values) mismatches=\(tally.mismatches.count)")
        XCTAssertEqual(accepted, 51)
        XCTAssertEqual(tally.mismatches, [], tally.mismatches.prefix(12).joined(separator: "\n"))
    }

    /// The memo is accepted only in the shape the Web engine writes.
    func testOtherBreakMemoShapesAreStillRefused() throws {
        let c = try XCTUnwrap(Self.poolCases.first { $0.breakUndoRestoreInSave != .null })
        let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(Self.payloadText(Self.legacy[c.id]!)))
        let now = Self.fixture.oracle.frozenNow
        XCTAssertNotNil(PolysciasPool.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: now))
        guard case .object(let memo)? = payload.state["breakUndoRestoreV697"], case .object(let inner)? = memo["payload"] else { return XCTFail("memo") }
        var variants: [(String, PolysciasJSONValue)] = []
        variants.append(("string", .string("x")))
        variants.append(("negative depth", .object(["undoDepth": .number(-1), "payload": .object(inner)])))
        variants.append(("fractional depth", .object(["undoDepth": .number(1.5), "payload": .object(inner)])))
        variants.append(("extra key", .object(["undoDepth": .number(1), "payload": .object(inner), "x": .bool(true)])))
        var noPlayer = inner; noPlayer.removeValue(forKey: "player"); variants.append(("payload without player", .object(["undoDepth": .number(1), "payload": .object(noPlayer)])))
        var player3 = inner; player3["player"] = .number(3); variants.append(("player 3", .object(["undoDepth": .number(1), "payload": .object(player3)])))
        var stringBalls = inner; stringBalls["pocketedBalls"] = .array([.string("1")]); variants.append(("string ball", .object(["undoDepth": .number(1), "payload": .object(stringBalls)])))
        var numberFlag = inner; numberFlag["scratch"] = .number(1); variants.append(("numeric flag", .object(["undoDepth": .number(1), "payload": .object(numberFlag)])))
        for (name, value) in variants {
            var state = payload.state
            state["breakUndoRestoreV697"] = value
            XCTAssertNil(PolysciasPool.Engine.resume(state: state, undoHistory: payload.undoHistory, now: now), name)
        }
    }

    // MARK: 3 Cushion (10 saves)

    func compare3C(_ id: String, _ point: Fixture.Point, _ engine: PolysciasThreeCushion.Engine, _ tally: inout Tally) {
        tally.points += 1
        let actual = engine.snapshot()
        for key in Set(point.state.keys).union(actual.keys).subtracting(PolysciasThreeCushion.webOwnedRecordFields).sorted() {
            tally.values += 1
            if point.state[key] != actual[key] { tally.mismatches.append("\(id) \(point.step) \(key): web=\(String(describing: point.state[key]).prefix(300)) swift=\(String(describing: actual[key]).prefix(300))") }
        }
        if point.undoDepth != engine.undoDepth { tally.mismatches.append("\(id) \(point.step) undoDepth web=\(point.undoDepth) swift=\(engine.undoDepth)") }
    }

    func apply3C(_ op: String, to engine: inout PolysciasThreeCushion.Engine) -> Bool {
        switch op {
        case "carom": engine.addPoint()
        case "caromSwitch": engine.switchPlayer()
        case "undo": engine.undo()
        default: return false
        }
        return true
    }

    func testEverySaved3CushionMatchResumesUndoesAndContinuesLikeTheWebEngine() throws {
        var tally = Tally()
        for c in Self.threeCushionCases {
            let text = Self.payloadText(try XCTUnwrap(Self.legacy[c.id]))
            let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text), c.id)
            XCTAssertEqual(payload.undoHistory.count, c.savedUndoDepth, c.id)
            for run in [c.undoChain, c.forward] {
                var engine = try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: Self.fixture.oracle.frozenNow), "\(c.id) refused")
                XCTAssertEqual(engine.droppedUndoStates, 0, c.id)
                compare3C(c.id, run.trace[0], engine, &tally)
                for (index, op) in run.ops.enumerated() {
                    XCTAssertTrue(apply3C(op, to: &engine), "\(c.id) \(op)")
                    compare3C(c.id, run.trace[index + 1], engine, &tally)
                }
            }
            print("3C-RESUME \(c.id) savedUndo=\(c.savedUndoDepth) undoOps=\(c.undoChain.ops.count) forwardOps=\(c.forward.ops.count)")
        }
        print("3C-RESUME TOTAL cases=\(Self.threeCushionCases.count) points=\(tally.points) fieldValues=\(tally.values) mismatches=\(tally.mismatches.count)")
        XCTAssertEqual(tally.mismatches, [], tally.mismatches.prefix(12).joined(separator: "\n"))
    }

    /// 3 Cushion saved with 300 Undo states in the native archive and resumed: every Undo equals the live engine's.
    func testThreeCushionSaveResumeAndUndoUpTo300() throws {
        let c = try XCTUnwrap(Self.threeCushionCases.first)
        let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(Self.payloadText(Self.legacy[c.id]!)))
        let now = Self.fixture.oracle.frozenNow
        var start = payload.state
        start["goals"] = .object(["1": .number(999), "2": .number(999)]) // synthetic: a long match that does not end before 300 actions
        var live = try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: start, undoHistory: [], now: now))
        var count = 0
        // Mostly points: 3 Cushion ends in a draw after 25 innings, so turn changes are kept few (one every 15 actions).
        while live.undoDepth < 300 && count < 1_000 { if count % 15 == 14 { live.switchPlayer() } else { live.addPoint() }; count += 1 }
        XCTAssertEqual(live.undoDepth, 300)
        let archived = PolysciasInProgressArchive.Payload(savedAt: "s", state: live.snapshot(), undoHistory: live.undoHistory)
        let decoded = try PolysciasInProgressArchive.decode(try PolysciasInProgressArchive.encode(archived))
        var resumed = try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: decoded.state, undoHistory: decoded.undoHistory, now: now))
        XCTAssertEqual(resumed.undoDepth, 300)
        XCTAssertEqual(resumed.snapshot(), live.snapshot())
        for step in 1...300 {
            live.undo(); resumed.undo()
            XCTAssertEqual(resumed.snapshot(), live.snapshot(), "Undo \(step)")
            if resumed.snapshot() != live.snapshot() { break }
        }
    }

    // MARK: r2 (Codex malformed review): 17 malformed variants are refused or their invalid Undo states are not imported

    struct MalformedCase: Decodable { let id: String; let payload: PolysciasJSONValue; let undoDepth: Int }

    func testMalformedVariantsAreRefusedOrTheirInvalidUndoStatesAreNotImported() throws {
        let cases = try JSONDecoder().decode([MalformedCase].self, from: Data(contentsOf: Self.url("gate2-malformed-cases.json")))
        XCTAssertEqual(cases.count, 17)
        let now = Self.fixture.oracle.frozenNow
        for c in cases {
            let text = Self.payloadText(c.payload)
            guard let payload = PolysciasInProgressArchive.fromBuild99(text) else { print("MALFORMED \(c.id): refused by the Build99 reader check"); continue }
            guard let engine = PolysciasPool.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: now) else {
                print("MALFORMED \(c.id): refused by the port"); continue
            }
            // Resumed: only allowed when the CURRENT state is valid and the invalid saved Undo state was not imported.
            XCTAssertTrue(c.id.hasPrefix("malformed:undo-"), "\(c.id) must not resume")
            XCTAssertLessThan(engine.undoDepth, payload.undoHistory.count, c.id)
            XCTAssertNotNil(engine.undoImportStop, c.id)
            for entry in engine.undoHistory {
                let restored = try XCTUnwrap(PolysciasPool.restore(entry))
                XCTAssertTrue(PolysciasPool.isInDomain(restored, discipline: engine.discipline), c.id)
                XCTAssertEqual(restored["currentGameSessionIdV104"], engine.snapshot()["currentGameSessionIdV104"], c.id)
            }
            print("MALFORMED \(c.id): resumed with \(engine.undoDepth)/\(payload.undoHistory.count) Undo states, stop: \(engine.undoImportStop ?? "-")")
        }
    }
}
