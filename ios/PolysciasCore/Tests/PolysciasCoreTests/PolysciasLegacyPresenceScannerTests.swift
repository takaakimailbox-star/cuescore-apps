import XCTest
@testable import PolysciasCore

// Polyscias full-native Gate1 r5 (2026-11-25, after Codex's presence review): the presence scan has three answers and an error is
// never reported as "no old data". Synthetic directory layouts only (the WebKit layout observed on the iOS 27 Simulator).

final class PolysciasLegacyPresenceScannerTests: XCTestCase {
    var library: URL!
    let originBytes = Data([9, 0, 0, 0, 1] + Array("capacitor".utf8) + [9, 0, 0, 0, 1] + Array("localhost".utf8) + [0])

    override func setUpWithError() throws {
        library = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-presence-\(UUID().uuidString)/Library", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws {
        // restore permissions so the temp tree can be removed
        if let walker = FileManager.default.enumerator(atPath: library.deletingLastPathComponent().path) {
            for case let path as String in walker { chmod(library.deletingLastPathComponent().appendingPathComponent(path).path, 0o755) }
        }
        chmod(library.path, 0o755)
        try? FileManager.default.removeItem(at: library.deletingLastPathComponent())
    }

    /// Library/WebKit/<bundle>/WebsiteData/Default/<h>/<h>/{origin, LocalStorage/localstorage.sqlite3}
    @discardableResult
    func makeOrigin(_ bytes: Data, database: Bool = true, hash: String = "h1") throws -> URL {
        let dir = library.appendingPathComponent("WebKit/com.example.app/WebsiteData/Default/\(hash)/\(hash)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir.appendingPathComponent("LocalStorage"), withIntermediateDirectories: true)
        try bytes.write(to: dir.appendingPathComponent("origin"))
        if database { try Data("sqlite".utf8).write(to: dir.appendingPathComponent("LocalStorage/localstorage.sqlite3")) }
        return dir
    }

    func testNoLibraryURLIsUnknown() {
        XCTAssertNil(PolysciasLegacyPresenceScanner.scan(library: nil))
    }

    func testNoWebKitDirectoryIsConfirmedAbsent() {
        XCTAssertEqual(PolysciasLegacyPresenceScanner.scan(library: library), false)
    }

    func testUnlistableLibraryWithoutWebKitIsUnknown() throws {
        chmod(library.path, 0o000)
        XCTAssertNil(PolysciasLegacyPresenceScanner.scan(library: library), "not found may only mean not allowed")
    }

    func testBuild99OriginWithDatabaseIsPresent() throws {
        try makeOrigin(originBytes)
        XCTAssertEqual(PolysciasLegacyPresenceScanner.scan(library: library), true)
    }

    func testOlderLayoutFileIsPresent() throws {
        let dir = library.appendingPathComponent("WebKit/WebsiteData/LocalStorage", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data().write(to: dir.appendingPathComponent("capacitor_localhost_0.localstorage"))
        XCTAssertEqual(PolysciasLegacyPresenceScanner.scan(library: library), true)
    }

    func testOtherOriginOrNoDatabaseIsAbsent() throws {
        try makeOrigin(Data("https\u{9}example.com".utf8), hash: "h2")
        try makeOrigin(originBytes, database: false, hash: "h3")
        XCTAssertEqual(PolysciasLegacyPresenceScanner.scan(library: library), false)
    }

    func testUnreadableOriginFileIsUnknown() throws {
        let dir = try makeOrigin(originBytes, database: false)
        chmod(dir.appendingPathComponent("origin").path, 0o000)
        XCTAssertNil(PolysciasLegacyPresenceScanner.scan(library: library))
    }

    func testDeniedTraversalIsUnknown() throws {
        let dir = try makeOrigin(originBytes)
        chmod(dir.path, 0o000) // the origin directory cannot be listed
        XCTAssertNil(PolysciasLegacyPresenceScanner.scan(library: library))
    }

    func testUnlistableLocalStorageOfTheBuild99OriginIsUnknown() throws {
        let dir = try makeOrigin(originBytes, database: true)
        chmod(dir.appendingPathComponent("LocalStorage").path, 0o000)
        XCTAssertNil(PolysciasLegacyPresenceScanner.scan(library: library))
    }

    func testAPositiveMatchElsewhereStillCountsWhenAnotherBranchIsUnreadable() throws {
        try makeOrigin(originBytes, hash: "a-readable")
        let blocked = try makeOrigin(Data("other".utf8), hash: "z-blocked")
        chmod(blocked.path, 0o000)
        XCTAssertEqual(PolysciasLegacyPresenceScanner.scan(library: library), true)
    }

    /// End to end with the migration: an unknown scan is never recorded as a fresh install.
    func testUnknownScanWithAnEmptyReadIsNotAFreshInstall() async throws {
        let root = library.deletingLastPathComponent().appendingPathComponent("native", isDirectory: true)
        let migration = PolysciasLegacyMigration(root: root)
        let reader = FakeLegacyReader([:]); reader.recordPresent = false
        chmod(library.path, 0o000)
        let files = PolysciasLegacyPresenceScanner.scan(library: library)
        XCTAssertNil(files)
        let outcome = await migration.run(reader: reader, presenceProbe: { PolysciasLegacyPresence(files: files, records: false) })
        XCTAssertEqual(outcome, .failed(.legacyPresenceUnknown))
        XCTAssertFalse(migration.isCommitted)
    }
}
