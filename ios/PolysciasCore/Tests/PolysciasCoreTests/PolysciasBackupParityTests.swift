import XCTest
@testable import PolysciasCore

// Gate3 G3C (2026-11-26): Backup / Restore / Delete data against the public Build99 e755 real paths (tests/fixtures/polyscias-swiftui/backup-oracle.json:
// validate / migrate on crafted backups, the Settings suite export / restore (merge, replace, cancel, errors) / delete buttons; en, frozen time).

final class PolysciasBackupParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    var root: URL!
    override func setUpWithError() throws { root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-backup-\(UUID().uuidString)", isDirectory: true) }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    static let keys = [PolysciasBackup.playerKey, PolysciasBackup.recordKey, PolysciasBackup.categoryKey, PolysciasBackup.seasonKey]
    func str(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsStringOrEmpty($0) } ?? "" }
    func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    func parse(_ s: String?) -> J? { s.flatMap { try? PolysciasJSONText.decode($0) } }

    func store(with current: J?) throws -> PolysciasNativeStore {
        let store = PolysciasNativeStore(root: root.appendingPathComponent(UUID().uuidString))
        for (key, field) in zip(Self.keys, ["players", "records", "categories", "seasons"]) {
            if let v = current?[field], v != .null { try store.setValue(try PolysciasBackup.encode(v), forKey: key) }
        }
        return store
    }
    func storageMismatch(_ store: PolysciasNativeStore, _ expected: J?) -> [String] {
        var out: [String] = []
        for key in Self.keys {
            let web = expected?[key].flatMap { v -> J? in if case .string(let s) = v { return parse(s) }; return nil }
            let native = parse((try? store.value(forKey: key)) ?? nil)
            if web != native { out.append("\(key): web=\(String(describing: web).prefix(200)) swift=\(String(describing: native).prefix(200))") }
        }
        return out
    }

    func testBackupRestoreDeleteMatchThePublicPaths() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("backup-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        XCTAssertEqual(oracle["oracle"]?["indexSha256"], .string("8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c"))
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        func t(_ key: String, _ p: [String: String] = [:]) -> String { catalog.t(key, "en", p) }
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var checks = 0
        var mismatches: [String] = []
        func check(_ label: String, _ web: String, _ native: String) { checks += 1; if web != native { mismatches.append("\(label): web=\(web.prefix(240)) swift=\(native.prefix(240))") } }

        // validate / migrate
        guard case .object(let cases)? = oracle["validate"] else { return XCTFail("validate") }
        for (name, c) in cases.sorted(by: { $0.key < $1.key }) {
            let input = c["input"] ?? .null
            check("validate.\(name)", c["valid"] == .bool(true) ? "true" : "false", PolysciasBackup.validate(input) ? "true" : "false")
            do {
                let migrated = try PolysciasBackup.migrate(input)
                check("migrate.\(name)", c["error"] == nil || c["error"] == .null ? "ok" : str(c["error"]), "ok")
                if c["migrated"] != migrated { mismatches.append("migrate.\(name) value: web=\(String(describing: c["migrated"]).prefix(300)) swift=\(String(describing: migrated).prefix(300))") }
                checks += 1
            } catch let error as PolysciasBackup.MigrationError {
                check("migrate.\(name)", str(c["error"]), "TypeError:" + error.message)
            }
        }

        // export (the store holds the restore cases' "current" data)
        let exported = oracle["export"] ?? .null
        let exportStore = try store(with: arr(oracle["restore"]).first?["current"])
        let e = try PolysciasBackup.export(store: exportStore, now: now, timeZone: zone)
        check("export.filename", str(exported["name"]), e.filename)
        if parse(str(exported["text"])) != parse(e.text) { mismatches.append("export.payload: web=\(str(exported["text"]).prefix(400)) swift=\(e.text.prefix(400))") }
        checks += 1
        check("export.counts", str(exported["players"]) + "|" + str(exported["records"]),
              t("p3.2ba10b61", ["length": String(e.players), "count": String(e.players)]) + "|" + t("p3.d8d0de1a", ["length": String(e.records), "count": String(e.records)]))

        // restore
        for c in arr(oracle["restore"]) {
            let name = str(c["name"]), events = arr(c["events"])
            let s = try store(with: c["current"])
            var native: [(String, String)] = []
            var alertStorage: J?
            for ev in events where ev["type"] == .string("alert") { alertStorage = ev["storage"] }
            if let value = parse(str(c["raw"])) {
                if !PolysciasBackup.validate(value) { native.append(("alert", t("p3.f0bb2f87"))) }
                else if c["mode"] == .string("merge") {
                    do {
                        let counts = try PolysciasBackup.merge(value, store: s)
                        native.append(("alert", t("p3.d10fdb07", ["players": String(counts.players), "records": String(counts.records), "categories": String(counts.categories), "seasons": String(counts.seasons)])))
                    } catch { native.append(("alert", t(PolysciasBackup.failureKey(error)))) }
                } else {
                    do {
                        let plan = try PolysciasBackup.replacePlan(value, store: s)
                        let p: [String: String] = ["playerCount": String(plan.counts.players), "recordCount": String(plan.counts.records), "categoryCount": String(plan.counts.categories),
                                                   "seasonCount": String(plan.counts.seasons)]
                        native.append(("confirm", t("p3.7cf55249", p.merging(["legacyNote": plan.legacy ? "\n" + t("p3.ead08064") : ""]) { $1 })))
                        let answer = events.first { $0["type"] == .string("confirm") }?["answer"] == .bool(true)
                        if answer {
                            do { try PolysciasBackup.replace(plan, store: s); native.append(("alert", t("p3.005e9b87", p))) }
                            catch { native.append(("alert", t(PolysciasBackup.failureKey(error)))) }
                        }
                    } catch { native.append(("alert", t("p3.a9dad58f"))) }
                }
            } else { native.append(("alert", t("p3.585e6e68"))) }
            let expectedEvents = events.map { event -> String in
                let message = str(event["text"])
                let branded = name == "selectInvalidBackup" ? message.replacingOccurrences(of: "CueScore Apps", with: "Polyscias") : message
                return str(event["type"]) + ":" + branded
            }
            check("restore.\(name).events", expectedEvents.joined(separator: "‖"), native.map { "\($0.0):\($0.1)" }.joined(separator: "‖"))
            let expected = alertStorage ?? c["storage"]
            for m in storageMismatch(s, expected) { mismatches.append("restore.\(name) \(m)") }
            checks += 4
        }

        // delete
        for c in arr(oracle["delete"]) {
            let name = str(c["name"]), events = arr(c["events"])
            let s = try store(with: c["current"])
            let kind: PolysciasBackup.DeleteKind = c["button"] == .string("suiteDeleteRecords") ? .records : c["button"] == .string("suiteDeletePlayers") ? .players : .all
            var answers = events.filter { $0["type"] == .string("confirm") }.map { $0["answer"] == .bool(true) }
            var native: [(String, String)] = []
            func ask(_ text: String) -> Bool { native.append(("confirm", text)); return answers.isEmpty ? true : answers.removeFirst() }
            let count = try PolysciasBackup.deleteCount(kind, store: s)
            switch kind {
            case .records:
                if count == 0 { native.append(("alert", t("p3.d9322e4d"))) }
                else if ask(t("p3.361d2983", ["count": String(count)])) { _ = try PolysciasBackup.deleteAll(.records, store: s, nowMillis: 1_800_000_000_000, nowISO: "2027-01-15T08:00:00.000Z"); native.append(("alert", t("p3.5ef2ad16", ["count": String(count)]))) }
            case .players:
                if count == 0 { native.append(("alert", t("p3.e6faea08"))) }
                else if ask(t("p3.bff826e9", ["count": String(count)])) { _ = try PolysciasBackup.deleteAll(.players, store: s, nowMillis: 1_800_000_000_000, nowISO: "2027-01-15T08:00:00.000Z"); native.append(("alert", t("p3.8a7dd263", ["count": String(count)]))) }
            case .all:
                if ask(t("p3.b7564cb8")), ask(t("p3.df437058")) { _ = try PolysciasBackup.deleteAll(.all, store: s, nowMillis: 1_800_000_000_000, nowISO: "2027-01-15T08:00:00.000Z"); native.append(("alert", t("p3.40357790"))) }
            }
            check("delete.\(name).events", events.map { "\(str($0["type"])):\(str($0["text"]))" }.joined(separator: "‖"), native.map { "\($0.0):\($0.1)" }.joined(separator: "‖"))
            for m in storageMismatch(s, c["storage"]) { mismatches.append("delete.\(name) \(m)") }
            let webBackups = arr(c["storage"]?["backups"]).map { (str($0["key"]), parse(str($0["value"]))) }
            let nativeBackups = try s.allKeys().filter { $0.contains("beforeDelete") }.map { ($0, parse(try s.rawValue(forKey: $0))) }
            check("delete.\(name).backupKeys", webBackups.map(\.0).joined(separator: "‖"), nativeBackups.map(\.0).joined(separator: "‖"))
            if webBackups.map(\.1) != nativeBackups.map(\.1) { mismatches.append("delete.\(name).backupValues differ") }
            checks += 4
        }
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches / \(checks) checks:\n" + mismatches.prefix(30).joined(separator: "\n"))
        print("backup parity: \(checks) checks, \(mismatches.count) mismatches")
    }

    /// Restore transaction under faults (CueScoreRestoreSafetyV160): a failed write rolls back to the exact previous values; storage full keeps the
    /// quota messages; a failed rollback is reported as such. The in-progress match is never in a backup.
    func testRestoreTransactionFaultsAndBackupExcludesTheInProgressMatch() throws {
        final class WriteFailIO: PolysciasFileIO {
            let disk = PolysciasDiskIO(); var failOnWrite: Int?; var writes = 0; var full = false; var failAllAfter: Int?
            func read(_ url: URL) throws -> Data? { try disk.read(url) }
            func writeAtomic(_ data: Data, to url: URL) throws {
                writes += 1
                if let limit = failAllAfter, writes > limit { throw PolysciasStoreError.writeFailed(code: 5) }
                if writes == failOnWrite { throw full ? PolysciasStoreError.deviceStorageFull : PolysciasStoreError.writeFailed(code: 5) }
                try disk.writeAtomic(data, to: url)
            }
            func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
            func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
            func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
        }
        let backup: J = try PolysciasJSONText.decode(#"{"format":"cuescore-apps-backup","schemaVersion":2,"players":[{"id":"n1","name":"New"}],"matchRecords":[{"id":"nr","players":{"1":{"name":"New"},"2":{"name":"X"}}}],"matchCategories":[],"matchSeasons":["S"]}"#)
        func seeded(_ io: WriteFailIO) throws -> PolysciasNativeStore {
            let dir = root.appendingPathComponent(UUID().uuidString)
            let seed = PolysciasNativeStore(root: dir)
            try seed.setValue(#"[{"id":"p1","name":"Old"}]"#, forKey: PolysciasBackup.playerKey)
            try seed.setValue(#"[{"id":"r1","players":{"1":{"name":"Old"},"2":{"name":"Y"}}}]"#, forKey: PolysciasBackup.recordKey)
            try seed.setValue(#"{"schemaVersion":1,"state":{}}"#, forKey: "cueScore.inProgressMatch.v1")
            return PolysciasNativeStore(root: dir, io: io)
        }
        // A write fails after the first entry was written -> rolled back, message p3.22c6262c.
        for failOn in [1, 3] {
            let io = WriteFailIO(); let store = try seeded(io)
            let before = try Self.keys.map { try store.value(forKey: $0) }
            io.failOnWrite = failOn
            XCTAssertThrowsError(try PolysciasBackup.replace(try PolysciasBackup.replacePlan(backup, store: store), store: store)) { error in
                XCTAssertEqual(PolysciasBackup.failureKey(error), "p3.22c6262c")
            }
            XCTAssertEqual(try Self.keys.map { try store.value(forKey: $0) }, before, "failOn \(failOn)")
        }
        // Storage full on the very first write: nothing changed -> p3.67e00816.
        do {
            let io = WriteFailIO(); let store = try seeded(io); io.failOnWrite = 1; io.full = true
            XCTAssertThrowsError(try PolysciasBackup.merge(backup, store: store)) { XCTAssertEqual(PolysciasBackup.failureKey($0), "p3.67e00816") }
        }
        // Storage full after a write: the journalled transaction leaves everything unchanged -> p3.67e00816 (was p3.a9da4ca1 with per-key writes).
        do {
            let io = WriteFailIO(); let store = try seeded(io); io.failOnWrite = 3; io.full = true
            XCTAssertThrowsError(try PolysciasBackup.merge(backup, store: store)) { XCTAssertEqual(PolysciasBackup.failureKey($0), "p3.67e00816") }
        }
        // Every write fails after two: still unchanged, no rollback needed -> p3.22c6262c (was p3.14a35068 with per-key writes, Review08).
        do {
            let io = WriteFailIO(); let store = try seeded(io); io.failAllAfter = 2
            XCTAssertThrowsError(try PolysciasBackup.merge(backup, store: store)) { XCTAssertEqual(PolysciasBackup.failureKey($0), "p3.22c6262c") }
        }
        // Export: the four data keys only.
        let store = try seeded(WriteFailIO())
        let export = try PolysciasBackup.export(store: store, now: Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertFalse(export.text.contains("inProgress") || export.text.contains("\"state\""), export.text)
        XCTAssertEqual(try PolysciasJSONText.decode(export.text)["players"], try PolysciasJSONText.decode(#"[{"id":"p1","name":"Old","memo":"","avatar":{"type":"default","id":"default_silhouette"}}]"#))
    }

    /// Codex Continue Review08: a confirmed replace while the disk becomes full after N writes and STAYS full. Warm and cold reads must show the
    /// four keys either all original (the call threw) or all new (the call succeeded); never a mix.
    func testReplaceUnderPersistentFullDiskIsAllOrNothing() throws {
        final class FullAfterIO: PolysciasFileIO {
            let disk = PolysciasDiskIO(); var allowed: Int; var writes = 0
            init(allowed: Int) { self.allowed = allowed }
            func read(_ url: URL) throws -> Data? { try disk.read(url) }
            func writeAtomic(_ data: Data, to url: URL) throws { writes += 1; if writes > allowed { throw PolysciasStoreError.deviceStorageFull }; try disk.writeAtomic(data, to: url) }
            func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
            func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
            func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
        }
        let backup: J = try PolysciasJSONText.decode(#"{"format":"cuescore-apps-backup","schemaVersion":2,"players":[{"id":"n1","name":"New"}],"matchRecords":[{"id":"nr","players":{"1":{"name":"New"},"2":{"name":"X"}}}],"matchCategories":[{"id":"c"}],"matchSeasons":["S"]}"#)
        let original = [#"[{"id":"p1","name":"Old"}]"#, #"[{"id":"r1","players":{"1":{"name":"Old"},"2":{"name":"Y"}}}]"#, #"[{"id":"category_free"}]"#, #"["2026"]"#]
        var outcomes: [String] = []
        for allowed in 0...12 {
            let dir = root.appendingPathComponent("full-\(allowed)")
            let seed = PolysciasNativeStore(root: dir)
            for (key, value) in zip(Self.keys, original) { try seed.setValue(value, forKey: key) }
            let store = PolysciasNativeStore(root: dir, io: FullAfterIO(allowed: allowed))
            let plan = try PolysciasBackup.replacePlan(backup, store: store)
            var succeeded = true
            do { try PolysciasBackup.replace(plan, store: store) } catch { succeeded = false; XCTAssertEqual(PolysciasBackup.failureKey(error), "p3.67e00816", "N=\(allowed)") }
            for reader in [store, PolysciasNativeStore(root: dir)] {
                let values = try Self.keys.map { try reader.value(forKey: $0) }
                if succeeded {
                    let c = plan.canonical
                    XCTAssertEqual(values.map { parse($0) }, [.array(PolysciasPlayerLibrary.normalize(arr(c["players"]))), c["matchRecords"], c["matchCategories"], c["matchSeasons"]], "N=\(allowed) new")
                } else {
                    XCTAssertEqual(values, original.map { Optional($0) }, "N=\(allowed) original")
                }
            }
            outcomes.append("\(allowed):\(succeeded ? "new" : "original")")
        }
        print("persistent full disk: " + outcomes.joined(separator: " "))
        XCTAssertTrue(outcomes.contains { $0.hasSuffix("original") } && outcomes.contains { $0.hasSuffix("new") })
    }

    /// A committed journal whose pointer switch failed: reads (warm and cold) give the new values; the next write of such a key finishes it.
    func testPendingJournalIsReadConsistentlyAndFinishedByTheNextWrite() throws {
        final class FailFromIO: PolysciasFileIO {
            let disk = PolysciasDiskIO(); var failFrom: Int; var writes = 0
            init(failFrom: Int) { self.failFrom = failFrom }
            func read(_ url: URL) throws -> Data? { try disk.read(url) }
            func writeAtomic(_ data: Data, to url: URL) throws { writes += 1; if writes >= failFrom { throw PolysciasStoreError.deviceStorageFull }; try disk.writeAtomic(data, to: url) }
            func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
            func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
            func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
        }
        let dir = root.appendingPathComponent("pending")
        let seed = PolysciasNativeStore(root: dir)
        try seed.setValue("old-a", forKey: "a"); try seed.setValue("old-b", forKey: "b")
        // 2 generation writes + 1 journal write succeed, the pointer switch (4th write) fails.
        let store = PolysciasNativeStore(root: dir, io: FailFromIO(failFrom: 4))
        try store.setValues([(key: "a", value: "new-a"), (key: "b", value: "new-b")])
        XCTAssertEqual(try store.value(forKey: "a"), "new-a"); XCTAssertEqual(try store.value(forKey: "b"), "new-b")
        let cold = PolysciasNativeStore(root: dir)
        XCTAssertEqual(try cold.value(forKey: "a"), "new-a"); XCTAssertEqual(try cold.value(forKey: "b"), "new-b")
        XCTAssertEqual(try cold.allKeys(), ["a", "b"])
        try cold.setValue("newer-a", forKey: "a")
        XCTAssertEqual(try cold.value(forKey: "a"), "newer-a"); XCTAssertEqual(try cold.value(forKey: "b"), "new-b")
        XCTAssertEqual(try PolysciasNativeStore(root: dir).value(forKey: "b"), "new-b")
    }
}

