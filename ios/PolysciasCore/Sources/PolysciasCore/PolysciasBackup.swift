import Foundation

// Polyscias full-native Gate3 G3C (2026-11-26): Backup / Restore / Delete data of the public Build99 e755 (index.html 17416-17930 data management,
// 27049-27344 Settings suite v2.0, 9560-9645 CueScoreRestoreSafetyV160, match-sharing-persistence-v1.js mergeMatchRecords). The in-progress match
// is never part of a backup (only the four data keys). Old backups (rotation-scoreboard-backup, schema 1, no categories / seasons) are read
// forward. Restore writes are one transaction with read-back and rollback. Checked against tests/fixtures/polyscias-swiftui/backup-oracle.json.

public enum PolysciasBackup {
    public typealias J = PolysciasJSONValue
    public static let format = "cuescore-apps-backup", legacyFormat = "rotation-scoreboard-backup", schemaVersion = 2, appVersion = "1.4"
    public static let playerKey = "rotationScoreboard.players.v1", recordKey = "rotationScoreboard.matchRecords.v1"
    public static let categoryKey = "rotationScoreboard.matchCategories.v1", seasonKey = "rotationScoreboard.matchSeasons.v1"
    static func n(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    static func str(_ v: J?) -> String { PolysciasThreeCushion.jsStringOrEmpty(v) }
    static func array(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    static func isArray(_ v: J?) -> Bool { if case .array? = v { return true }; return false }
    static func isObject(_ v: J?) -> Bool { if case .object? = v { return true }; return false }
    static func nullish(_ a: J?, _ b: @autoclosure () -> J?) -> J? { if let a, a != .null { return a }; return b() }

    // MARK: Encoding

    static func encode(_ value: J) throws -> String {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.withoutEscapingSlashes]
        return String(decoding: try encoder.encode(value), as: UTF8.self)
    }
    /// `safelyReadArray(key)` / the suite's `readArray(key)`: an unreadable or non-array value is [].
    static func readArray(_ store: PolysciasNativeStore, _ key: String) throws -> [J] {
        guard let raw = try store.value(forKey: key), !raw.isEmpty, let value = try? PolysciasJSONText.decode(raw), case .array(let items) = value else { return [] }
        return items
    }

    // MARK: Export (makeBackupPayload / exportBackup)

    public struct Export: Equatable { public var text: String; public var filename: String; public var players: Int; public var records: Int; public var categories: Int; public var seasons: Int }

    /// The backup file: the four data arrays only (never the in-progress match), players normalized (cueScoreNormalizePlayersToDefaultAvatarV4).
    public static func export(store: PolysciasNativeStore, now: Date, timeZone: TimeZone = .current) throws -> Export {
        let players = PolysciasPlayerLibrary.normalize(try readArray(store, playerKey))
        let records = try readArray(store, recordKey), categories = try readArray(store, categoryKey), seasons = try readArray(store, seasonKey)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        func pretty(_ value: J) throws -> String {
            String(decoding: try encoder.encode(value), as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                .map { $0.offset == 0 ? String($0.element) : "  " + $0.element }.joined(separator: "\n")
        }
        let fields: [(String, J)] = [("format", .string(format)), ("appName", .string("CueScore Apps")), ("schemaVersion", .number(Double(schemaVersion))),
                                     ("appVersion", .string(appVersion)), ("gameType", .string("rotation")), ("exportedAt", .string(PolysciasClock.isoString(now))),
                                     ("players", .array(players)), ("matchRecords", .array(records)), ("matchCategories", .array(categories)), ("matchSeasons", .array(seasons))]
        let body = try fields.map { "  \(try encode(.string($0.0))): \(try pretty($0.1))" }.joined(separator: ",\n")
        return Export(text: "{\n" + body + "\n}", filename: filename(now, timeZone: timeZone), players: players.count, records: records.count, categories: categories.count, seasons: seasons.count)
    }

    /// `CueScore_Apps_v1.0_Backup_YYYYMMDD_HHmm.json` (local time).
    public static func filename(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        func p(_ v: Int?) -> String { String(format: "%02d", v ?? 0) }
        return "CueScore_Apps_v1.0_Backup_\(c.year ?? 0)\(p(c.month))\(p(c.day))_\(p(c.hour))\(p(c.minute)).json"
    }

    // MARK: Validate / migrate (validateBackup / migrateBackupToCanonicalV170)

    static let uuidV4 = try! NSRegularExpression(pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$", options: [.caseInsensitive])
    static func isUuidV4(_ v: J?) -> Bool {
        guard case .string(let s)? = v else { return false }
        return uuidV4.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }
    public enum SharingError: Error, Equatable { case malformedSharedMatchId, duplicateSharedMatchId, localSharedIdConflict }
    /// `assertOptionalSharedMatchId(record)`.
    static func sharedId(_ record: J) throws -> String? {
        guard let value = record["sharedMatchId"], value != .null else { return nil }
        guard isUuidV4(value), case .string(let s) = value else { throw SharingError.malformedSharedMatchId }
        return s
    }
    /// `validateSharedMatchIds(records)`.
    static func validateSharedIds(_ records: [J]) throws {
        var seen = Set<String>()
        for record in records {
            guard let value = try sharedId(record) else { continue }
            if !seen.insert(value.lowercased()).inserted { throw SharingError.duplicateSharedMatchId }
        }
    }
    static func localId(_ record: J) -> String { PolysciasJS.trim(PolysciasThreeCushion.jsString(nullish(record["id"], record["matchId"]) ?? .string(""))) }

    public static func validate(_ value: J) -> Bool {
        guard isObject(value) else { return false }
        guard value["format"] == .string(format) || value["format"] == .string(legacyFormat) else { return false }
        guard isArray(value["players"]), isArray(value["matchRecords"]) else { return false }
        if let sv = value["schemaVersion"], sv != .null {
            let d = n(sv)
            guard d.isFinite, d.rounded(.towardZero) == d, d >= 1, d <= Double(schemaVersion) else { return false }
        }
        if let c = value["matchCategories"], c != .null, !isArray(c) { return false }
        if let s = value["matchSeasons"], s != .null, !isArray(s) { return false }
        for player in array(value["players"]) where !isObject(player) { return false }
        for record in array(value["matchRecords"]) {
            guard isObject(record), isObject(record["players"]) else { return false }
            guard truthy(record["players"]?["1"]), truthy(record["players"]?["2"]) else { return false }
            guard (try? sharedId(record)) != nil || record["sharedMatchId"] == nil || record["sharedMatchId"] == .null else { return false }
        }
        let ids = array(value["matchRecords"]).map { r -> String in
            let v: J? = truthy(r["id"]) ? r["id"] : truthy(r["matchId"]) ? r["matchId"] : nil
            return PolysciasJS.trim(v.map { PolysciasThreeCushion.jsString($0) } ?? "")
        }.filter { !$0.isEmpty }
        guard Set(ids).count == ids.count else { return false }
        return (try? validateSharedIds(array(value["matchRecords"]))) != nil
    }

    public enum MigrationError: Error, Equatable {
        case invalid, unsupportedSchema, playerIdentity, playerIdsDuplicated, matchIdentity, matchIdsDuplicated
        public var message: String {
            switch self {
            case .invalid: return "Unsupported or invalid CueScore backup."
            case .unsupportedSchema: return "Unsupported CueScore backup schema"
            case .playerIdentity: return "Backup player identity is incomplete."
            case .playerIdsDuplicated: return "Backup player IDs are duplicated."
            case .matchIdentity: return "Backup match identity is incomplete."
            case .matchIdsDuplicated: return "Backup match IDs are duplicated."
            }
        }
    }

    public static func migrate(_ value: J) throws -> J {
        guard validate(value), case .object(var out) = value else { throw MigrationError.invalid }
        let sv = PolysciasThreeCushion.orValue(n(value["schemaVersion"]), 1)
        guard sv == 1 || sv == 2 else { throw MigrationError.unsupportedSchema }
        let players: [J] = PolysciasPlayerLibrary.normalize(array(value["players"])).map { p in
            guard case .object(var o) = p else { return p }
            o["id"] = .string(PolysciasJS.trim(PolysciasThreeCushion.jsString(nullish(p["id"], nullish(p["playerId"], p["uuid"])) ?? .string(""))))
            return .object(o)
        }
        if players.contains(where: { str($0["id"]).isEmpty || PolysciasJS.trim(str($0["name"])).isEmpty }) { throw MigrationError.playerIdentity }
        if Set(players.map { str($0["id"]) }).count != players.count { throw MigrationError.playerIdsDuplicated }
        func side(_ s: J?) -> J {
            guard case .object(var o)? = s else { return s ?? .object([:]) }
            if let r = o["registeredPlayerId"], r != .null { o["registeredPlayerId"] = .string(PolysciasJS.trim(PolysciasThreeCushion.jsString(r))) }
            return .object(o)
        }
        let records: [J] = try array(value["matchRecords"]).map { r in
            let id = localId(r)
            guard !id.isEmpty, case .object(var o) = r, case .object(var ps)? = r["players"] else { throw MigrationError.matchIdentity }
            o["id"] = .string(id)
            ps["1"] = side(ps["1"]); ps["2"] = side(ps["2"])
            o["players"] = .object(ps)
            return PolysciasMatchRecord.normalize(.object(o))
        }
        if Set(records.map { str($0["id"]) }).count != records.count { throw MigrationError.matchIdsDuplicated }
        out["schemaVersion"] = .number(Double(schemaVersion))
        out["players"] = .array(players)
        out["matchRecords"] = .array(records)
        // `...value` keeps a null matchCategories / matchSeasons as it is (validation rejects any other non-array value).
        return .object(out)
    }

    // MARK: Merge (the suite's mergeBackup)

    static func normalizeText(_ v: J?) -> String {
        let s = (v == nil || v == .null) ? "" : PolysciasThreeCushion.jsString(v!)
        let collapsed = PolysciasJS.trim(s.precomposedStringWithCompatibilityMapping).replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return PolysciasJS.identityLower(collapsed)
    }
    static func playerKey(_ p: J) -> String {
        let id = nullish(p["id"], nullish(p["playerId"], p["uuid"]))
        return truthy(id) ? "id:" + PolysciasThreeCushion.jsString(id!) : "name:" + normalizeText(p["name"])
    }
    static func listItemKey(_ item: J) -> String {
        if case .string = item { return "text:" + normalizeText(item) }
        let fallback: () -> J = {
            let nameOrLabel = nullish(item["name"], item["label"])
            if let nameOrLabel { return .string(normalizeText(nameOrLabel)) }
            return .string(normalizeText(.string((try? encode(item)) ?? "")))
        }
        let id = nullish(item["id"], item["key"]) ?? fallback()
        return "id:" + PolysciasThreeCushion.jsString(id)
    }
    static func mergeUnique(_ current: [J], _ incoming: [J], _ key: (J) -> String) -> (value: [J], added: Int) {
        var keys = Set(current.map(key)); var added: [J] = []
        for item in incoming where keys.insert(key(item)).inserted { added.append(item) }
        return (current + added, added.count)
    }
    static func legacyRecordKey(_ r: J) -> String {
        let p1 = r["players"]?["1"] ?? .object([:]), p2 = r["players"]?["2"] ?? .object([:])
        let when: J? = truthy(r["startedAt"]) ? r["startedAt"] : truthy(r["playedAt"]) ? r["playedAt"] : truthy(r["endedAt"]) ? r["endedAt"] : nil
        func score(_ v: J?) -> String { PolysciasInProgressSnapshot.jsNumberToString(truthy(v) ? n(v) : 0) }
        return ["legacy", when.map { PolysciasThreeCushion.jsString($0) } ?? "", normalizeText(p1["name"]), normalizeText(p2["name"]), score(p1["score"]), score(p2["score"])].joined(separator: "|")
    }
    /// `CueScoreMatchSharingPersistenceV1.mergeMatchRecords(current, incoming)`.
    static func mergeMatchRecords(_ base: [J], _ additions: [J]) throws -> (value: [J], added: Int) {
        try validateSharedIds(base); try validateSharedIds(additions)
        var result = base, byLocal: [String: J] = [:], byShared: [String: J] = [:]
        for r in base { let id = localId(r); if !id.isEmpty { byLocal[id] = r }; if let s = try sharedId(r) { byShared[s.lowercased()] = r } }
        var added = 0
        for r in additions {
            let id = localId(r), shared = try sharedId(r)
            if !id.isEmpty, let existing = byLocal[id] {
                if let shared, let localShared = try sharedId(existing), shared.lowercased() != localShared.lowercased() { throw SharingError.localSharedIdConflict }
                continue
            }
            if let shared, byShared[shared.lowercased()] != nil { continue }
            if id.isEmpty {
                let key = legacyRecordKey(r)
                if result.contains(where: { localId($0).isEmpty && legacyRecordKey($0) == key }) { continue }
            }
            result.append(r); added += 1
            if !id.isEmpty { byLocal[id] = r }
            if let shared { byShared[shared.lowercased()] = r }
        }
        return (result, added)
    }

    public struct Counts: Equatable { public var players: Int; public var records: Int; public var categories: Int; public var seasons: Int }

    public static func merge(_ backup: J, store: PolysciasNativeStore) throws -> Counts {
        let canonical = try migrate(backup)
        let players = try readArray(store, playerKey), records = try readArray(store, recordKey)
        let categories = try readArray(store, categoryKey), seasons = try readArray(store, seasonKey)
        let nextPlayers = mergeUnique(players, array(canonical["players"]), playerKey)
        let nextRecords = try mergeMatchRecords(records, array(canonical["matchRecords"]))
        let nextCategories = mergeUnique(categories, array(canonical["matchCategories"]), listItemKey)
        let nextSeasons = mergeUnique(seasons, array(canonical["matchSeasons"]), listItemKey)
        try performTransaction(store: store, snapshotKeys: [playerKey, recordKey, categoryKey, seasonKey],
                               entries: [(playerKey, .array(nextPlayers.value)), (recordKey, .array(nextRecords.value)), (categoryKey, .array(nextCategories.value)), (seasonKey, .array(nextSeasons.value))])
        return Counts(players: nextPlayers.added, records: nextRecords.added, categories: nextCategories.added, seasons: nextSeasons.added)
    }

    // MARK: Replace (importBackupFile)

    public struct ReplacePlan { public var canonical: J; public var counts: Counts; public var legacy: Bool }
    public static func replacePlan(_ backup: J, store: PolysciasNativeStore) throws -> ReplacePlan {
        let canonical = try migrate(backup)
        let hasCategories = isArray(canonical["matchCategories"]), hasSeasons = isArray(canonical["matchSeasons"])
        let categories = hasCategories ? array(canonical["matchCategories"]) : try readArray(store, categoryKey)
        let seasons = hasSeasons ? array(canonical["matchSeasons"]) : try readArray(store, seasonKey)
        return ReplacePlan(canonical: canonical, counts: Counts(players: array(canonical["players"]).count, records: array(canonical["matchRecords"]).count,
                                                                 categories: categories.count, seasons: seasons.count), legacy: !hasCategories || !hasSeasons)
    }
    public static func replace(_ plan: ReplacePlan, store: PolysciasNativeStore) throws {
        var entries: [(String, J)] = [(playerKey, .array(PolysciasPlayerLibrary.normalize(array(plan.canonical["players"])))), (recordKey, .array(array(plan.canonical["matchRecords"])))]
        if isArray(plan.canonical["matchCategories"]) { entries.append((categoryKey, plan.canonical["matchCategories"]!)) }
        if isArray(plan.canonical["matchSeasons"]) { entries.append((seasonKey, plan.canonical["matchSeasons"]!)) }
        try performTransaction(store: store, snapshotKeys: [playerKey, recordKey, categoryKey, seasonKey], entries: entries)
    }

    // MARK: Transaction (CueScoreRestoreSafetyV160)

    public struct TransactionError: Error, Equatable { public var dataUnchanged: Bool; public var rollbackVerified: Bool; public var quota: Bool }

    static func performTransaction(store: PolysciasNativeStore, snapshotKeys: [String], entries: [(String, J)]) throws {
        var snapshot: [(String, String?)] = []
        for key in snapshotKeys { snapshot.append((key, try store.value(forKey: key))) }
        func matches() -> Bool { snapshot.allSatisfy { ((try? store.value(forKey: $0.0)) ?? nil) == $0.1 } }
        // One store transaction (journal commit point, Codex Continue Review08): a failure leaves the four keys exactly as they were, also when
        // the disk stays full and after a cold start; the rollback below is only a second line of defence.
        do {
            let texts = try entries.map { ($0.0, try encode($0.1)) }
            try store.setValues(texts.map { (key: $0.0, value: Optional($0.1)) })
            for (key, text) in texts { guard try store.value(forKey: key) == text else { throw PolysciasStoreError.readBackMismatch(key) } }
        } catch {
            let quota = (error as? PolysciasStoreError) == .deviceStorageFull
            let unchanged = matches()
            var verified = unchanged
            if !unchanged {
                for (key, raw) in snapshot {
                    if let raw { try? store.setValue(raw, forKey: key) } else { try? store.removeValue(forKey: key) }
                }
                verified = matches()
            }
            throw TransactionError(dataUnchanged: unchanged, rollbackVerified: verified, quota: quota)
        }
    }

    /// `restoreFailureMessageV160(error)` (an error before the transaction has no flags: p3.5de365db).
    public static func failureKey(_ error: Error) -> String {
        guard let e = error as? TransactionError else { return "p3.5de365db" }
        if !e.rollbackVerified { return "p3.14a35068" }
        if e.quota { return e.dataUnchanged ? "p3.67e00816" : "p3.a9da4ca1" }
        return "p3.22c6262c"
    }

    // MARK: Delete data (deleteAllMatchRecords / deleteAllPlayers / deleteAllData)

    public enum DeleteKind: String { case records, players, all }

    /// `createDestructiveBackupV132(reason, extra)` with the current data.
    static func destructiveBackup(store: PolysciasNativeStore, reason: String, extra: [String: J], nowMillis: Double, nowISO: String) throws -> String {
        var snapshot: [String: J] = ["schemaVersion": .string("1.0-RC59"), "reason": .string(reason), "createdAt": .string(nowISO),
                                     "players": .array(try PolysciasPlayerLibrary.read(store)),
                                     "matchRecords": .array(try PolysciasMatchRecord.readHistory(try store.value(forKey: recordKey))),
                                     "matchCategories": .array(PolysciasPlayerLibrary.jsonArray(try store.value(forKey: categoryKey))),
                                     "matchSeasons": .array(PolysciasPlayerLibrary.jsonArray(try store.value(forKey: seasonKey)))]
        for (k, v) in extra { snapshot[k] = v }
        let key = "\(try store.beforeDeletePrefix()).\(PolysciasInProgressSnapshot.jsNumberToString(nowMillis))"
        try store.setValue(try encode(.object(snapshot)), forKey: key)
        return key
    }

    /// The count shown in the first confirm (0 = nothing to delete: p3.d9322e4d / p3.e6faea08).
    public static func deleteCount(_ kind: DeleteKind, store: PolysciasNativeStore) throws -> Int {
        switch kind {
        case .records: return try PolysciasMatchRecord.readHistory(try store.value(forKey: recordKey)).count
        case .players: return try PolysciasPlayerLibrary.read(store).count
        case .all: return -1
        }
    }

    public static func deleteAll(_ kind: DeleteKind, store: PolysciasNativeStore, nowMillis: Double, nowISO: String) throws -> Int {
        switch kind {
        case .records:
            let count = try deleteCount(.records, store: store)
            _ = try destructiveBackup(store: store, reason: "delete-all-match-records", extra: ["deletedRecordCount": .number(Double(count))], nowMillis: nowMillis, nowISO: nowISO)
            try store.setValue("[]", forKey: recordKey)
            return count
        case .players:
            let count = try deleteCount(.players, store: store)
            _ = try destructiveBackup(store: store, reason: "delete-all-players", extra: ["deletedPlayerCount": .number(Double(count))], nowMillis: nowMillis, nowISO: nowISO)
            try store.setValue("[]", forKey: playerKey)
            return count
        case .all:
            _ = try destructiveBackup(store: store, reason: "delete-all-local-data", extra: [:], nowMillis: nowMillis, nowISO: nowISO)
            try store.setValues([(key: playerKey, value: "[]"), (key: recordKey, value: "[]"), (key: categoryKey, value: nil), (key: seasonKey, value: nil)])
            let remaining = try [playerKey, recordKey].filter { try store.value(forKey: $0) != "[]" } + [categoryKey, seasonKey].filter { try store.value(forKey: $0) != nil }
            if !remaining.isEmpty { throw DeleteError.remaining }
            return 0
        }
    }
    public enum DeleteError: Error, Equatable { case remaining }
}
