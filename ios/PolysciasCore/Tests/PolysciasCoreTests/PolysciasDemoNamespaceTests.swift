import XCTest
@testable import PolysciasCore

// Gate3 G3C (2026-11-26): the Build99 demo data namespace (demo-data.js resolveKey / resolveSettingKey; Codex G3 Review01: inheritance of an old
// "cuescore-demo.mode.v1" = "demo"). Synthetic data only.

final class PolysciasDemoNamespaceTests: XCTestCase {
    var root: URL!
    override func setUpWithError() throws { root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-demo-\(UUID().uuidString)", isDirectory: true) }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func seeded(mode: String?) throws -> PolysciasNativeStore {
        let store = PolysciasNativeStore(root: root.appendingPathComponent(UUID().uuidString))
        try store.rawSetValue(#"[{"id":"p_n","name":"Normal"}]"#, forKey: "rotationScoreboard.players.v1")
        try store.rawSetValue(#"[{"id":"p_d","name":"Demo"}]"#, forKey: "cuescore-demo.players.v1")
        try store.rawSetValue("[]", forKey: "rotationScoreboard.matchRecords.v1")
        try store.rawSetValue(#"[{"id":"r_d"}]"#, forKey: "cuescore-demo.matchRecords.v1")
        try store.rawSetValue(#"{"normal":true}"#, forKey: "cueScore.inProgressMatch.v1")
        try store.rawSetValue(#"{"demo":true}"#, forKey: "cuescore-demo.settings.cueScore.inProgressMatch.v1")
        try store.rawSetValue("en", forKey: "cueScore.language.v1")
        if let mode { try store.rawSetValue(mode, forKey: PolysciasNativeStore.demoModeKey) }
        return store
    }

    func testDemoModeReadsAndWritesTheDemoKeysAndLeavesNormalDataUntouched() throws {
        let store = try seeded(mode: "demo")
        XCTAssertTrue(try store.isDemoMode())
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_d","name":"Demo"}]"#)
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.matchRecords.v1"), #"[{"id":"r_d"}]"#)
        XCTAssertEqual(try store.value(forKey: "cueScore.inProgressMatch.v1"), #"{"demo":true}"#)
        XCTAssertEqual(try store.value(forKey: "cueScore.language.v1"), "en", "language is not namespaced")
        XCTAssertEqual(try store.resolvedKey("cueScore.nineBall.settings.v1"), "cuescore-demo.settings.cueScore.nineBall.settings.v1")
        XCTAssertEqual(try store.resolvedKey("cueScore.shotClock.v1"), "cueScore.shotClock.v1")
        try store.setValue(#"[{"id":"p_d2"}]"#, forKey: "rotationScoreboard.players.v1")
        try store.removeValue(forKey: "cueScore.inProgressMatch.v1")
        XCTAssertEqual(try store.rawValue(forKey: "cuescore-demo.players.v1"), #"[{"id":"p_d2"}]"#)
        XCTAssertEqual(try store.rawValue(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n","name":"Normal"}]"#, "normal data untouched")
        XCTAssertNil(try store.rawValue(forKey: "cuescore-demo.settings.cueScore.inProgressMatch.v1"))
        XCTAssertEqual(try store.rawValue(forKey: "cueScore.inProgressMatch.v1"), #"{"normal":true}"#, "normal in-progress save untouched")
        XCTAssertEqual(try store.allEntries()["rotationScoreboard.players.v1"], #"[{"id":"p_n","name":"Normal"}]"#, "allEntries is raw")
        XCTAssertEqual(try store.beforeDeletePrefix(), "cuescore-demo.beforeDelete")
    }

    func testNormalOffOrMissingModeIsIdentity() throws {
        for mode in [nil, "normal", "off", "Demo", ""] {
            let store = try seeded(mode: mode)
            XCTAssertFalse(try store.isDemoMode(), "\(String(describing: mode))")
            XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n","name":"Normal"}]"#)
            XCTAssertEqual(try store.value(forKey: "cueScore.inProgressMatch.v1"), #"{"normal":true}"#)
            XCTAssertEqual(try store.beforeDeletePrefix(), "rotationScoreboard.beforeDelete")
        }
    }

    func testModeChangeIsSeenImmediately() throws {
        let store = try seeded(mode: "normal")
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n","name":"Normal"}]"#)
        try store.setValue("demo", forKey: PolysciasNativeStore.demoModeKey)
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_d","name":"Demo"}]"#)
        try store.rawSetValue("normal", forKey: PolysciasNativeStore.demoModeKey)
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n","name":"Normal"}]"#)
    }

    func testMigrationImportsEveryKeyRawEvenInDemoMode() async throws {
        var legacy = PolysciasMigrationTests.syntheticLegacy()
        legacy["cuescore-demo.mode.v1"] = "demo"
        legacy["cuescore-demo.players.v1"] = #"[{"id":"p_d","name":"Demo"}]"#
        let migration = PolysciasLegacyMigration(root: root.appendingPathComponent("m"), io: PolysciasDiskIO())
        let outcome = await migration.run(reader: FakeLegacyReader(legacy))
        XCTAssertEqual(outcome, .migrated(count: legacy.count, digest: PolysciasDigest.entriesDigest(legacy)))
        XCTAssertEqual(try migration.store.allEntries(), legacy, "every key byte-for-byte; the normal players are not redirected to the demo key")
        XCTAssertEqual(try migration.store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_d","name":"Demo"}]"#, "and the app then sees the demo data, as Build99")
    }

    func testPlayerDeleteInDemoModeUsesTheDemoLibraryAndBackupPrefix() throws {
        let store = try seeded(mode: "demo")
        let outcome = try PolysciasPlayerLibrary.delete(id: "p_d", store: store, inProgressState: nil, nowMillis: 1_800_000_000_000, nowISO: "2027-01-15T08:00:00.000Z")
        guard case .deleted(let key) = outcome else { return XCTFail("\(outcome)") }
        XCTAssertTrue(key.hasPrefix("cuescore-demo.beforeDelete."), key)
        XCTAssertEqual(try store.rawValue(forKey: "cuescore-demo.players.v1"), "[]")
        XCTAssertEqual(try store.rawValue(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n","name":"Normal"}]"#)
    }

    /// Codex Continue Review05: an unreadable marker must not select the normal namespace (read, write, delete, backup prefix), must not be
    /// cached, and must not affect keys outside the namespace.
    func testUnreadableModeMarkerNeverTouchesEitherNamespace() throws {
        final class MarkerReadFailIO: PolysciasFileIO {
            let disk = PolysciasDiskIO(); var failNames: Set<String> = []; var hits = 0
            func read(_ url: URL) throws -> Data? {
                if failNames.contains(where: { url.lastPathComponent.hasPrefix($0) }) { hits += 1; throw CocoaError(.fileReadNoPermission) }
                return try disk.read(url)
            }
            func writeAtomic(_ data: Data, to url: URL) throws { try disk.writeAtomic(data, to: url) }
            func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
            func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
            func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
        }
        let dir = root.appendingPathComponent("fault")
        let seed = PolysciasNativeStore(root: dir)
        try seed.rawSetValue(#"[{"id":"p_n"}]"#, forKey: "rotationScoreboard.players.v1")
        try seed.rawSetValue(#"[{"id":"p_d"}]"#, forKey: "cuescore-demo.players.v1")
        try seed.rawSetValue("en", forKey: "cueScore.language.v1")
        try seed.rawSetValue("demo", forKey: PolysciasNativeStore.demoModeKey)
        let io = MarkerReadFailIO()
        io.failNames = ["d-" + PolysciasDigest.sha256Hex(Data(PolysciasNativeStore.demoModeKey.utf8))]
        let store = PolysciasNativeStore(root: dir, io: io)
        XCTAssertThrowsError(try store.isDemoMode())
        XCTAssertThrowsError(try store.value(forKey: "rotationScoreboard.players.v1"))
        XCTAssertThrowsError(try store.setValue("DEMO EDIT", forKey: "rotationScoreboard.players.v1"))
        XCTAssertThrowsError(try store.removeValue(forKey: "rotationScoreboard.players.v1"))
        XCTAssertThrowsError(try store.beforeDeletePrefix())
        XCTAssertThrowsError(try PolysciasPlayerLibrary.delete(id: "p_n", store: store, inProgressState: nil, nowMillis: 1, nowISO: "x"))
        XCTAssertEqual(try store.value(forKey: "cueScore.language.v1"), "en", "keys outside the namespace keep working")
        XCTAssertGreaterThan(io.hits, 0)
        let cold = PolysciasNativeStore(root: dir)
        XCTAssertEqual(try cold.rawValue(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_n"}]"#, "normal data unchanged on disk")
        XCTAssertEqual(try cold.rawValue(forKey: "cuescore-demo.players.v1"), #"[{"id":"p_d"}]"#, "demo data unchanged on disk")
        XCTAssertEqual(try cold.allKeys().filter { $0.contains("beforeDelete") }, [], "no backup was written")
        io.failNames = []   // not cached: the next read sees demo mode
        XCTAssertTrue(try store.isDemoMode())
        XCTAssertEqual(try store.value(forKey: "rotationScoreboard.players.v1"), #"[{"id":"p_d"}]"#)
    }
}
