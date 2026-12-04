import Foundation

// Polyscias full-native Gate1 (2026-11-25): one-way forward migration from the shipped Build99 Web storage to the native store.
//
// PO Decision SCORE-POLYSCIAS-FULL-IOS-NATIVE-FORWARD-MIGRATION-PO-DECISION-20261123-01: the old app no longer has to open the
// new app's data, but an ordinary update of the same app must carry every Build99 document forward safely.
//
// Order (nothing is ever deleted from, or written to, the legacy Web store):
//   1. read every legacy key/value raw (no Web app code runs; the reader only enumerates localStorage)
//   2. check the reader's own per-value checksums (catches a lossy transport, e.g. a lone surrogate turned into U+FFFD)
//   3. write the raw snapshot file, read it back, compare every value and the digest
//   4. read the legacy store again and require the same digest (the copy is of a stable store)
//   5. import into the native store, read every document back, require the exact same key set and values
//   6. write the commit marker LAST
// Any failure before 6 returns .failed and leaves the legacy store untouched; the next launch or an explicit retry starts again
// from 1. After 6 the legacy store is never read again, so a value the user later changes natively can never be rolled back
// to an old Web value.

public struct PolysciasLegacyValueCheck: Equatable, Codable {
    /// Length in UTF-16 code units, as JavaScript counts it.
    public var utf16Length: Int
    /// FNV-1a 32-bit over the UTF-16 code units (JavaScript Math.imul form).
    public var fnv1a: UInt32
    public init(utf16Length: Int, fnv1a: UInt32) { self.utf16Length = utf16Length; self.fnv1a = fnv1a }

    public static func of(_ string: String) -> PolysciasLegacyValueCheck {
        var hash: UInt32 = 0x811c9dc5
        var count = 0
        for unit in string.utf16 {
            hash ^= UInt32(unit)
            hash = hash &* 0x01000193
            count += 1
        }
        return PolysciasLegacyValueCheck(utf16Length: count, fnv1a: hash)
    }
}

/// One raw read of the legacy store.
public struct PolysciasLegacyRead: Equatable {
    public var origin: String
    public var entries: [String: String]
    /// localStorage.length as the page saw it.
    public var reportedCount: Int
    /// Per-key checks computed by the reader page on the original JavaScript strings.
    public var sourceChecks: [String: PolysciasLegacyValueCheck]
    /// Whether WebKit reports a localStorage record for the app's origin (WKWebsiteDataStore.fetchDataRecords). nil = unknown.
    public var legacyRecordPresent: Bool?

    public init(origin: String, entries: [String: String], reportedCount: Int, sourceChecks: [String: PolysciasLegacyValueCheck], legacyRecordPresent: Bool?) {
        self.origin = origin; self.entries = entries; self.reportedCount = reportedCount
        self.sourceChecks = sourceChecks; self.legacyRecordPresent = legacyRecordPresent
    }
}

public protocol PolysciasLegacyStoreReader {
    func read() async throws -> PolysciasLegacyRead
}

/// Whether old Web data exists, observed BEFORE the migration reader ever opens its page (r2, after Codex's review: the reader's
/// own page may itself leave an empty WebKit record or file, so presence seen after a read is not evidence of old data).
public struct PolysciasLegacyPresence: Codable, Equatable {
    /// WebKit's localStorage file for capacitor://localhost exists in the app container (nil = could not be checked).
    public var files: Bool?
    /// WKWebsiteDataStore lists a localStorage record (nil = could not be checked). Observed to stay empty for capacitor:// origins.
    public var records: Bool?
    public init(files: Bool?, records: Bool?) { self.files = files; self.records = records }
    var present: Bool? {
        if files == true || records == true { return true }
        if files == false && records != true { return false }
        return nil
    }
}

public enum PolysciasMigrationFailure: Equatable {
    case legacyReadFailed(String)
    case originMismatch(String)
    case transportMismatch(key: String)
    case countMismatch(reported: Int, received: Int)
    /// WebKit says the origin has localStorage, but the read returned nothing: never treated as a fresh install.
    case legacyRecordPresentButEmpty
    /// Nothing was read and WebKit could not say whether old data exists: never treated as a fresh install.
    case legacyPresenceUnknown
    case snapshotVerifyFailed
    case legacyChangedDuringMigration
    case storeVerifyFailed(String)
    case deviceStorageFull
    case writeFailed(String)
    case markerCorrupt
}

public enum PolysciasMigrationOutcome: Equatable {
    case migrated(count: Int, digest: String)
    /// No legacy data exists (WebKit reports no localStorage record and the read returned nothing).
    case freshInstall
    case alreadyCommitted(digest: String)
    case failed(PolysciasMigrationFailure)
}

public final class PolysciasLegacyMigration {
    public static let expectedOrigin = "capacitor://localhost"
    public static let snapshotFormat = "polyscias.legacy-web-localstorage"

    public let root: URL
    public let store: PolysciasNativeStore
    private let io: PolysciasFileIO
    private let now: () -> Date

    public init(root: URL, io: PolysciasFileIO = PolysciasDiskIO(), now: @escaping () -> Date = Date.init) {
        self.root = root
        self.io = io
        self.now = now
        self.store = PolysciasNativeStore(root: root.appendingPathComponent("store", isDirectory: true), io: io)
    }

    var legacyDirectory: URL { root.appendingPathComponent("legacy", isDirectory: true) }
    var snapshotURL: URL { legacyDirectory.appendingPathComponent("web-localstorage-v1.json") }
    var migrationDirectory: URL { root.appendingPathComponent("migration", isDirectory: true) }
    var markerURL: URL { migrationDirectory.appendingPathComponent("state.json") }
    var presenceURL: URL { migrationDirectory.appendingPathComponent("legacy-presence-first-observation.json") }

    struct PresenceObservation: Codable, Equatable { var presence: PolysciasLegacyPresence; var observedAt: String }

    /// The first observation, made and durably recorded before the first read. Later launches reuse it.
    private func firstPresence(_ probe: (() async -> PolysciasLegacyPresence)?) async throws -> PolysciasLegacyPresence? {
        guard let probe else { return nil }
        if let data = try io.read(presenceURL) {
            guard let saved = try? JSONDecoder().decode(PresenceObservation.self, from: data) else { throw PolysciasStoreError.corrupt("presence observation") }
            return saved.presence
        }
        let observation = PresenceObservation(presence: await probe(), observedAt: iso(now()))
        try io.createDirectory(migrationDirectory)
        try io.writeAtomic(try JSONEncoder().encode(observation), to: presenceURL)
        guard let back = try io.read(presenceURL), (try? JSONDecoder().decode(PresenceObservation.self, from: back)) == observation else {
            throw PolysciasStoreError.readBackMismatch("presence observation")
        }
        return observation.presence
    }

    public struct Snapshot: Codable, Equatable {
        public var format: String
        public var version: Int
        public var origin: String
        public var capturedAt: String
        public var count: Int
        public var digest: String
        public var entries: [String: String]
    }

    public struct Marker: Codable, Equatable {
        public enum Phase: String, Codable { case snapshotVerified, imported, committed }
        public var phase: Phase
        public var digest: String
        public var count: Int
        public var freshInstall: Bool
        public var updatedAt: String
    }

    /// The committed marker, if the migration has finished. A marker that exists but cannot be read is an error, never "not migrated".
    public func committedMarker() throws -> Marker? {
        guard let data = try io.read(markerURL) else { return nil }
        guard let marker = try? JSONDecoder().decode(Marker.self, from: data) else { throw PolysciasStoreError.corrupt("migration marker") }
        return marker.phase == .committed ? marker : nil
    }

    public var isCommitted: Bool { (try? committedMarker()) != nil }

    private func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func map(_ error: Error) -> PolysciasMigrationFailure {
        if let storeError = error as? PolysciasStoreError {
            switch storeError {
            case .deviceStorageFull: return .deviceStorageFull
            case .readBackMismatch(let key): return .storeVerifyFailed(key)
            case .corrupt(let what): return .storeVerifyFailed(what)
            case .writeFailed(let code): return .writeFailed("write \(code)")
            case .readFailed(let code): return .writeFailed("read \(code)")
            }
        }
        return .writeFailed(String(describing: error))
    }

    private func writeMarker(_ phase: Marker.Phase, digest: String, count: Int, freshInstall: Bool) throws {
        try io.createDirectory(migrationDirectory)
        let marker = Marker(phase: phase, digest: digest, count: count, freshInstall: freshInstall, updatedAt: iso(now()))
        let data = try JSONEncoder().encode(marker)
        try io.writeAtomic(data, to: markerURL)
        guard let back = try io.read(markerURL), (try? JSONDecoder().decode(Marker.self, from: back)) == marker else {
            throw PolysciasStoreError.readBackMismatch("migration marker")
        }
    }

    /// Validates one read before anything is written.
    private func validate(_ read: PolysciasLegacyRead) -> PolysciasMigrationFailure? {
        if read.origin != Self.expectedOrigin { return .originMismatch(read.origin) }
        if read.reportedCount != read.entries.count { return .countMismatch(reported: read.reportedCount, received: read.entries.count) }
        for (key, value) in read.entries {
            guard let source = read.sourceChecks[key], source == PolysciasLegacyValueCheck.of(value) else { return .transportMismatch(key: key) }
        }
        if read.sourceChecks.count != read.entries.count { return .transportMismatch(key: "(check count)") }
        return nil
    }

    /// - Parameter presenceProbe: observes whether old Web data exists without opening the reader's page. Its first result is
    ///   recorded (verified) before the first read and reused on every later launch. Without a probe, the reader's own
    ///   `legacyRecordPresent` is used (tests).
    public func run(reader: PolysciasLegacyStoreReader, presenceProbe: (() async -> PolysciasLegacyPresence)? = nil) async -> PolysciasMigrationOutcome {
        // 0. Already finished: never read the legacy store again.
        do {
            if let marker = try committedMarker() { return .alreadyCommitted(digest: marker.digest) }
        } catch {
            return .failed(.markerCorrupt)
        }
        // 0b. Presence of old data, observed and recorded before the reader runs. If it cannot be recorded, nothing is read.
        let observed: PolysciasLegacyPresence?
        do { observed = try await firstPresence(presenceProbe) } catch { return .failed(Self.map(error)) }

        // 1-2. First raw read and its checks. No file is written if this fails.
        let first: PolysciasLegacyRead
        do { first = try await reader.read() } catch { return .failed(.legacyReadFailed(String(describing: error))) }
        if let failure = validate(first) { return .failed(failure) }

        if first.entries.isEmpty {
            switch observed.map({ $0.present }) ?? first.legacyRecordPresent {
            case .some(false):
                do {
                    try writeSnapshot(entries: [:], origin: first.origin)
                    try store.removeAllDocuments()
                    try writeMarker(.committed, digest: PolysciasDigest.entriesDigest([:]), count: 0, freshInstall: true)
                    return .freshInstall
                } catch { return .failed(Self.map(error)) }
            case .some(true): return .failed(.legacyRecordPresentButEmpty)
            case .none: return .failed(.legacyPresenceUnknown)
            }
        }

        let digest = PolysciasDigest.entriesDigest(first.entries)
        do {
            // 3. Raw snapshot, verified by reading it back.
            try writeSnapshot(entries: first.entries, origin: first.origin)
            guard let data = try io.read(snapshotURL), let back = try? JSONDecoder().decode(Snapshot.self, from: data),
                  back.entries == first.entries, back.digest == digest, PolysciasDigest.entriesDigest(back.entries) == digest else {
                return .failed(.snapshotVerifyFailed)
            }
        } catch { return .failed(Self.map(error)) }

        // 4. The legacy store must not have changed while it was copied.
        let second: PolysciasLegacyRead
        do { second = try await reader.read() } catch { return .failed(.legacyReadFailed(String(describing: error))) }
        if let failure = validate(second) { return .failed(failure) }
        guard PolysciasDigest.entriesDigest(second.entries) == digest else { return .failed(.legacyChangedDuringMigration) }

        do {
            try writeMarker(.snapshotVerified, digest: digest, count: first.entries.count, freshInstall: false)
            // 5. Import. Documents left by an earlier, uncommitted attempt are cleared first (nothing is ever written natively
            //    before the commit marker, so these can only be copies of legacy values).
            try store.removeAllDocuments()
            for key in first.entries.keys.sorted() { try store.rawSetValue(first.entries[key]!, forKey: key) }
            let imported = try store.allEntries()
            guard imported == first.entries else {
                let differing = Set(imported.keys).symmetricDifference(first.entries.keys).sorted().first
                    ?? first.entries.keys.sorted().first(where: { imported[$0] != first.entries[$0] }) ?? "?"
                return .failed(.storeVerifyFailed(differing))
            }
            try writeMarker(.imported, digest: digest, count: first.entries.count, freshInstall: false)
            // 6. Commit marker last.
            try writeMarker(.committed, digest: digest, count: first.entries.count, freshInstall: false)
        } catch { return .failed(Self.map(error)) }
        return .migrated(count: first.entries.count, digest: digest)
    }

    private func writeSnapshot(entries: [String: String], origin: String) throws {
        try io.createDirectory(legacyDirectory)
        let snapshot = Snapshot(format: Self.snapshotFormat, version: 1, origin: origin, capturedAt: iso(now()),
                                count: entries.count, digest: PolysciasDigest.entriesDigest(entries), entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try io.writeAtomic(try encoder.encode(snapshot), to: snapshotURL)
    }
}
