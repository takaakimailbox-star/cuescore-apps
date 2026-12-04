import XCTest
@testable import PolysciasCore

// Polyscias full-native Gate1 (2026-11-25): forward migration from the Build99 Web store. Synthetic data only.

/// A legacy store the tests control. `reads` counts calls; the legacy dictionary is never modified by the migration.
final class FakeLegacyReader: PolysciasLegacyStoreReader {
    var legacy: [String: String]
    var origin = PolysciasLegacyMigration.expectedOrigin
    var recordPresent: Bool? = true
    var failOnRead: Set<Int> = []
    var changeAfterRead: [Int: [String: String]] = [:]
    var corruptCheckForKey: String?
    var dropOneEntryFromTransport = false
    private(set) var reads = 0

    init(_ legacy: [String: String]) { self.legacy = legacy }

    func read() async throws -> PolysciasLegacyRead {
        reads += 1
        if failOnRead.contains(reads) { throw NSError(domain: "FakeLegacyReader", code: 1) }
        var checks = legacy.mapValues { PolysciasLegacyValueCheck.of($0) }
        if let key = corruptCheckForKey { checks[key] = PolysciasLegacyValueCheck(utf16Length: 1, fnv1a: 0) }
        var entries = legacy
        if dropOneEntryFromTransport, let key = entries.keys.sorted().first { entries.removeValue(forKey: key) }
        let result = PolysciasLegacyRead(origin: origin, entries: entries, reportedCount: legacy.count, sourceChecks: checks,
                                         legacyRecordPresent: legacy.isEmpty ? recordPresent : true)
        if let next = changeAfterRead[reads] { legacy = next }
        return result
    }
}

/// Disk IO with injectable faults.
final class FaultIO: PolysciasFileIO {
    struct Crash: Error {}
    let disk = PolysciasDiskIO()
    var writes = 0
    /// Simulates the process dying: every write after this many successful writes throws, nothing more reaches disk.
    var crashAfterWrites: Int?
    var fullDiskOnWrite: Int?
    var genericFailOnWrite: Int?
    /// Corrupts the bytes returned by reads of files whose name contains this text.
    var corruptReadsContaining: String?

    func read(_ url: URL) throws -> Data? {
        guard var data = try disk.read(url) else { return nil }
        if let text = corruptReadsContaining, url.lastPathComponent.contains(text), !data.isEmpty {
            data[data.count / 2] ^= 0x20
        }
        return data
    }
    func writeAtomic(_ data: Data, to url: URL) throws {
        if let limit = crashAfterWrites, writes >= limit { throw Crash() }
        writes += 1
        if fullDiskOnWrite == writes { throw PolysciasStoreError.deviceStorageFull }
        if genericFailOnWrite == writes { throw PolysciasStoreError.writeFailed(code: 5) }
        try disk.writeAtomic(data, to: url)
    }
    func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
    func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
    func removeIfExists(_ url: URL) throws {
        if let limit = crashAfterWrites, writes >= limit { throw Crash() }
        try disk.removeIfExists(url)
    }
}

final class PolysciasMigrationTests: XCTestCase {
    var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-migration-\(UUID().uuidString)", isDirectory: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    /// A Build99-shaped synthetic legacy store (same keys and JSON text shapes as the shipped app; no real data).
    static func syntheticLegacy() -> [String: String] {
        let players = #"[{"id":"p_1","name":"はると","avatar":{"type":"default","id":"male_01"},"race":120,"skillLevel":2,"memo":"ローテーション🎱","isPrimary":true}]"#
        let records = #"[{"id":"rec-1","gameType":"rotation","disciplineId":"rotation","winner":1,"players":{"1":{"name":"はると","score":120},"2":{"name":"さくら","score":80}},"eventLog":{"events":[{"id":"v7e1_u1","type":"Shot"}]}}]"#
        let inProgress = #"{"schemaVersion":1,"savedAt":"2027-01-15T08:00:00.000Z","state":{"activeGameTypeV1":"rotation","currentGameSessionIdV104":"s-1","scores":{"1":3,"2":0}},"undoHistory":[{"scores":{"1":0,"2":0}}]}"#
        return [
            "rotationScoreboard.players.v1": players,
            "rotationScoreboard.matchRecords.v1": records,
            "rotationScoreboard.matchCategories.v1": #"[{"id":"category_free","name":"フリー","locked":true}]"#,
            "rotationScoreboard.matchSeasons.v1": "[]",
            "cueScore.inProgressMatch.v1": inProgress,
            "cueScore.language.v1": "zh-Hans",
            "cueScore.shotClock.v1": #"{"enabled":true,"seconds":40}"#,
            "cuescore-demo.mode.v1": "off",
            "rotationScoreboard.unknownFutureKey.v9": "kept as is",
            "rotationScoreboard.brokenRecords": "{not json",
            "": "empty key",
            "trailing-space ": "  "
        ]
    }

    func makeMigration(io: PolysciasFileIO = PolysciasDiskIO()) -> PolysciasLegacyMigration { PolysciasLegacyMigration(root: root, io: io) }

    func testMigratesEveryRawKeyAndCommitsLast() async throws {
        let legacy = Self.syntheticLegacy()
        let reader = FakeLegacyReader(legacy)
        let migration = makeMigration()
        let outcome = await migration.run(reader: reader)
        XCTAssertEqual(outcome, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
        XCTAssertEqual(try migration.store.allEntries(), legacy, "every key and every byte of every value, including unknown, broken and empty-key entries")
        XCTAssertEqual(reader.legacy, legacy, "the legacy store is never modified")
        XCTAssertEqual(reader.reads, 2, "two raw reads: copy, then stability check")
        XCTAssertNotNil(try migration.committedMarker())
        let snapshot = try JSONDecoder().decode(PolysciasLegacyMigration.Snapshot.self, from: Data(contentsOf: migration.snapshotURL))
        XCTAssertEqual(snapshot.entries, legacy)
        XCTAssertEqual(snapshot.origin, "capacitor://localhost")
    }

    func testAfterCommitTheLegacyStoreIsNeverReadAgainSoNoRollback() async throws {
        let legacy = Self.syntheticLegacy()
        let reader = FakeLegacyReader(legacy)
        let migration = makeMigration()
        _ = await migration.run(reader: reader)
        try migration.store.setValue("[]", forKey: "rotationScoreboard.players.v1") // the user changes data natively
        reader.legacy["rotationScoreboard.players.v1"] = "OLD WEB VALUE"
        let again = await migration.run(reader: reader)
        XCTAssertEqual(again, .alreadyCommitted(digest: PolysciasDigest.entriesDigest(legacy)))
        XCTAssertEqual(reader.reads, 2, "no third read")
        XCTAssertEqual(try migration.store.value(forKey: "rotationScoreboard.players.v1"), "[]")
    }

    func testFreshInstallOnlyWhenWebKitReportsNoRecord() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = false
        let migration = makeMigration()
        let outcome = await migration.run(reader: reader)
        XCTAssertEqual(outcome, .freshInstall)
        XCTAssertTrue(migration.isCommitted)
        XCTAssertEqual(try migration.store.allEntries(), [:])
    }

    func testEmptyReadWithAnExistingRecordIsNeverAFreshInstall() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = true
        let migration = makeMigration()
        let awaited1 = await migration.run(reader: reader)
        XCTAssertEqual(awaited1, .failed(.legacyRecordPresentButEmpty))
        XCTAssertFalse(migration.isCommitted)
        XCTAssertFalse(FileManager.default.fileExists(atPath: migration.snapshotURL.path))
    }

    func testEmptyReadWithUnknownPresenceIsNeverAFreshInstall() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = nil
        let migration = makeMigration()
        let awaited2 = await migration.run(reader: reader)
        XCTAssertEqual(awaited2, .failed(.legacyPresenceUnknown))
        XCTAssertFalse(migration.isCommitted)
    }

    func testReadFailureWritesNothingAndRetrySucceeds() async throws {
        let legacy = Self.syntheticLegacy()
        let reader = FakeLegacyReader(legacy); reader.failOnRead = [1]
        let migration = makeMigration()
        guard case .failed(.legacyReadFailed) = await migration.run(reader: reader) else { return XCTFail("expected read failure") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path), "nothing written before a good read")
        let awaited3 = await migration.run(reader: reader)
        XCTAssertEqual(awaited3, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
        XCTAssertEqual(reader.legacy, legacy)
    }

    func testOriginMismatchIsRejected() async throws {
        let reader = FakeLegacyReader(Self.syntheticLegacy()); reader.origin = "null"
        let migration = makeMigration()
        let awaited4 = await migration.run(reader: reader)
        XCTAssertEqual(awaited4, .failed(.originMismatch("null")))
        XCTAssertFalse(migration.isCommitted)
    }

    func testLossyTransportIsDetectedByTheSourceChecks() async throws {
        let reader = FakeLegacyReader(Self.syntheticLegacy()); reader.corruptCheckForKey = "rotationScoreboard.players.v1"
        let migration = makeMigration()
        let awaited5 = await migration.run(reader: reader)
        XCTAssertEqual(awaited5, .failed(.transportMismatch(key: "rotationScoreboard.players.v1")))
        XCTAssertFalse(migration.isCommitted)
    }

    func testMissingEntryInTransportIsDetected() async throws {
        let legacy = Self.syntheticLegacy()
        let reader = FakeLegacyReader(legacy); reader.dropOneEntryFromTransport = true
        let migration = makeMigration()
        let awaited6 = await migration.run(reader: reader)
        XCTAssertEqual(awaited6, .failed(.countMismatch(reported: legacy.count, received: legacy.count - 1)))
    }

    func testLegacyChangingDuringCopyIsNotCommittedAndRetryCopiesTheNewState() async throws {
        let legacy = Self.syntheticLegacy()
        var changed = legacy; changed["cueScore.language.v1"] = "en"
        let reader = FakeLegacyReader(legacy); reader.changeAfterRead = [1: changed]
        let migration = makeMigration()
        let awaited7 = await migration.run(reader: reader)
        XCTAssertEqual(awaited7, .failed(.legacyChangedDuringMigration))
        XCTAssertFalse(migration.isCommitted)
        let awaited8 = await migration.run(reader: reader)
        XCTAssertEqual(awaited8, .migrated(count: changed.count, digest: PolysciasDigest.entriesDigest(changed)))
        XCTAssertEqual(try migration.store.allEntries(), changed)
    }

    func testFullDiskIsReportedAsDeviceStorageNotWebQuota() async throws {
        let legacy = Self.syntheticLegacy()
        for write in 1...4 {
            try? FileManager.default.removeItem(at: root)
            let io = FaultIO(); io.fullDiskOnWrite = write
            let migration = makeMigration(io: io)
            let reader = FakeLegacyReader(legacy)
            let awaited9 = await migration.run(reader: reader)
            XCTAssertEqual(awaited9, .failed(.deviceStorageFull), "write \(write)")
            XCTAssertFalse(migration.isCommitted)
            XCTAssertEqual(reader.legacy, legacy)
            let awaited10 = await makeMigration().run(reader: reader)
            XCTAssertEqual(awaited10, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)), "retry after space is freed, write \(write)")
        }
    }

    func testGenericWriteFailureKeepsLegacyAndRetrySucceeds() async throws {
        let legacy = Self.syntheticLegacy()
        let io = FaultIO(); io.genericFailOnWrite = 3
        let reader = FakeLegacyReader(legacy)
        guard case .failed(.writeFailed) = await makeMigration(io: io).run(reader: reader) else { return XCTFail("expected write failure") }
        let awaited11 = await makeMigration().run(reader: reader)
        XCTAssertEqual(awaited11, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
    }

    func testCorruptSnapshotReadBackIsNotCommitted() async throws {
        let io = FaultIO(); io.corruptReadsContaining = "web-localstorage"
        let migration = makeMigration(io: io)
        let awaited12 = await migration.run(reader: FakeLegacyReader(Self.syntheticLegacy()))
        XCTAssertEqual(awaited12, .failed(.snapshotVerifyFailed))
        XCTAssertFalse(makeMigration().isCommitted)
    }

    func testCorruptStoreReadBackIsNotCommitted() async throws {
        let io = FaultIO(); io.corruptReadsContaining = "d-"
        let migration = makeMigration(io: io)
        guard case .failed(.storeVerifyFailed) = await migration.run(reader: FakeLegacyReader(Self.syntheticLegacy())) else { return XCTFail("expected store verify failure") }
        XCTAssertFalse(makeMigration().isCommitted)
    }

    /// The process can die after any write. Every crash point must leave the legacy store intact, never leave a committed marker
    /// over an incomplete store, and the next launch must finish with exactly the legacy entries.
    func testCrashAtEveryWriteThenRelaunchFinishesExactly() async throws {
        let legacy = Self.syntheticLegacy()
        let probe = FaultIO()
        _ = await makeMigration(io: probe).run(reader: FakeLegacyReader(legacy))
        let totalWrites = probe.writes
        try FileManager.default.removeItem(at: root)
        XCTAssertGreaterThan(totalWrites, legacy.count)
        for crashAt in 0..<totalWrites {
            try? FileManager.default.removeItem(at: root)
            let io = FaultIO(); io.crashAfterWrites = crashAt
            let reader = FakeLegacyReader(legacy)
            let crashed = await makeMigration(io: io).run(reader: reader)
            XCTAssertNotEqual(crashed, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)), "crash at \(crashAt)")
            let relaunch = makeMigration()
            XCTAssertFalse(relaunch.isCommitted, "no commit marker after a crash at write \(crashAt)")
            let awaited13 = await relaunch.run(reader: reader)
            XCTAssertEqual(awaited13, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)), "relaunch after crash at \(crashAt)")
            XCTAssertEqual(try relaunch.store.allEntries(), legacy, "crash at \(crashAt)")
            XCTAssertEqual(reader.legacy, legacy)
        }
    }

    /// A crash during import left copies from an older legacy state; the legacy store then changed. The relaunch must not keep
    /// any stale document.
    func testStaleUncommittedImportIsReplacedNotMerged() async throws {
        var older = Self.syntheticLegacy(); older["obsolete.key"] = "should disappear"
        let io = FaultIO(); io.crashAfterWrites = 6
        _ = await makeMigration(io: io).run(reader: FakeLegacyReader(older))
        let current = Self.syntheticLegacy()
        let migration = makeMigration()
        let awaited14 = await migration.run(reader: FakeLegacyReader(current))
        XCTAssertEqual(awaited14, .migrated(count: current.count, digest: PolysciasDigest.entriesDigest(current)))
        XCTAssertEqual(try migration.store.allEntries(), current)
    }

    func testCorruptMarkerIsAnErrorNotAFreshStart() async throws {
        let legacy = Self.syntheticLegacy()
        let migration = makeMigration()
        _ = await migration.run(reader: FakeLegacyReader(legacy))
        try Data("{broken".utf8).write(to: migration.markerURL)
        let reader = FakeLegacyReader(legacy)
        let awaited15 = await makeMigration().run(reader: reader)
        XCTAssertEqual(awaited15, .failed(.markerCorrupt))
        XCTAssertEqual(reader.reads, 0, "a damaged marker never triggers a re-read / re-import over native data")
    }

    func testLargeAndUnicodeValuesAreExact() async throws {
        var legacy = Self.syntheticLegacy()
        let unit = #"{"id":"v7e1_u1","type":"Shot","data":{"player":"はると🎱","note":"改行\n\tタブ \"引用\" \\ / \u{2028}"}},"#
        legacy["cueScore.inProgressMatch.v1"] = "[" + String(repeating: unit, count: 54_000) + "{}]"
        XCTAssertGreaterThan(legacy["cueScore.inProgressMatch.v1"]!.utf16.count, 5_000_000, "larger than the old ~5M-char Web quota")
        let migration = makeMigration()
        let awaited16 = await migration.run(reader: FakeLegacyReader(legacy))
        XCTAssertEqual(awaited16, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
        XCTAssertEqual(try migration.store.value(forKey: "cueScore.inProgressMatch.v1"), legacy["cueScore.inProgressMatch.v1"])
    }

    func testValueCheckMatchesJavaScriptFNV1a() {
        // Reference values computed with the reader page's JavaScript (Math.imul FNV-1a over UTF-16 code units).
        XCTAssertEqual(PolysciasLegacyValueCheck.of(""), PolysciasLegacyValueCheck(utf16Length: 0, fnv1a: 0x811c9dc5))
        XCTAssertEqual(PolysciasLegacyValueCheck.of("a"), PolysciasLegacyValueCheck(utf16Length: 1, fnv1a: 0xe40c292c))
        XCTAssertEqual(PolysciasLegacyValueCheck.of("🎱").utf16Length, 2)
    }

    // MARK: Native store generations (r2, after Codex's early review: a failed write must keep the previous verified value)

    func documentFiles() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("documents").path).filter { !$0.hasPrefix(".") }.sorted()
    }

    /// Codex's reproduction: a write whose read back does not match must throw AND the previous verified value must still be
    /// the value, also for a fresh store instance (a restart).
    func testStoreFailedReadBackKeepsThePreviousVerifiedValueAcrossRestart() throws {
        try PolysciasNativeStore(root: root).setValue("previous verified match", forKey: "in-progress")
        let io = FaultIO(); io.corruptReadsContaining = ".g2."
        XCTAssertThrowsError(try PolysciasNativeStore(root: root, io: io).setValue("new match", forKey: "in-progress")) { error in
            XCTAssertEqual(error as? PolysciasStoreError, .readBackMismatch("in-progress"))
        }
        let restarted = PolysciasNativeStore(root: root)
        XCTAssertEqual(try restarted.value(forKey: "in-progress"), "previous verified match")
        XCTAssertEqual(try restarted.allKeys(), ["in-progress"])
        XCTAssertNil(restarted.lastRecovery, "the pointer was never switched, so no recovery was needed")
    }

    /// The same, with Codex's probe IO shape: the next write itself stores corrupt bytes.
    func testStoreCorruptWrittenBytesKeepThePreviousValue() throws {
        final class CorruptNextWriteIO: PolysciasFileIO {
            let disk = PolysciasDiskIO(); var corruptNextWrite = false
            func read(_ url: URL) throws -> Data? { try disk.read(url) }
            func writeAtomic(_ data: Data, to url: URL) throws { try disk.writeAtomic(corruptNextWrite ? Data("corrupt".utf8) : data, to: url); corruptNextWrite = false }
            func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
            func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
            func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
        }
        let io = CorruptNextWriteIO()
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("previous verified match", forKey: "in-progress")
        io.corruptNextWrite = true
        XCTAssertThrowsError(try store.setValue("new match", forKey: "in-progress"))
        XCTAssertEqual(try store.value(forKey: "in-progress"), "previous verified match")
        XCTAssertEqual(try PolysciasNativeStore(root: root).value(forKey: "in-progress"), "previous verified match")
    }

    func testStorePointerWriteFailureKeepsThePreviousValue() throws {
        // writes: v1 generation (1), v1 pointer (2), v2 generation (3), v2 pointer (4)
        let io = FaultIO(); io.genericFailOnWrite = 4
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("v1", forKey: "k")
        XCTAssertThrowsError(try store.setValue("v2", forKey: "k"))
        XCTAssertEqual(try PolysciasNativeStore(root: root).value(forKey: "k"), "v1")
    }

    func testStoreCrashBetweenGenerationAndPointerKeepsThePreviousValue() throws {
        let io = FaultIO(); io.crashAfterWrites = 3
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("v1", forKey: "k")
        XCTAssertThrowsError(try store.setValue("v2", forKey: "k"))
        let restarted = PolysciasNativeStore(root: root)
        XCTAssertEqual(try restarted.value(forKey: "k"), "v1")
        try restarted.setValue("v3", forKey: "k") // the next write after the restart works normally
        XCTAssertEqual(try PolysciasNativeStore(root: root).value(forKey: "k"), "v3")
    }

    func testStoreFullDiskIsDeviceStorageAndKeepsThePreviousValue() throws {
        let io = FaultIO(); io.fullDiskOnWrite = 3
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("v1", forKey: "k")
        XCTAssertThrowsError(try store.setValue("v2", forKey: "k")) { XCTAssertEqual($0 as? PolysciasStoreError, .deviceStorageFull) }
        XCTAssertEqual(try PolysciasNativeStore(root: root).value(forKey: "k"), "v1")
    }

    func testStoreKeepsOnlyCurrentAndPreviousGenerations() throws {
        let store = PolysciasNativeStore(root: root)
        for value in ["v1", "v2", "v3", "v4"] { try store.setValue(value, forKey: "k") }
        let files = try documentFiles()
        XCTAssertEqual(files.filter { $0.contains(".g") }.count, 2, "\(files)")
        XCTAssertTrue(files.contains { $0.hasSuffix(".g3.json") } && files.contains { $0.hasSuffix(".g4.json") })
        XCTAssertEqual(try store.value(forKey: "k"), "v4")
    }

    func testStoreDamagedPointerFallsBackToTheNewestValidGenerationAndReportsIt() throws {
        let store = PolysciasNativeStore(root: root)
        try store.setValue("v1", forKey: "k"); try store.setValue("v2", forKey: "k")
        let pointer = root.appendingPathComponent("documents").appendingPathComponent(try documentFiles().first { $0.hasSuffix(".current.json") }!)
        try Data("garbage".utf8).write(to: pointer)
        let restarted = PolysciasNativeStore(root: root)
        XCTAssertEqual(try restarted.value(forKey: "k"), "v2")
        XCTAssertNotNil(restarted.lastRecovery)
        XCTAssertEqual(try restarted.allKeys(), ["k"])
    }

    func testStoreDamagedCurrentGenerationFallsBackToThePreviousCopyAndReportsIt() throws {
        let store = PolysciasNativeStore(root: root)
        try store.setValue("v1", forKey: "k"); try store.setValue("v2", forKey: "k")
        let current = root.appendingPathComponent("documents").appendingPathComponent(try documentFiles().first { $0.hasSuffix(".g2.json") }!)
        try Data("garbage".utf8).write(to: current)
        let restarted = PolysciasNativeStore(root: root)
        XCTAssertEqual(try restarted.value(forKey: "k"), "v1")
        XCTAssertNotNil(restarted.lastRecovery)
    }

    func testStoreNothingValidIsReportedNotSkipped() throws {
        let store = PolysciasNativeStore(root: root)
        try store.setValue("v1", forKey: "k")
        for name in try documentFiles() { try Data("garbage".utf8).write(to: root.appendingPathComponent("documents").appendingPathComponent(name)) }
        XCTAssertThrowsError(try PolysciasNativeStore(root: root).value(forKey: "k"))
        XCTAssertThrowsError(try PolysciasNativeStore(root: root).allKeys())
    }

    func testStoreRemoveIsAPointerSwitch() throws {
        let store = PolysciasNativeStore(root: root)
        try store.setValue("v1", forKey: "k")
        try store.removeValue(forKey: "k")
        XCTAssertNil(try store.value(forKey: "k"))
        XCTAssertEqual(try store.allKeys(), [])
        try store.setValue("v2", forKey: "k")
        XCTAssertEqual(try PolysciasNativeStore(root: root).value(forKey: "k"), "v2")
    }

    // MARK: r3 (Codex's delete probe): a failed read is never "no value"

    final class PointerReadFailIO: PolysciasFileIO {
        let disk = PolysciasDiskIO(); var failPointerReads = false; var failListing = false
        func read(_ url: URL) throws -> Data? {
            if failPointerReads && url.lastPathComponent.hasSuffix(".current.json") { throw PolysciasStoreError.readFailed(code: 5) }
            return try disk.read(url)
        }
        func writeAtomic(_ data: Data, to url: URL) throws { try disk.writeAtomic(data, to: url) }
        func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
        func contents(of directory: URL) throws -> [URL] { if failListing { throw PolysciasStoreError.readFailed(code: 5) }; return try disk.contents(of: directory) }
        func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
    }

    func testStoreRemoveWithAFailedPointerReadThrowsAndKeepsTheValue() throws {
        let io = PointerReadFailIO()
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("previous match", forKey: "in-progress")
        io.failPointerReads = true
        XCTAssertThrowsError(try store.removeValue(forKey: "in-progress")) { XCTAssertEqual($0 as? PolysciasStoreError, .readFailed(code: 5)) }
        io.failPointerReads = false
        XCTAssertEqual(try store.value(forKey: "in-progress"), "previous match", "nothing was removed, and that was reported")
    }

    func testStoreReadFailureIsAnErrorNotNil() throws {
        let io = PointerReadFailIO()
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("v1", forKey: "k")
        io.failPointerReads = true
        XCTAssertThrowsError(try store.value(forKey: "k"))
        XCTAssertThrowsError(try store.allKeys())
    }

    func testStoreWriteWithAFailedReadThrowsInsteadOfGuessingAGeneration() throws {
        let io = PointerReadFailIO()
        let store = PolysciasNativeStore(root: root, io: io)
        try store.setValue("v1", forKey: "k")
        io.failPointerReads = true
        XCTAssertThrowsError(try store.setValue("v2", forKey: "k"))
        io.failPointerReads = false; io.failListing = true
        XCTAssertThrowsError(try store.setValue("v2", forKey: "k"))
        io.failListing = false
        XCTAssertEqual(try store.value(forKey: "k"), "v1")
    }

    func testStoreRemoveWithADamagedPointerTombstonesTheFallbackValue() throws {
        let store = PolysciasNativeStore(root: root)
        try store.setValue("v1", forKey: "k"); try store.setValue("v2", forKey: "k")
        let pointer = root.appendingPathComponent("documents").appendingPathComponent(try documentFiles().first { $0.hasSuffix(".current.json") }!)
        try Data("garbage".utf8).write(to: pointer)
        XCTAssertEqual(try store.value(forKey: "k"), "v2", "fallback before the delete")
        try store.removeValue(forKey: "k")
        XCTAssertNil(try PolysciasNativeStore(root: root).value(forKey: "k"))
        XCTAssertEqual(try PolysciasNativeStore(root: root).allKeys(), [])
    }

    func testStoreRemoveOfAMissingKeyIsANoOp() throws {
        let store = PolysciasNativeStore(root: root)
        XCTAssertNoThrow(try store.removeValue(forKey: "never-stored"))
        XCTAssertNil(try store.value(forKey: "never-stored"))
    }

    // MARK: Presence observed before the first read (r4, after Codex: the reader's own page may leave an empty WebKit record)

    func testFreshInstallWithFullDiskAtTheFirstWriteThenRelaunchIsAFreshInstall() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = nil
        let io = FaultIO(); io.fullDiskOnWrite = 1 // the presence observation itself cannot be recorded
        let failed = await makeMigration(io: io).run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: false, records: false) })
        XCTAssertEqual(failed, .failed(.deviceStorageFull))
        XCTAssertEqual(reader.reads, 0, "the reader page is never opened before the observation is recorded")
        let relaunch = await makeMigration().run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: false, records: false) })
        XCTAssertEqual(relaunch, .freshInstall)
    }

    /// The first attempt reads (the page may now have created an empty WebKit record/file) and then fails to write; on the
    /// relaunch WebKit reports a record. The recorded first observation (no old data) still decides: fresh install, not blocked.
    func testAReaderCreatedRecordDoesNotBlockTheRetryOfAFreshInstall() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = true // what WebKit says AFTER the page was opened
        let io = FaultIO(); io.fullDiskOnWrite = 2 // observation recorded (write 1), snapshot write fails
        let failed = await makeMigration(io: io).run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: false, records: false) })
        XCTAssertEqual(failed, .failed(.deviceStorageFull))
        let relaunch = await makeMigration().run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: true, records: true) })
        XCTAssertEqual(relaunch, .freshInstall, "the probe is not asked again; the first observation is reused")
    }

    func testOldDataObservedButReadEmptyIsNeverCommittedAndRetryMigrates() async throws {
        let legacy = Self.syntheticLegacy()
        let emptyReader = FakeLegacyReader([:]); emptyReader.recordPresent = false
        let migration = makeMigration()
        let first = await migration.run(reader: emptyReader, presenceProbe: { PolysciasLegacyPresence(files: true, records: false) })
        XCTAssertEqual(first, .failed(.legacyRecordPresentButEmpty))
        XCTAssertFalse(migration.isCommitted)
        let retry = await makeMigration().run(reader: FakeLegacyReader(legacy), presenceProbe: { PolysciasLegacyPresence(files: false, records: false) })
        XCTAssertEqual(retry, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
    }

    func testUnknownPresenceWithAnEmptyReadIsNotAFreshInstall() async throws {
        let reader = FakeLegacyReader([:]); reader.recordPresent = false
        let outcome = await makeMigration().run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: nil, records: false) })
        XCTAssertEqual(outcome, .failed(.legacyPresenceUnknown))
    }

    func testCorruptPresenceObservationIsAnErrorAndNothingIsRead() async throws {
        let migration = makeMigration()
        try FileManager.default.createDirectory(at: migration.migrationDirectory, withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: migration.presenceURL)
        let reader = FakeLegacyReader(Self.syntheticLegacy())
        let outcome = await migration.run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: false, records: false) })
        guard case .failed(.storeVerifyFailed) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertEqual(reader.reads, 0)
    }
}
