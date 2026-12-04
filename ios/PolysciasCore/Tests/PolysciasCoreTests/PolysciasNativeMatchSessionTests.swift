import XCTest
@testable import PolysciasCore

// Gate2 (2026-11-25): the native single in-progress match session. Synthetic data (Codex's public-Web Build99 saves).

final class PolysciasNativeMatchSessionTests: XCTestCase {
    var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-session-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    final class TestClock { var date = Date(timeIntervalSince1970: 1_800_000_000); func tick() -> Date { date = date.addingTimeInterval(1.731); return date } }

    func legacyRaw(_ id: String) throws -> String {
        PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy[id], id))
    }

    func makeStore(io: PolysciasFileIO = PolysciasDiskIO()) -> PolysciasNativeStore { PolysciasNativeStore(root: root, io: io) }

    func testABuild99SaveResumesNativelyIsSavedAfterEveryStepAndRestartsFromTheNativeSave() throws {
        let raw = try legacyRaw("rotation:resumed")
        try makeStore().setValue(raw, forKey: PolysciasNativeMatchSession.legacyKey)
        let clock = TestClock()
        let session = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        guard case .resumed(source: "build99", discipline: "rotation", let depth, nil) = session.load() else { return XCTFail("resume") }
        XCTAssertGreaterThan(depth, 0)
        for operation in [PolysciasNativeMatchSession.Operation.switchTurn, .safety, .switchTurn, .pocket(9), .undo] {
            let outcome = session.perform(operation)
            XCTAssertTrue(outcome == .saved || outcome == .notApplied, "\(operation): \(outcome)")
        }
        let restarted = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        guard case .resumed(source: "native", discipline: "rotation", let restartedDepth, nil) = restarted.load() else { return XCTFail("native resume") }
        XCTAssertEqual(restarted.snapshot, session.snapshot)
        XCTAssertEqual(restartedDepth, session.undoDepth)
        XCTAssertEqual(try makeStore().value(forKey: PolysciasNativeMatchSession.legacyKey), raw, "the Build99 raw save is never changed")
    }

    func testAFailedSaveStopsTheSessionKeepsThePreviousVerifiedSaveAndRetryResumes() throws {
        try makeStore().setValue(try legacyRaw("9ball:switch3"), forKey: PolysciasNativeMatchSession.legacyKey)
        let clock = TestClock()
        let first = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = first.load()
        XCTAssertEqual(first.perform(.switchTurn), .saved)
        let savedState = first.snapshot
        // writes per save: generation + pointer. The next save's generation write fails with a full device.
        let io = FaultIO(); io.fullDiskOnWrite = 1
        let session = PolysciasNativeMatchSession(store: makeStore(io: io), clock: clock.tick)
        _ = session.load()
        XCTAssertEqual(session.snapshot, savedState)
        XCTAssertEqual(session.perform(.safety), .saveFailed(.deviceStorageFull))
        XCTAssertEqual(session.perform(.switchTurn), .stopped, "nothing runs ahead of the disk")
        let afterCrash = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = afterCrash.load()
        XCTAssertEqual(afterCrash.snapshot, savedState, "a restart finds the previous verified save")
        XCTAssertTrue(session.retrySave(), "space freed (the injected failure was one write)")
        XCTAssertEqual(session.perform(.switchTurn), .saved)
        let final = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = final.load()
        XCTAssertEqual(final.snapshot, session.snapshot)
    }

    func testThreeHundredUndoSurviveARestart() throws {
        try makeStore().setValue(try legacyRaw("rotation:start"), forKey: PolysciasNativeMatchSession.legacyKey)
        let clock = TestClock()
        let live = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = live.load()
        var count = 0
        while live.undoDepth < 300 && count < 1_000 { _ = live.perform(.switchTurn); count += 1 }
        XCTAssertEqual(live.undoDepth, 300)
        let restarted = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = restarted.load()
        XCTAssertEqual(restarted.undoDepth, 300)
        // Undo needs the same time on both sides (the Undo audit records it): one shared clock value per step.
        var step = Date(timeIntervalSince1970: 1_900_000_000)
        let a = PolysciasNativeMatchSession(store: PolysciasNativeStore(root: root.appendingPathComponent("a")), clock: { step })
        let b = PolysciasNativeMatchSession(store: PolysciasNativeStore(root: root.appendingPathComponent("b")), clock: { step })
        try a.store.setValue(try XCTUnwrap(makeStore().value(forKey: PolysciasNativeMatchSession.nativeKey)), forKey: PolysciasNativeMatchSession.nativeKey)
        try b.store.setValue(try XCTUnwrap(makeStore().value(forKey: PolysciasNativeMatchSession.nativeKey)), forKey: PolysciasNativeMatchSession.nativeKey)
        _ = a.load(); _ = b.load()
        for index in 1...300 {
            step = step.addingTimeInterval(1)
            XCTAssertEqual(a.perform(.undo), .saved)
            let restartedB = PolysciasNativeMatchSession(store: b.store, clock: { step }) // restart before every Undo
            _ = restartedB.load()
            XCTAssertEqual(restartedB.perform(.undo), .saved)
            XCTAssertEqual(restartedB.snapshot, a.snapshot, "Undo \(index)")
            if restartedB.snapshot != a.snapshot { break }
        }
        XCTAssertEqual(a.undoDepth, 0)
    }

    /// Gate2 resume: replaces the Gate2-interim test "the game end keeps the in-progress save until a completed record exists" (the record
    /// save was not ported then). Now the winning step stores the completed record first and only then closes the in-progress save.
    func testTheGameEndStoresTheCompletedRecordBeforeTheInProgressSaveIsClosed() throws {
        try makeStore().setValue(try legacyRaw("rotation:switch2"), forKey: PolysciasNativeMatchSession.legacyKey)
        let session = PolysciasNativeMatchSession(store: makeStore(), clock: TestClock().tick)
        session.catalog = try PolysciasScorePayloadParityTests.catalog()
        _ = session.load()
        var state = try XCTUnwrap(session.snapshot)
        var ball = 1, guardCount = 0
        var last: PolysciasNativeMatchSession.StepOutcome = .notApplied
        while state["gameEnded"] != .bool(true) && guardCount < 400 {
            last = session.perform(.pocket(ball))
            if last == .notApplied { last = session.perform(.switchTurn) }
            ball = ball % 15 + 1; guardCount += 1; state = try XCTUnwrap(session.snapshot)
            if state["pendingBreakPlayerV61"].map({ $0 != .null }) == true, state["gameEnded"] != .bool(true) { last = session.perform(.breakShot(.init())) }
        }
        guard case .completed(let id) = last else { return XCTFail("\(last)") }
        let records = try PolysciasMatchRecord.readHistory(try makeStore().value(forKey: PolysciasNativeMatchSession.historyKey))
        XCTAssertEqual(records.map { $0["id"] }, [.string(id)])
        XCTAssertEqual(PolysciasNativeMatchSession(store: makeStore()).load(), .noMatch, "closed only after the record exists; the Build99 save never returns")
        XCTAssertEqual(session.perform(.undo), .notApplied, "the result screen covers the board")
        XCTAssertEqual(session.returnToGame(), .saved)
        XCTAssertEqual(session.perform(.undo), .saved, "Undo across the end after Return")
        XCTAssertEqual(try PolysciasMatchRecord.readHistory(try makeStore().value(forKey: PolysciasNativeMatchSession.historyKey)).count, 0)
    }

    func testAnUnreadableSaveIsRefusedAndLeftInPlace() throws {
        try makeStore().setValue("{not an archive", forKey: PolysciasNativeMatchSession.nativeKey)
        let session = PolysciasNativeMatchSession(store: makeStore())
        XCTAssertEqual(session.load(), .refused(source: "native"))
        XCTAssertEqual(try makeStore().value(forKey: PolysciasNativeMatchSession.nativeKey), "{not an archive")
        XCTAssertEqual(session.perform(.switchTurn), .noMatch)
    }

    func testThreeCushionSession() throws {
        try makeStore().setValue(try legacyRaw("threeCushion:switch3"), forKey: PolysciasNativeMatchSession.legacyKey)
        let clock = TestClock()
        let session = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        guard case .resumed(source: "build99", discipline: "threeCushion", _, nil) = session.load() else { return XCTFail("3C resume") }
        XCTAssertEqual(session.perform(.carom), .saved)
        XCTAssertEqual(session.perform(.caromSwitch), .saved)
        XCTAssertEqual(session.perform(.pocket(1)), .notApplied)
        let restarted = PolysciasNativeMatchSession(store: makeStore(), clock: clock.tick)
        _ = restarted.load()
        XCTAssertEqual(restarted.snapshot, session.snapshot)
    }

    func testNoSaveMeansNoMatch() {
        XCTAssertEqual(PolysciasNativeMatchSession(store: makeStore()).load(), .noMatch)
    }
}
