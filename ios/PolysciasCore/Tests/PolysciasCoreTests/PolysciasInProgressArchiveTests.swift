import XCTest
@testable import PolysciasCore

// Polyscias full-native Gate2 (2026-11-25): native in-progress format (difference-coded Undo, up to 300) and the one-time read of
// Build99 schema-1 saves. Synthetic data only.

final class PolysciasInProgressArchiveTests: XCTestCase {
    typealias Fixture = PolysciasPoolParityTests.Fixture

    static func start(_ discipline: PolysciasPool.Discipline) -> (PolysciasPool.Engine, String) {
        let fixture = PolysciasPoolParityTests.fixtures[discipline]!
        let scenario = fixture.scenarios.first { !$0.webOnly }!
        return (PolysciasPool.Engine(snapshot: scenario.restored, now: fixture.oracle.frozenNow)!, fixture.oracle.frozenNow)
    }

    /// A long match with Undo branches, built only from ported operations.
    static func play(_ engine: inout PolysciasPool.Engine, discipline: PolysciasPool.Discipline, operations: Int) {
        var done = 0
        var ball = 1
        while done < operations {
            switch done % 7 {
            case 0 where discipline == .rotation || discipline == .straightPool:
                engine.pocket(ball); ball = ball % 14 + 1
            case 3: engine.safety()
            case 5: engine.undo() // Undo, then a new action (branch)
            default: engine.switchPlayer()
            }
            done += 1
        }
    }

    func testSaveResumeAndUndoUpTo300MatchesTheLiveEngine() throws {
        // Only disciplines shipped in the Build99 web oracle have frozen fixtures.
        for discipline in PolysciasPool.Discipline.allCases where discipline != .eightBall {
            var (live, now) = Self.start(discipline)
            Self.play(&live, discipline: discipline, operations: 420)
            // Keep playing (turn changes always apply) until the live engine holds the 300-state maximum.
            var extra = 0
            while live.undoDepth < 300 && extra < 2_000 { live.switchPlayer(); extra += 1 }
            XCTAssertEqual(live.undoDepth, 300, "\(discipline): the live engine keeps 300 Undo states")
            live.switchPlayer() // one more action: still 300 (the oldest state is dropped, as in the Web engine)
            XCTAssertEqual(live.undoDepth, 300)
            let payload = PolysciasInProgressArchive.Payload(savedAt: "2027-01-15T09:00:00.000Z", state: live.snapshot(), undoHistory: live.undoHistory)
            let text = try PolysciasInProgressArchive.encode(payload)
            let decoded = try PolysciasInProgressArchive.decode(text)
            XCTAssertEqual(decoded, payload, "\(discipline)")
            var resumed = try XCTUnwrap(PolysciasPool.Engine(snapshot: decoded.state, undoHistory: decoded.undoHistory, now: now))
            XCTAssertEqual(resumed.snapshot(), live.snapshot(), "\(discipline): resumed state")
            XCTAssertEqual(resumed.undoDepth, 300)
            XCTAssertEqual(resumed.droppedUndoStates, 0)
            for step in 1...300 {
                live.undo(); resumed.undo()
                XCTAssertEqual(resumed.snapshot(), live.snapshot(), "\(discipline): Undo \(step) after resume")
                if resumed.snapshot() != live.snapshot() { break }
            }
            XCTAssertEqual(resumed.undoDepth, 0)
            XCTAssertFalse(resumed.undo().applied, "no Redo, nothing beyond 300")
        }
    }

    func testRotation304With300UndoIsSmallInTheNativeFormat() throws {
        var (live, _) = Self.start(.rotation)
        for _ in 0..<304 { live.switchPlayer() }
        let payload = PolysciasInProgressArchive.Payload(savedAt: "x", state: live.snapshot(), undoHistory: live.undoHistory)
        let text = try PolysciasInProgressArchive.encode(payload)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let full = String(data: try encoder.encode(["state": PolysciasJSONValue.object(payload.state), "undoHistory": .array(payload.undoHistory.map { .object($0) })]), encoding: .utf8)!
        print("ROTATION304_300UNDO nativeChars=\(text.utf16.count) fullSnapshotsChars=\(full.utf16.count)")
        XCTAssertEqual(payload.undoHistory.count, 300)
        XCTAssertLessThan(text.utf16.count, full.utf16.count / 10, "the difference format is at least 10x smaller than full snapshots")
    }

    func testNullAndMissingFieldsSurviveTheDifferenceCoding() throws {
        let newer: [String: PolysciasJSONValue] = ["a": .number(2), "rows": .array([.number(1), .number(2)]), "n": .string("x"), "onlyNewer": .bool(true)]
        let older: [String: PolysciasJSONValue] = ["a": .null, "rows": .array([.number(1)]), "n": .string("x"), "onlyOlder": .null]
        let payload = PolysciasInProgressArchive.Payload(savedAt: "s", state: newer, undoHistory: [older])
        XCTAssertEqual(try PolysciasInProgressArchive.decode(try PolysciasInProgressArchive.encode(payload)), payload)
    }

    func testUnknownFormatIsRejectedNotGuessed() {
        XCTAssertThrowsError(try PolysciasInProgressArchive.decode(#"{"format":"other","version":2,"savedAt":"","state":{},"undo":[]}"#))
        XCTAssertThrowsError(try PolysciasInProgressArchive.decode("{broken"))
    }

    // MARK: Build99 schema-1 save written by the real Build99 app in the Simulator (Gate1 S1 seed)

    struct Build99Fixture: Decodable { let source: String; let sha256OfRaw: String; let raw: String }

    static func build99Fixture() throws -> Build99Fixture {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/fixtures/polyscias-swiftui/build99-inprogress-rotation100-sim.json")
        return try JSONDecoder().decode(Build99Fixture.self, from: Data(contentsOf: url))
    }

    static func stripJournal(_ s: [String: PolysciasJSONValue]) -> [String: PolysciasJSONValue] {
        var out = s
        for key in ["commonEventJournalV72", "commonEventJournalSequenceV72", "undoOperationSequenceV72"] { out.removeValue(forKey: key) }
        return out
    }

    /// Resuming a Build99 save natively and undoing all 50 saved states follows Build99's Undo: each step equals the saved state
    /// (restored) except the journal, whose prefix is the saved journal and whose last entry is the Undo audit.
    func testBuild99SaveResumesNativelyWithAll50UndoStates() throws {
        let fixture = try Self.build99Fixture()
        XCTAssertEqual(PolysciasDigest.sha256Hex(Data(fixture.raw.utf8)), fixture.sha256OfRaw)
        let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(fixture.raw))
        XCTAssertEqual(payload.undoHistory.count, 50)
        XCTAssertEqual(payload.discipline, "rotation")
        var engine = try XCTUnwrap(PolysciasPool.Engine(snapshot: payload.state, undoHistory: payload.undoHistory, now: "2027-01-15T09:00:00.000Z"))
        XCTAssertEqual(engine.undoDepth, 50)
        XCTAssertEqual(engine.droppedUndoStates, 0)
        for step in 1...50 {
            let saved = try XCTUnwrap(PolysciasPool.restore(payload.undoHistory[50 - step]))
            XCTAssertTrue(engine.undo().applied)
            let now = engine.snapshot()
            XCTAssertEqual(Self.stripJournal(now), Self.stripJournal(saved), "Undo \(step)")
            guard case .array(let journal)? = now["commonEventJournalV72"], case .array(let savedJournal)? = saved["commonEventJournalV72"] else { return XCTFail("journal") }
            XCTAssertEqual(Array(journal.prefix(savedJournal.count)), savedJournal, "Undo \(step): journal prefix")
            XCTAssertEqual(journal.count, savedJournal.count + 1, "Undo \(step): one audit entry")
            XCTAssertEqual(journal.last?["status"], .string("audit"))
        }
        XCTAssertFalse(engine.undo().applied, "no state older than the 50 saved by Build99")
    }

    func testBuild99SaveIsCarriedIntoTheNativeFormatExactly() throws {
        let fixture = try Self.build99Fixture()
        let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(fixture.raw))
        let text = try PolysciasInProgressArchive.encode(payload)
        XCTAssertEqual(try PolysciasInProgressArchive.decode(text), payload)
        print("BUILD99_ROTATION100_50UNDO build99Chars=\(fixture.raw.utf16.count) nativeChars=\(text.utf16.count)")
        XCTAssertLessThan(text.utf16.count, fixture.raw.utf16.count / 5)
    }

    func testBuild99SavesTheReaderRejectsAreNotImported() {
        XCTAssertNil(PolysciasInProgressArchive.fromBuild99(""))
        XCTAssertNil(PolysciasInProgressArchive.fromBuild99("{broken"))
        XCTAssertNil(PolysciasInProgressArchive.fromBuild99(#"{"schemaVersion":1,"state":{"activeGameTypeV1":"rotation","currentGameSessionIdV104":"s","gameEnded":true},"undoHistory":[]}"#))
        XCTAssertNil(PolysciasInProgressArchive.fromBuild99(#"{"schemaVersion":2,"state":{"activeGameTypeV1":"rotation","currentGameSessionIdV104":"s"}}"#))
    }

    func testABrokenSavedUndoStateIsNotSteppedInto() throws {
        var (live, now) = Self.start(.nineBall)
        for _ in 0..<10 { live.switchPlayer() }
        var history = live.undoHistory
        history[4] = ["rows": .string("broken")] // older states from here on are not imported
        let resumed = try XCTUnwrap(PolysciasPool.Engine(snapshot: live.snapshot(), undoHistory: history, now: now))
        XCTAssertEqual(resumed.undoDepth, 5, "the newest 5 states after the broken one")
        XCTAssertEqual(resumed.droppedUndoStates, 5)
    }

    // MARK: r2 (Codex Gate2 review): malformed archives are rejected, never trapped

    func encodedSample() throws -> [String: Any] {
        let newer: [String: PolysciasJSONValue] = ["rows": .array([.number(1), .number(2), .number(3)]), "a": .number(2)]
        let older: [String: PolysciasJSONValue] = ["rows": .array([.number(1), .number(2)]), "a": .number(1)]
        let text = try PolysciasInProgressArchive.encode(.init(savedAt: "s", state: newer, undoHistory: [older]))
        return try JSONSerialization.jsonObject(with: Data(text.utf8)) as! [String: Any]
    }
    func decodeMutated(_ mutate: (inout [String: Any]) -> Void) throws -> Error? {
        var document = try encodedSample()
        var undo = document["undo"] as! [[String: Any]]
        var entry = undo[0]; var changed = entry["changed"] as! [String: Any]
        var probe: [String: Any] = ["changed": changed, "keys": entry["keys"]!]
        mutate(&probe)
        changed = probe["changed"] as! [String: Any]; entry["changed"] = changed; entry["keys"] = probe["keys"]; undo[0] = entry; document["undo"] = undo
        let text = String(data: try JSONSerialization.data(withJSONObject: document), encoding: .utf8)!
        do { _ = try PolysciasInProgressArchive.decode(text); return nil } catch { return error }
    }

    func testMalformedPrefixesAndFieldsAreRejectedSafely() throws {
        XCTAssertNil(try decodeMutated { _ in }, "the unmodified sample decodes")
        let cases: [(String, (inout [String: Any]) -> Void)] = [
            ("negative prefix", { p in var c = p["changed"] as! [String: Any]; c["rows"] = ["p": -1, "t": []]; p["changed"] = c }),
            ("prefix beyond the newer array", { p in var c = p["changed"] as! [String: Any]; c["rows"] = ["p": 99, "t": []]; p["changed"] = c }),
            ("fractional prefix", { p in var c = p["changed"] as! [String: Any]; c["rows"] = ["p": 1.5, "t": []]; p["changed"] = c }),
            ("prefix without tail", { p in var c = p["changed"] as! [String: Any]; c["rows"] = ["p": 1]; p["changed"] = c }),
            ("neither value nor prefix", { p in var c = p["changed"] as! [String: Any]; c["rows"] = [String: Any](); p["changed"] = c }),
            ("two-element value", { p in var c = p["changed"] as! [String: Any]; c["a"] = ["v": [1, 2]]; p["changed"] = c }),
            ("changed key not in keys", { p in var c = p["changed"] as! [String: Any]; c["ghost"] = ["v": [1]]; p["changed"] = c }),
            ("duplicate keys", { p in p["keys"] = ["a", "a", "rows"] }),
            ("prefix on a field the newer state does not have as an array", { p in var c = p["changed"] as! [String: Any]; c["a"] = ["p": 0, "t": []]; p["changed"] = c }),
        ]
        for (name, mutate) in cases {
            let error = try decodeMutated(mutate)
            XCTAssertNotNil(error, name)
            XCTAssertTrue(error is PolysciasInProgressArchive.ArchiveError, "\(name): \(String(describing: error))")
        }
    }
}
