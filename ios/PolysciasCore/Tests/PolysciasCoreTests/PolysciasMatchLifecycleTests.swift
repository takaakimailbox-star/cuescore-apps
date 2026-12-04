import XCTest
@testable import PolysciasCore

// Gate2 resume (2026-11-25): the native session lifecycle (start -> play -> complete -> history -> Return / Undo -> complete -> Home -> restart,
// Back, break-screen Back) against Codex's public-Web oracles, plus process kills and full-device faults at every write of the completion and
// return commits. Synthetic data only (the 18 synthetic history records of the oracle).

final class PolysciasMatchLifecycleTests: XCTestCase {
    typealias J = PolysciasJSONValue
    var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-lifecycle-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    static let frozen = ISO8601DateFormatter.polyscias.date(from: "2027-01-15T08:00:00.000Z")!

    func store(_ io: PolysciasFileIO = PolysciasDiskIO()) -> PolysciasNativeStore { PolysciasNativeStore(root: root, io: io) }
    func session(_ io: PolysciasFileIO = PolysciasDiskIO(), sessionId: String = "60000000-0000-4000-8000-000000000001") throws -> PolysciasNativeMatchSession {
        let s = PolysciasNativeMatchSession(store: store(io), clock: { Self.frozen }, makeSessionId: { sessionId })
        s.catalog = try PolysciasScorePayloadParityTests.catalog()
        s.language = "ja"
        return s
    }
    func history() throws -> [J] { try PolysciasMatchRecord.readHistory(try store().value(forKey: PolysciasNativeMatchSession.historyKey)) }
    func ids(_ records: [J]) -> [String] { records.map { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) } }

    /// Start like the public normal UI (setup -> start -> break screen OK with nothing selected), as the oracle case did.
    func startCase(_ c: PolysciasCompletionParityTests.Fixture.Case, _ s: PolysciasNativeMatchSession) throws {
        let setup = PolysciasCompletionParityTests.setup(from: c.beforeFinish.state)
        XCTAssertEqual(s.start(setup), .started, c.id)
        if s.snapshot?["pendingBreakPlayerV61"].map({ $0 != .null }) == true {
            XCTAssertEqual(s.breakBack, .interruptConfirm, "\(c.id): a new match's break screen asks to interrupt")
            XCTAssertEqual(s.perform(.breakSave), .saved, c.id)
        }
        if c.id == "winner2:rotation" { XCTAssertEqual(s.perform(.switchTurn), .saved) }
    }
    func winning(_ c: PolysciasCompletionParityTests.Fixture.Case) -> PolysciasNativeMatchSession.Operation {
        if c.sport == "threeCushion" { return c.winningAction["type"] == .string("caromSwitch") ? .caromSwitch : .carom }
        return .pocket(Int(PolysciasThreeCushion.jsNumber(c.winningAction["ball"])))
    }
    /// Plays from the start point to the oracle's before-winning point by replaying the oracle's own steps is not needed: the oracle's
    /// winning loop pocketed / caromed until the end, so the native session repeats the same action until the match ends.
    func playToEnd(_ c: PolysciasCompletionParityTests.Fixture.Case, _ s: PolysciasNativeMatchSession) -> PolysciasNativeMatchSession.StepOutcome {
        var last: PolysciasNativeMatchSession.StepOutcome = .notApplied
        for _ in 0..<160 {
            if c.sport == "threeCushion" {
                last = s.perform(winning(c))
            } else {
                // The oracle tapped the desired ball if enabled, else the first enabled ball.
                let used = PolysciasMatchRecord.array(s.snapshot?["usedBalls"]).map { Int(PolysciasThreeCushion.jsNumber($0)) }
                let count = c.sport == "9ball" || c.sport == "jpa9" ? 9 : c.sport == "10ball" ? 10 : 15
                let desired = Int(PolysciasThreeCushion.jsNumber(c.winningAction["ball"]))
                // completion-ui-oracle-tenball-r3 pocketed 1...10 in order (an early 10 is re-spotted in 10-Ball, not a finish).
                let lowest = (1...count).first { !used.contains($0) } ?? desired
                let ball = c.sport == "10ball" ? lowest : (used.contains(desired) ? lowest : desired)
                last = s.perform(.pocket(ball))
                if s.snapshot?["pendingBreakPlayerV61"].map({ $0 != .null }) == true, s.snapshot?["gameEnded"] != .bool(true) { _ = s.perform(.breakSave) }
            }
            if case .completed = last { return last }
            if case .saveFailed = last { return last }
        }
        return last
    }

    // MARK: Normal flow against the public oracle

    func testNormalMatchLifecycleMatchesThePublicNormalUiFlow() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        var mismatches: [String] = []
        for c in fixture.cases {
            try? FileManager.default.removeItem(at: root)
            try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
            let sessionId = PolysciasThreeCushion.jsString(c.beforeFinish.state["currentGameSessionIdV104"]!)
            let s = try session(sessionId: sessionId)
            try startCase(c, s)
            func diff(_ label: String, _ web: J, _ native: J) {
                var out: [String] = []
                PolysciasScorePayloadParityTests.diff(web, native, into: &out)
                mismatches += out.map { "\(c.id) \(label) \($0)" }
            }
            diff("start", .object(c.beforeFinish.state), .object(s.snapshot ?? [:]))
            let outcome = playToEnd(c, s)
            XCTAssertEqual(outcome, .completed(recordId: sessionId), c.id)
            diff("completed-result", .object(c.points["completed-result"]!.state), .object(s.snapshot ?? [:]))
            diff("history", .array(c.historyAfterFinish), .array(try history()))
            let restartAtResult = try session()
            XCTAssertEqual(restartAtResult.load(), .noMatch, "\(c.id): a kill on the result screen does not resume a completed match")
            XCTAssertEqual(s.returnToGame(), .saved, c.id)
            diff("returned-review", .object(c.points["returned-review"]!.state), .object(s.snapshot ?? [:]))
            XCTAssertEqual(ids(try history()), c.points["returned-review"]!.historyIds, c.id)
            let restartInReview = try session()
            if case .resumed = restartInReview.load() {} else { XCTFail("\(c.id): review mode is an in-progress match again") }
            XCTAssertEqual(s.perform(.undo), .saved, c.id)
            diff("undo-after-result", .object(c.points["undo-after-result"]!.state), .object(s.snapshot ?? [:]))
            XCTAssertEqual(s.perform(winning(c)), .completed(recordId: sessionId), c.id)
            diff("completed-again", .object(c.points["completed-again"]!.state), .object(s.snapshot ?? [:]))
            XCTAssertEqual(try history().count, c.points["completed-again"]!.historyLength, "\(c.id): exactly one record")
            s.leaveResult()
            XCTAssertNil(s.engine)
            let restart = try session()
            XCTAssertEqual(restart.load(), .noMatch, "\(c.id): Home after the result: nothing to resume")
            XCTAssertEqual(try history().count, c.historyBefore.count + 1)
        }
        print("LIFECYCLE-SESSION TOTAL cases=\(fixture.cases.count) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }

    // MARK: Kills and faults during the completion commit

    /// Rotation, race to 1 (the oracle's normal-UI start), seeded history of 18 records and a Build99 raw save of another match that must
    /// never come back. The process dies after each possible number of writes of the winning step.
    func testAKillAtEveryWriteOfTheCompletionNeverLosesOrDuplicatesTheRecordOrResurrectsAMatch() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        let c = try XCTUnwrap(fixture.cases.first { $0.id == "final:rotation" })
        let legacy = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy["9ball:switch3"]))
        var outcomes: [String] = []
        for crashAfter in 0...12 {
            try? FileManager.default.removeItem(at: root)
            try store().setValue(legacy, forKey: PolysciasNativeMatchSession.legacyKey)
            try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
            let setupSession = try session()
            try startCase(c, setupSession)
            let beforeWinning = try XCTUnwrap(setupSession.snapshot)
            let io = FaultIO(); io.crashAfterWrites = crashAfter
            let dying = try session(io)
            if case .resumed = dying.load() {} else { XCTFail("resume before the winning step"); continue }
            let outcome = dying.perform(winning(c))
            // The process is gone here. A new launch:
            let next = try session()
            let loaded = next.load()
            let records = try history()
            XCTAssertTrue(records.count == 18 || records.count == 19, "crash \(crashAfter): history \(records.count)")
            XCTAssertEqual(Set(ids(records)).count, records.count, "crash \(crashAfter): no duplicate record")
            XCTAssertEqual(try store().value(forKey: PolysciasNativeMatchSession.legacyKey), legacy, "the Build99 save is never modified")
            switch loaded {
            case .noMatch:
                XCTAssertEqual(records.count, 19, "crash \(crashAfter): no match only when the record is in the history")
            case .resumed(let source, _, _, _):
                XCTAssertEqual(source, "native", "crash \(crashAfter): never the old Build99 match")
                XCTAssertEqual(records.count, 18)
                XCTAssertEqual(next.snapshot, beforeWinning, "crash \(crashAfter): the match resumes before the winning step")
                XCTAssertEqual(next.perform(winning(c)), .completed(recordId: "60000000-0000-4000-8000-000000000001"), "the retry completes")
                XCTAssertEqual(try history().count, 19)
            default:
                XCTFail("crash \(crashAfter): \(loaded)")
            }
            XCTAssertEqual(try session().load(), .noMatch, "crash \(crashAfter): after recovery nothing resumes")
            outcomes.append("\(crashAfter):\(outcome == .completed(recordId: "60000000-0000-4000-8000-000000000001") ? "done" : "died")/\(loaded)")
        }
        print("COMPLETION-KILL MATRIX \(outcomes.joined(separator: " | "))")
    }

    func testAFullDeviceAtEveryWriteOfTheCompletionKeepsEverythingAndRetryFinishes() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        let c = try XCTUnwrap(fixture.cases.first { $0.id == "final:9ball" })
        for failAt in 1...8 {
            try? FileManager.default.removeItem(at: root)
            try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
            try startCase(c, try session())
            let io = FaultIO(); io.fullDiskOnWrite = failAt
            let s = try session(io)
            _ = s.load()
            let outcome = s.perform(winning(c))
            if outcome == .completed(recordId: "60000000-0000-4000-8000-000000000001") { continue }   // the commit needed fewer writes
            XCTAssertEqual(outcome, .saveFailed(.deviceStorageFull), "fail \(failAt)")
            XCTAssertEqual(s.perform(.undo), .stopped, "fail \(failAt): nothing runs ahead of the disk")
            XCTAssertTrue([18, 19].contains(try history().count), "fail \(failAt): old history kept (or the record already in)")
            XCTAssertTrue(s.retrySave(), "fail \(failAt): retry after space is freed")
            XCTAssertEqual(try history().count, 19, "fail \(failAt)")
            XCTAssertEqual(try session().load(), .noMatch)
        }
    }

    // MARK: Return to game: kills

    func testAKillDuringReturnToGameLeavesEitherTheCompletedRecordOrTheReviewMatchNeverNeitherOrBoth() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        let c = try XCTUnwrap(fixture.cases.first { $0.id == "final:straightPool" })
        for crashAfter in 0...8 {
            try? FileManager.default.removeItem(at: root)
            try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
            let io = FaultIO()
            let s = try session(io)
            try startCase(c, s)
            XCTAssertEqual(playToEnd(c, s), .completed(recordId: "60000000-0000-4000-8000-000000000001"))
            io.crashAfterWrites = io.writes + crashAfter
            _ = s.returnToGame()
            let next = try session()
            let loaded = next.load()
            let inHistory = ids(try history()).contains("60000000-0000-4000-8000-000000000001")
            switch loaded {
            case .noMatch: XCTAssertTrue(inHistory, "crash \(crashAfter): the completed match stays in the history")
            case .resumed: XCTAssertFalse(inHistory, "crash \(crashAfter): back in review mode without the record")
                XCTAssertEqual(next.snapshot?["reviewMode"], .bool(true))
            default: XCTFail("crash \(crashAfter): \(loaded)")
            }
        }
    }

    // MARK: Return to game: full device + retry (Codex Review02)

    /// Codex Review02: the Return's history write failed with ENOSPC, the failure left no pending write, and the retry saved the ended match
    /// over the returning intent (relaunch resumed an ended, record-saved match; history still 19). Now every write of the Return can fail:
    /// retry finishes the Return (review state, record removed, adopted in memory) and a relaunch agrees; without retry a relaunch shows either
    /// the completed match closed (record in history) or the review state (record removed), never an ended match.
    func testAFullDeviceAtEachWriteOfReturnToGameThenRetryOrRelaunchStaysCoherent() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        let c = try XCTUnwrap(fixture.cases.first { $0.id == "final:rotation" })
        let id = "60000000-0000-4000-8000-000000000001"
        for retry in [true, false] {
            for failAt in 1...6 {
                try? FileManager.default.removeItem(at: root)
                try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
                let io = FaultIO()
                let s = try session(io)
                try startCase(c, s)
                XCTAssertEqual(playToEnd(c, s), .completed(recordId: id))
                XCTAssertEqual(try history().count, 19)
                io.fullDiskOnWrite = io.writes + failAt
                let outcome = s.returnToGame()
                let label = "fail \(failAt) retry \(retry)"
                if outcome == .saved {   // the failing write came after the Return's writes
                    XCTAssertEqual(s.snapshot?["reviewMode"], .bool(true), label); continue
                }
                XCTAssertEqual(outcome, .saveFailed(.deviceStorageFull), label)
                XCTAssertNotEqual(s.snapshot?["reviewMode"] == .bool(true) && s.hasPendingWrite == false, true, "\(label): no silent half state")
                if retry {
                    if s.hasPendingWrite { XCTAssertTrue(s.retrySave(), label) } else { XCTAssertEqual(s.returnToGame(), .saved, "\(label): Return tapped again") }
                    XCTAssertEqual(s.snapshot?["reviewMode"], .bool(true), label)
                    XCTAssertEqual(s.snapshot?["gameEnded"], .bool(false), label)
                    XCTAssertEqual(s.snapshot?["currentGameRecordSaved"], .bool(false), label)
                    XCTAssertEqual(try history().count, 18, label)
                    let next = try session()
                    guard case .resumed = next.load() else { XCTFail("\(label): review state resumes"); continue }
                    XCTAssertEqual(next.snapshot?["reviewMode"], .bool(true), label)
                    XCTAssertEqual(next.snapshot?["gameEnded"], .bool(false), label)
                    XCTAssertEqual(next.snapshot, s.snapshot, "\(label): disk = memory")
                    XCTAssertEqual(next.perform(.undo), .saved, "\(label): Undo works in review mode")
                } else {
                    let next = try session()
                    let loaded = next.load()
                    let inHistory = ids(try history()).contains(id)
                    switch loaded {
                    case .noMatch: XCTAssertTrue(inHistory, "\(label): completed match closed, record kept")
                    case .resumed:
                        XCTAssertFalse(inHistory, label)
                        XCTAssertEqual(next.snapshot?["reviewMode"], .bool(true), label)
                        XCTAssertEqual(next.snapshot?["gameEnded"], .bool(false), label)
                    default: XCTFail("\(label): \(loaded)")
                    }
                }
            }
        }
    }

    func testAnEndedMatchIsNeverSavedOrResumedAsAnInProgressMatch() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        let c = try XCTUnwrap(fixture.cases.first { $0.id == "final:9ball" })
        let s = try session()
        try startCase(c, s)
        XCTAssertEqual(playToEnd(c, s), .completed(recordId: "60000000-0000-4000-8000-000000000001"))
        XCTAssertTrue(s.retrySave(), "nothing to save")
        XCTAssertTrue(try store().value(forKey: PolysciasNativeMatchSession.nativeKey)?.contains("noActive") == true, "the completion marker stays")
        // An archive of an ended match written by anything else is refused and left in place.
        let ended = try PolysciasInProgressArchive.encode(.init(savedAt: "2027-01-15T08:00:00.000Z", state: try XCTUnwrap(s.snapshot), undoHistory: []))
        try store().setValue(ended, forKey: PolysciasNativeMatchSession.nativeKey)
        XCTAssertEqual(try session().load(), .refused(source: "native"))
        XCTAssertEqual(try store().value(forKey: PolysciasNativeMatchSession.nativeKey), ended)
    }

    /// Codex marker probe (Review02): an unknown marker version or a completing marker whose record / archive do not fit is refused and left
    /// unchanged, and the history is not touched.
    func testUnknownOrMalformedLifecycleMarkersAreRefusedAndPreserved() throws {
        try store().setValue("[]", forKey: PolysciasNativeMatchSession.historyKey)
        let cases = [
            #"{"format":"polyscias.native.match-lifecycle","version":999,"at":"2027-01-15T08:00:00.000Z","phase":"noActive","reason":"completed","sessionId":null}"#,
            #"{"format":"polyscias.native.match-lifecycle","version":1,"at":"2027-01-15T08:00:00.000Z","phase":"completing","recordId":"x","record":"not a record","archive":"broken"}"#,
            #"{"format":"polyscias.native.match-lifecycle","version":1,"at":"2027-01-15T08:00:00.000Z","phase":"completing","recordId":"x","record":{"id":"y","players":{}},"archive":"broken"}"#,
            #"{"format":"polyscias.native.match-lifecycle","version":1,"at":"2027-01-15T08:00:00.000Z","phase":"returning","recordId":"x","archive":"broken"}"#,
            #"{"format":"polyscias.native.match-lifecycle","version":1,"at":"2027-01-15T08:00:00.000Z","phase":"noActive","reason":7}"#,
            #"{"format":"polyscias.native.match-lifecycle","version":1,"at":"2027-01-15T08:00:00.000Z","phase":"somethingElse"}"#
        ]
        for text in cases {
            try store().setValue(text, forKey: PolysciasNativeMatchSession.nativeKey)
            XCTAssertEqual(try session().load(), .refused(source: "native"), text)
            XCTAssertEqual(try store().value(forKey: PolysciasNativeMatchSession.nativeKey), text, "left unchanged")
            XCTAssertEqual(try history().count, 0, "history untouched")
        }
    }

    // MARK: Back

    func testBackEndsTheMatchWithoutARecordAndTheBuild99SaveNeverReturns() throws {
        let legacy = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy["rotation:switch3"]))
        try store().setValue(legacy, forKey: PolysciasNativeMatchSession.legacyKey)
        try store().setValue("[]", forKey: PolysciasNativeMatchSession.historyKey)
        let s = try session()
        guard case .resumed(let source, _, _, _) = s.load() else { return XCTFail("the Build99 match resumes") }
        XCTAssertEqual(source, "build99")
        XCTAssertTrue(s.endWithBack())
        XCTAssertNil(s.engine)
        XCTAssertEqual(try session().load(), .noMatch, "the old raw save is not read again after Back")
        XCTAssertEqual(try store().value(forKey: PolysciasNativeMatchSession.legacyKey), legacy, "kept, unchanged")
        XCTAssertEqual(try history().count, 0, "Back adds no record")
        // A failing Back keeps the match open (nothing deleted).
        try? FileManager.default.removeItem(at: root)
        try store().setValue(legacy, forKey: PolysciasNativeMatchSession.legacyKey)
        let io = FaultIO(); io.fullDiskOnWrite = 1
        let failing = try session(io)
        _ = failing.load()
        XCTAssertFalse(failing.endWithBack())
        XCTAssertNotNil(failing.engine)
    }

    /// Codex back-ui-oracle.json: 6 disciplines, normal UI with default races, Back cancelled (nothing changes) then accepted (save gone,
    /// session id null, history unchanged, nothing to resume). The native session after the same start (+ one step) ends the same way.
    func testBackOnEachDisciplineAfterANormalStart() throws {
        let fixture = try PolysciasCompletionParityTests.fixture()
        for c in fixture.cases where c.id.hasPrefix("final:") {
            try? FileManager.default.removeItem(at: root)
            try store().setValue(PolysciasMatchRecord.encodeHistory(c.historyBefore), forKey: PolysciasNativeMatchSession.historyKey)
            let s = try session()
            try startCase(c, s)
            XCTAssertEqual(s.perform(c.sport == "threeCushion" ? .caromSwitch : .switchTurn), .saved)
            let before = s.snapshot
            if case .resumed = try session().load() {} else { XCTFail("\(c.id): interrupted by a kill = resumable") }
            XCTAssertEqual(s.snapshot, before, "cancel = nothing happens")
            XCTAssertTrue(s.endWithBack())
            XCTAssertEqual(try session().load(), .noMatch, c.id)
            XCTAssertEqual(try history().count, c.historyBefore.count, c.id)
        }
    }

    // MARK: Break screen Back

    func testBreakScreenBackPathsFollowThePublicSourceRules() throws {
        let setup = PolysciasMatchSetup(gameType: "rotation", names: ["A", "B"], registeredIds: [nil, nil], raceValues: ["120", "120"])
        let s = try session()
        XCTAssertEqual(s.start(setup), .started)
        XCTAssertEqual(s.breakBack, .interruptConfirm, "new-match break screen")
        // A kill now: the next launch resumes the open break screen with source "game" (restoreBreakPromptFromUndoV697).
        let resumed = try session()
        if case .resumed = resumed.load() {} else { XCTFail() }
        XCTAssertEqual(resumed.breakBack, .unenteredConfirm)
        XCTAssertEqual(resumed.closeBreakFromBack(), .saved, "閉じる: the prompt closes, the match goes on")
        XCTAssertNil(resumed.breakBack)
        let again = try session()
        _ = again.load()
        XCTAssertEqual(again.snapshot?["pendingBreakPlayerV61"], .null, "closed state saved")
        // Interrupt on the new-match break screen: the new match is dropped.
        let fresh = try session(sessionId: "70000000-0000-4000-8000-000000000002")
        XCTAssertEqual(fresh.start(setup), .started)
        XCTAssertTrue(fresh.interruptNewMatchFromBreak())
        XCTAssertEqual(try session().load(), .noMatch)
    }

    func testStartReplacesTheSingleSaveAndCarriesTheRecordingModeOfTheLastMatch() throws {
        let s = try session()
        let simple = PolysciasMatchSetup(gameType: "rotation", names: ["A", "B"], registeredIds: [nil, nil], raceValues: ["5", "5"])
        XCTAssertEqual(s.start(simple), .started)
        XCTAssertEqual(s.snapshot?["recordingModeV611"], .string("detail"))
        XCTAssertEqual(s.start(PolysciasMatchSetup(gameType: "rotation", names: ["A", "B"], registeredIds: [nil, nil], raceValues: ["0", "5"])),
                       .invalidSetup(.invalidGoal(slot: 1, min: 1, max: 1000)))
        XCTAssertEqual(s.start(PolysciasMatchSetup(gameType: "threeCushion", names: ["", ""], registeredIds: [nil, nil], raceValues: ["101", "20"])),
                       .invalidSetup(.invalidGoal(slot: 1, min: 1, max: 100)))
        XCTAssertEqual(s.start(PolysciasMatchSetup(gameType: "jpa9Ball", names: ["", ""], registeredIds: [nil, nil], raceValues: ["", ""], jpaSkillLevels: [3, 7])), .started)
        XCTAssertEqual(s.snapshot?["goals"], .object(["1": .number(25), "2": .number(55)]), "JPA9_SL_TARGETS")
        XCTAssertEqual(s.snapshot?["playerNames"], .object(["1": .string("Player 1"), "2": .string("Player 2")]))
    }
}
