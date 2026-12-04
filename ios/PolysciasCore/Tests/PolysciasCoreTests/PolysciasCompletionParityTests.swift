import XCTest
@testable import PolysciasCore

// Gate2 resume (2026-11-25): the native completed record, history list and result lifecycle against Codex's independent oracles on public
// Build99 e755 (normal UI, JA, fixed time, 18 synthetic history records): 6 disciplines + 3 Cushion 25-inning draw + Rotation winner 2
// (tests/fixtures/polyscias-swiftui/completion-lifecycle-oracle.json, compacted from the oracle files by
// scripts/compact-polyscias-completion-oracle.mjs). Every field of the record and of the 73-field state is compared.

final class PolysciasCompletionParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    struct Fixture: Decodable {
        struct Snap: Decodable { let state: [String: J]; let undo: [[String: J]] }
        struct Point: Decodable { let state: [String: J]; let undoLength: Int; let historyIds: [String]; let historyLength: Int; let rawPresent: Bool }
        struct Case: Decodable {
            let id: String; let sport: String; let winningAction: [String: J]; let resumeAtHome: Bool
            let beforeFinish: Snap; let beforeWinning: Snap; let historyBefore: [J]; let record: J; let historyAfterFinish: [J]
            let points: [String: Point]; let recordAgain: J
        }
        let frozenNow: String; let language: String; let cases: [Case]
    }

    static func fixture() throws -> Fixture {
        try JSONDecoder().decode(Fixture.self, from: Data(contentsOf: PolysciasPoolResumeParityTests.url("completion-lifecycle-oracle.json")))
    }

    enum Either {
        case pool(PolysciasPool.Engine), carom(PolysciasThreeCushion.Engine)
        var snapshot: [String: J] { switch self { case .pool(let e): return e.snapshot(); case .carom(let e): return e.snapshot() } }
        var undoDepth: Int { switch self { case .pool(let e): return e.undoDepth; case .carom(let e): return e.undoDepth } }
        var undoEntries: [[String: J]] { switch self { case .pool(let e): return e.undoHistory; case .carom(let e): return e.undoHistory } }
        var winner: Int? { switch self { case .pool(let e): return e.checkWinnerValue; case .carom(let e): return e.checkWinnerValue } }
        mutating func win(_ action: [String: J]) {
            switch self {
            case .pool(var e): e.pocket(Int(PolysciasThreeCushion.jsNumber(action["ball"]))); self = .pool(e)
            case .carom(var e):
                if action["type"] == .string("caromSwitch") { e.switchPlayer() } else { e.addPoint() }
                self = .carom(e)
            }
        }
        mutating func mark(_ id: J) { switch self { case .pool(var e): e.markRecordSaved(id: id); self = .pool(e); case .carom(var e): e.markRecordSaved(id: id); self = .carom(e) } }
        mutating func dismiss() { switch self { case .pool(var e): e.dismissResultToGame(); self = .pool(e); case .carom(var e): e.dismissResultToGame(); self = .carom(e) } }
        mutating func undo() { switch self { case .pool(var e): e.undo(); self = .pool(e); case .carom(var e): e.undo(); self = .carom(e) } }
    }

    func testCompletedRecordHistoryAndResultLifecycleMatchThePublicBuild99() throws {
        let fixture = try Self.fixture()
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        XCTAssertEqual(fixture.cases.count, 9)
        var mismatches: [String] = []
        var compared = 0
        func diff(_ label: String, _ web: J, _ native: J) {
            var out: [String] = []
            PolysciasScorePayloadParityTests.diff(web, native, into: &out)
            compared += 1
            mismatches += out.map { "\(label) \($0)" }
        }
        for c in fixture.cases {
            var engine: Either
            if c.sport == "threeCushion" {
                engine = .carom(try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: c.beforeWinning.state, undoHistory: c.beforeWinning.undo, now: fixture.frozenNow), c.id))
            } else {
                engine = .pool(try XCTUnwrap(PolysciasPool.Engine(snapshot: c.beforeWinning.state, undoHistory: c.beforeWinning.undo, now: fixture.frozenNow), c.id))
            }
            diff("\(c.id) before-winning(state round trip)", .object(c.beforeWinning.state), .object(engine.snapshot))
            engine.win(c.winningAction)
            let winner = try XCTUnwrap(engine.winner, "\(c.id): no winner after the winning action")
            let ended = engine.snapshot
            XCTAssertEqual(ended["gameEnded"], .bool(true), c.id)
            let record = try XCTUnwrap(PolysciasMatchRecord.build(snapshot: ended, winner: Double(winner), endedAt: fixture.frozenNow, language: fixture.language, catalog: catalog))
            diff("\(c.id) record", c.record, record)
            engine.mark(record["id"]!)
            diff("\(c.id) completed-result", .object(c.points["completed-result"]!.state), .object(engine.snapshot))
            // Codex Review03: the Undo entries keep the record fields they had when they were taken (public: saved false, id null).
            for (index, entry) in engine.undoEntries.enumerated() {
                diff("\(c.id) completed-result undo[\(index)].record", .object(["saved": .bool(false), "id": .null]),
                     .object(["saved": entry["currentGameRecordSaved"] ?? .null, "id": entry["currentGameRecordIdV100"] ?? .null]))
            }
            XCTAssertEqual(engine.undoDepth, c.points["completed-result"]!.undoLength, c.id)
            let before = try PolysciasMatchRecord.readHistory(PolysciasMatchRecord.encodeHistory(c.historyBefore))
            diff("\(c.id) history after finish", .array(c.historyAfterFinish), .array(before + [record]))
            engine.dismiss()
            diff("\(c.id) returned-review", .object(c.points["returned-review"]!.state), .object(engine.snapshot))
            XCTAssertEqual(c.points["returned-review"]!.historyIds, before.map { PolysciasThreeCushion.jsString($0["id"]!) }, c.id)
            XCTAssertEqual(engine.undoDepth, c.points["returned-review"]!.undoLength, c.id)
            engine.undo()
            diff("\(c.id) undo-after-result", .object(c.points["undo-after-result"]!.state), .object(engine.snapshot))
            XCTAssertEqual(engine.undoDepth, c.points["undo-after-result"]!.undoLength, c.id)
            engine.win(c.winningAction)
            let again = try XCTUnwrap(engine.winner)
            let record2 = try XCTUnwrap(PolysciasMatchRecord.build(snapshot: engine.snapshot, winner: Double(again), endedAt: fixture.frozenNow, language: fixture.language, catalog: catalog))
            diff("\(c.id) record again", c.recordAgain, record2)
            engine.mark(record2["id"]!)
            diff("\(c.id) completed-again", .object(c.points["completed-again"]!.state), .object(engine.snapshot))
            diff("\(c.id) home-after-completed", .object(c.points["home-after-completed"]!.state), .object(engine.snapshot))
            XCTAssertEqual(c.points["completed-again"]!.historyLength, before.count + 1, c.id)
            XCTAssertFalse(c.resumeAtHome)
        }
        print("COMPLETION-LIFECYCLE TOTAL cases=\(fixture.cases.count) comparisons=\(compared) mismatches=\(mismatches.count)")
        if let path = ProcessInfo.processInfo.environment["POLYSCIAS_MISMATCH_OUT"] { try? mismatches.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8) }
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(30).joined(separator: "\n"))
    }

    /// The setup inputs the public screen had (names, registered players, Race to / SL, starter) read back from the started state.
    static func setup(from s: [String: J]) -> PolysciasMatchSetup {
        func str(_ v: J?) -> String { if case .string(let t)? = v { return t }; return "" }
        func num(_ v: J?) -> String { PolysciasInProgressSnapshot.jsNumberToString(PolysciasThreeCushion.jsNumber(v)) }
        return PolysciasMatchSetup(gameType: str(s["activeGameTypeV1"]), names: [str(s["playerNames"]?["1"]), str(s["playerNames"]?["2"])],
                                   registeredIds: [s["selectedRegisteredPlayer"]?["1"].flatMap { if case .string(let t) = $0 { return t }; return nil },
                                                   s["selectedRegisteredPlayer"]?["2"].flatMap { if case .string(let t) = $0 { return t }; return nil }],
                                   raceValues: [num(s["goals"]?["1"]), num(s["goals"]?["2"])],
                                   jpaSkillLevels: [PolysciasThreeCushion.jsNumber(s["jpa9SkillLevelsV1"]?["1"]), PolysciasThreeCushion.jsNumber(s["jpa9SkillLevelsV1"]?["2"])],
                                   starter: PolysciasThreeCushion.jsNumber(s["startingPlayer"]) == 2 ? 2 : 1, season: str(s["currentMatchSeasonV38"]))
    }

    /// Normal-UI start (Home -> setup -> start -> break screen OK with nothing selected) against the public state and Undo at that point.
    func testNewMatchStartMatchesThePublicStartProGame() throws {
        let fixture = try Self.fixture()
        var mismatches: [String] = []
        var compared = 0
        for c in fixture.cases {
            let web = c.beforeFinish.state
            let sessionId = PolysciasThreeCushion.jsString(try XCTUnwrap(web["currentGameSessionIdV104"]))
            let initial = try PolysciasMatchStart.initialState(Self.setup(from: web), now: fixture.frozenNow, sessionId: sessionId).get()
            var nativeState: [String: J], nativeUndo: [[String: J]]
            if c.sport == "threeCushion" {
                let engine = try XCTUnwrap(PolysciasThreeCushion.Engine.start(initial: initial, now: fixture.frozenNow), c.id)
                nativeState = engine.snapshot(); nativeUndo = engine.undoHistory
            } else {
                var engine = try XCTUnwrap(PolysciasPool.Engine.start(initial: initial, now: fixture.frozenNow), c.id)
                if engine.snapshot()["pendingBreakPlayerV61"] != .null { engine.saveBreakFromScreen() }
                // completion-ui-oracle-winner2.json presses Switch once after the break before its start point (record winner 1).
                if c.id == "winner2:rotation" { engine.switchPlayer() }
                nativeState = engine.snapshot(); nativeUndo = engine.undoHistory
            }
            var out: [String] = []
            PolysciasScorePayloadParityTests.diff(.object(web), .object(nativeState), into: &out)
            PolysciasScorePayloadParityTests.diff(.array(c.beforeFinish.undo.map { .object($0) }), .array(nativeUndo.map { .object($0) }), "undo", into: &out)
            compared += 1
            mismatches += out.map { "\(c.id) \($0)" }
        }
        print("NEW-MATCH-START TOTAL cases=\(fixture.cases.count) mismatches=\(mismatches.count)")
        if let path = ProcessInfo.processInfo.environment["POLYSCIAS_MISMATCH_OUT"] { try? mismatches.joined(separator: "\n").write(toFile: path + ".start", atomically: true, encoding: .utf8) }
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(30).joined(separator: "\n"))
    }

    func testToFixedTiesRoundUpLikeEcmaScript() {
        XCTAssertEqual(PolysciasMatchRecord.toFixedNumber(1.0 / 16.0, 3), 0.063)   // (0.0625).toFixed(3) === "0.063"
        XCTAssertEqual(PolysciasMatchRecord.toFixedNumber(3.0 / 16.0, 3), 0.188)
        XCTAssertEqual(PolysciasMatchRecord.toFixedNumber(1.0 / 3.0, 3), 0.333)
        XCTAssertEqual(PolysciasMatchRecord.toFixedNumber(2.0 / 3.0, 3), 0.667)
        XCTAssertEqual(PolysciasMatchRecord.toFixedNumber(1.005, 2), 1)          // 1.005 is below 1.005 in binary: "1.00"
    }
}
