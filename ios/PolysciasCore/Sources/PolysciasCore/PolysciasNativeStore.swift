import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

// Polyscias full-native Gate1 (2026-11-25): the app's own durable store.
//
// The shipped CueScore Build99 kept everything in WKWebView localStorage (a ~5 MB per-origin Web quota). The native app keeps
// the same logical documents (same keys, same JSON text) as files it owns, so ported Swift rules read exactly the shapes the
// Web engine wrote, and a long match is limited by the device's free space instead of the Web quota.
//
// File writes are: temp file -> flush to disk -> atomic rename. Document writes add generations on top (see PolysciasNativeStore):
// the value in use is never overwritten, a new generation becomes current only after it was read back and compared, and a
// failed write throws while the previous verified value stays current. Nothing here deletes data the caller did not ask to delete.

/// Storage failures, kept apart so a full device is never reported as a Web quota problem (and vice versa).
public enum PolysciasStoreError: Error, Equatable {
    /// The device has no free space (POSIX ENOSPC / Cocoa NSFileWriteOutOfSpaceError). Not a Web quota.
    case deviceStorageFull
    case writeFailed(code: Int)
    case readFailed(code: Int)
    /// The bytes read back after a write differ from what was written.
    case readBackMismatch(String)
    /// A stored file exists but cannot be decoded. The file is left in place.
    case corrupt(String)
}

/// File access used by the store and the migration. Replaceable so tests can inject failures (full disk, failed rename,
/// changed bytes on read back, a crash after N writes).
public protocol PolysciasFileIO {
    /// Returns nil when the file does not exist.
    func read(_ url: URL) throws -> Data?
    /// Replaces the file atomically: either the old bytes or the new bytes are on disk, never a mix.
    func writeAtomic(_ data: Data, to url: URL) throws
    func createDirectory(_ url: URL) throws
    func contents(of directory: URL) throws -> [URL]
    /// Removes a file the store owns (never used on the legacy Web store).
    func removeIfExists(_ url: URL) throws
}

public struct PolysciasDiskIO: PolysciasFileIO {
    public init() {}

    public func read(_ url: URL) throws -> Data? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        do { return try Data(contentsOf: url) } catch { throw PolysciasDiskIO.classify(error, reading: true) }
    }

    public func writeAtomic(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        let temp = directory.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        do {
            guard FileManager.default.createFile(atPath: temp.path, contents: nil) else {
                throw PolysciasStoreError.writeFailed(code: Int(errno))
            }
            let handle = try FileHandle(forWritingTo: temp)
            do {
                try handle.write(contentsOf: data)
                try handle.synchronize()
                try handle.close()
            } catch {
                try? handle.close()
                throw error
            }
            // rename(2) replaces the destination atomically on the same volume.
            if rename(temp.path, url.path) != 0 {
                let code = errno
                throw code == ENOSPC ? PolysciasStoreError.deviceStorageFull : PolysciasStoreError.writeFailed(code: Int(code))
            }
        } catch let error as PolysciasStoreError {
            try? FileManager.default.removeItem(at: temp)
            throw error
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw PolysciasDiskIO.classify(error, reading: false)
        }
    }

    public func createDirectory(_ url: URL) throws {
        do { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
        catch { throw PolysciasDiskIO.classify(error, reading: false) }
    }

    public func contents(of directory: URL) throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        do { return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) }
        catch { throw PolysciasDiskIO.classify(error, reading: true) }
    }

    public func removeIfExists(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        do { try FileManager.default.removeItem(at: url) } catch { throw PolysciasDiskIO.classify(error, reading: false) }
    }

    static func classify(_ error: Error, reading: Bool) -> PolysciasStoreError {
        if let storeError = error as? PolysciasStoreError { return storeError }
        let ns = error as NSError
        if ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError { return .deviceStorageFull }
        if ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC) { return .deviceStorageFull }
        if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? NSError,
           underlying.domain == NSPOSIXErrorDomain, underlying.code == Int(ENOSPC) { return .deviceStorageFull }
        return reading ? .readFailed(code: ns.code) : .writeFailed(code: ns.code)
    }
}

public enum PolysciasDigest {
    /// SHA-256 as lowercase hex.
    public static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Digest of a key/value set, independent of order and unambiguous (each part is length-prefixed in UTF-8 bytes).
    public static func entriesDigest(_ entries: [String: String]) -> String {
        var data = Data()
        for key in entries.keys.sorted() {
            let k = Data(key.utf8), v = Data(entries[key]!.utf8)
            data.append(contentsOf: Array("\(k.count):".utf8)); data.append(k)
            data.append(contentsOf: Array("\(v.count):".utf8)); data.append(v)
        }
        return sha256Hex(data)
    }
}

/// Key/value documents. Keys and values are the same strings the Web engine used.
///
/// Generations (r2, after Codex's early review 2026-11-25): a write never touches the bytes that are currently in use.
///   1. the new value is written as a NEW generation file `d-<key hash>.g<N+1>.json` (self-checking: it carries the value's SHA-256)
///   2. that file is read back and compared; on any failure the call throws, the pointer still names generation N, and the
///      previous verified value stays readable (also after a restart)
///   3. only then the pointer `d-<key hash>.current.json` is replaced atomically, and read back
///   4. generations older than N are removed; generation N is kept as the previous copy
/// A pointer that cannot be read falls back to the newest self-checking generation file (reported by `lastRecovery`).
public final class PolysciasNativeStore {
    public let root: URL
    private let io: PolysciasFileIO
    private var documents: URL { root.appendingPathComponent("documents", isDirectory: true) }
    /// Set when a read had to fall back from a damaged pointer to the newest valid generation.
    public private(set) var lastRecovery: String?

    public init(root: URL, io: PolysciasFileIO = PolysciasDiskIO()) {
        self.root = root
        self.io = io
    }

    private struct Generation: Codable, Equatable { let key: String; let value: String; let sha256: String }
    private struct Pointer: Codable, Equatable { let key: String; let generation: Int; let sha256: String; let deleted: Bool }

    private func base(_ key: String) -> String { "d-\(PolysciasDigest.sha256Hex(Data(key.utf8)))" }
    private func pointerURL(_ key: String) -> URL { documents.appendingPathComponent("\(base(key)).current.json") }
    private func generationURL(_ key: String, _ generation: Int) -> URL { documents.appendingPathComponent("\(base(key)).g\(generation).json") }

    private func decodeGeneration(_ data: Data?, key: String) -> Generation? {
        guard let data, let generation = try? JSONDecoder().decode(Generation.self, from: data), generation.key == key,
              generation.sha256 == PolysciasDigest.sha256Hex(Data(generation.value.utf8)) else { return nil }
        return generation
    }

    private func readPointer(_ key: String) throws -> Pointer? {
        guard let data = try io.read(pointerURL(key)) else { return nil }
        guard let pointer = try? JSONDecoder().decode(Pointer.self, from: data), pointer.key == key else {
            throw PolysciasStoreError.corrupt("pointer \(key)")
        }
        return pointer
    }

    /// The pointer as far as it can be known: `.missing` = the key was never stored; `.damaged` = a pointer file exists but cannot be
    /// decoded. Any read failure is rethrown (r3, after Codex's delete probe: a failed read is never treated as "no value").
    private enum PointerState { case missing, damaged, present(Pointer) }
    private func pointerState(_ key: String) throws -> PointerState {
        do {
            guard let pointer = try readPointer(key) else { return .missing }
            return .present(pointer)
        } catch PolysciasStoreError.corrupt(_) {
            return .damaged
        }
    }

    /// Generation numbers present on disk for a key.
    private func generations(_ key: String) throws -> [Int] {
        let prefix = "\(base(key)).g"
        return try io.contents(of: documents).compactMap { url -> Int? in
            let name = url.lastPathComponent
            guard name.hasPrefix(prefix), name.hasSuffix(".json") else { return nil }
            return Int(name.dropFirst(prefix.count).dropLast(".json".count))
        }.sorted()
    }

    // MARK: Build99 demo data namespace (demo-data.js resolveKey / resolveSettingKey)
    // When "cuescore-demo.mode.v1" is "demo", Build99 reads and writes the four data keys under "cuescore-demo.*" and the settings / in-progress
    // keys under "cuescore-demo.settings.<key>"; the user's normal data stays untouched under the normal keys. value / setValue / removeValue
    // apply the same mapping; the raw* variants (migration, whole-store listing) use the exact key.
    public static let demoModeKey = "cuescore-demo.mode.v1"
    public static let demoDataKeys: [String: String] = [
        "rotationScoreboard.players.v1": "cuescore-demo.players.v1", "rotationScoreboard.matchRecords.v1": "cuescore-demo.matchRecords.v1",
        "rotationScoreboard.matchCategories.v1": "cuescore-demo.matchCategories.v1", "rotationScoreboard.matchSeasons.v1": "cuescore-demo.matchSeasons.v1"]
    public static let demoSettingKeys: Set<String> = [
        "cueScore.selectedDiscipline.v1", "cueScore.homeRules.v2", "cueScore.jpa9.skillLevels.v1", "cueScore.nineBall.settings.v1", "cueScore.tenBall.settings.v1",
        "cueScore.straightPool.settings.v1", "cueScore.threeCushion.settings.v1", "cueScore.breakRuleDefault.v3", "cueScore.inProgressMatch.v1"]
    private var demoModeCache: Bool?

    /// `CueScoreDemoData.isDemo()`. A missing marker (or any value other than "demo") is normal mode. A marker that cannot be read throws and
    /// is not cached, so a later call reads it again (Codex Continue Review05: a swallowed read error must never select the normal namespace).
    public func isDemoMode() throws -> Bool {
        if let cached = demoModeCache { return cached }
        let demo = try rawValue(forKey: Self.demoModeKey) == "demo"
        demoModeCache = demo
        return demo
    }

    /// The key Build99 would use for `key` in the current data mode. Only the namespaced keys consult the mode, so every other key keeps
    /// working when the marker is unreadable; for a namespaced key the read error propagates (no read, write or delete of either namespace).
    public func resolvedKey(_ key: String) throws -> String {
        let demoData = Self.demoDataKeys[key], demoSetting = Self.demoSettingKeys.contains(key)
        guard key != Self.demoModeKey, demoData != nil || demoSetting else { return key }
        guard try isDemoMode() else { return key }
        return demoData ?? ("cuescore-demo.settings." + key)
    }

    /// The destructive backup prefix (`cuescore-demo.beforeDelete` in demo mode, index.html 9674); throws when the mode cannot be read.
    public func beforeDeletePrefix() throws -> String { try isDemoMode() ? "cuescore-demo.beforeDelete" : "rotationScoreboard.beforeDelete" }

    public func value(forKey key: String) throws -> String? { try rawValue(forKey: try resolvedKey(key)) }
    public func setValue(_ value: String, forKey key: String) throws {
        if key == Self.demoModeKey { demoModeCache = nil }
        try rawSetValue(value, forKey: try resolvedKey(key))
        if key == Self.demoModeKey { demoModeCache = nil }
    }
    public func removeValue(forKey key: String) throws {
        if key == Self.demoModeKey { demoModeCache = nil }
        try rawRemoveValue(forKey: try resolvedKey(key))
        if key == Self.demoModeKey { demoModeCache = nil }
    }

    public func rawValue(forKey key: String) throws -> String? {
        if let entry = try pendingEntry(key) {
            if entry.deleted { return nil }
            guard let generation = decodeGeneration(try io.read(generationURL(key, entry.generation)), key: key), generation.sha256 == entry.sha256 else {
                throw PolysciasStoreError.corrupt("journal \(key)")
            }
            return generation.value
        }
        do {
            guard let pointer = try readPointer(key) else { return nil }
            if pointer.deleted { return nil }
            guard let generation = decodeGeneration(try io.read(generationURL(key, pointer.generation)), key: key),
                  generation.sha256 == pointer.sha256 else { throw PolysciasStoreError.corrupt(key) }
            return generation.value
        } catch PolysciasStoreError.corrupt(let what) {
            // Damaged pointer or current generation: fall back to the newest generation that checks itself.
            for number in try generations(key).reversed() {
                if let generation = decodeGeneration(try io.read(generationURL(key, number)), key: key) {
                    lastRecovery = "\(key): recovered generation \(number) after \(what)"
                    return generation.value
                }
            }
            throw PolysciasStoreError.corrupt(key)
        }
    }

    /// Writes one value as a new generation and switches to it only after it is verified. Throws on any failure; the previous
    /// verified value stays the current one.
    public func rawSetValue(_ value: String, forKey key: String) throws {
        if key == Self.demoModeKey { demoModeCache = nil }
        if try pendingEntry(key) != nil { try applyJournal() }   // a committed transaction is finished before the key is written again
        try io.createDirectory(documents)
        // r3: read failures propagate. A guessed generation number could otherwise overwrite the generation in use.
        var currentPointer: Pointer?
        if case .present(let pointer) = try pointerState(key) { currentPointer = pointer }
        let next = max(currentPointer?.generation ?? 0, try generations(key).last ?? 0) + 1
        let generation = Generation(key: key, value: value, sha256: PolysciasDigest.sha256Hex(Data(value.utf8)))
        let url = generationURL(key, next)
        try io.writeAtomic(try JSONEncoder().encode(generation), to: url)
        guard decodeGeneration(try io.read(url), key: key) == generation else {
            try? io.removeIfExists(url) // unreferenced; the pointer still names the previous generation
            throw PolysciasStoreError.readBackMismatch(key)
        }
        try commitPointer(Pointer(key: key, generation: next, sha256: generation.sha256, deleted: false))
        // Pruning older copies is best effort: a failure only leaves extra files, never removes the current or previous value.
        try? pruneGenerations(key, keepFrom: (currentPointer?.deleted == false ? currentPointer?.generation : nil) ?? next)
    }

    /// Marks the key as deleted by switching the pointer (the last value's file is kept until a later write prunes it).
    /// Throws when the current state cannot be read or the switch cannot be confirmed; returns normally only when the key is
    /// confirmed absent afterwards (r3, after Codex's delete probe).
    public func rawRemoveValue(forKey key: String) throws {
        if key == Self.demoModeKey { demoModeCache = nil }
        if try pendingEntry(key) != nil { try applyJournal() }
        switch try pointerState(key) {
        case .missing:
            return // never stored (an unreferenced generation is not a value)
        case .present(let pointer) where pointer.deleted:
            return
        case .present(let pointer):
            try commitPointer(Pointer(key: key, generation: pointer.generation, sha256: pointer.sha256, deleted: true))
        case .damaged:
            // value(forKey:) would fall back to a generation, so the key is live: replace the damaged pointer by a tombstone.
            let last = try generations(key).last ?? 0
            try commitPointer(Pointer(key: key, generation: last, sha256: "", deleted: true))
        }
        guard try value(forKey: key) == nil else { throw PolysciasStoreError.readBackMismatch("remove \(key)") }
    }

    private func commitPointer(_ pointer: Pointer) throws {
        let url = pointerURL(pointer.key)
        try io.writeAtomic(try JSONEncoder().encode(pointer), to: url)
        guard let back = try io.read(url), (try? JSONDecoder().decode(Pointer.self, from: back)) == pointer else {
            throw PolysciasStoreError.readBackMismatch("pointer \(pointer.key)")
        }
    }

    private func pruneGenerations(_ key: String, keepFrom: Int) throws {
        for number in try generations(key) where number < keepFrom { try io.removeIfExists(generationURL(key, number)) }
    }

    /// All keys with a live (not deleted) value. A damaged pointer is reported, not skipped.
    public func allKeys() throws -> [String] {
        var keys: [String] = []
        let files = try io.contents(of: documents)
        for url in files where url.lastPathComponent.hasSuffix(".current.json") {
            if let data = try io.read(url), let pointer = try? JSONDecoder().decode(Pointer.self, from: data) {
                if !pointer.deleted { keys.append(pointer.key) }
                continue
            }
            // Damaged pointer: name the key from its newest self-checking generation, or report it.
            let prefix = String(url.lastPathComponent.dropLast(".current.json".count)) + ".g"
            let number: (URL) -> Int = { Int($0.lastPathComponent.dropFirst(prefix.count).dropLast(".json".count)) ?? -1 }
            let candidates = files.filter { $0.lastPathComponent.hasPrefix(prefix) }.sorted { number($0) > number($1) }
            var recovered: String?
            for candidate in candidates {
                // Read failures propagate; only undecodable bytes move on to the next (older) generation.
                if let data = try io.read(candidate), let generation = try? JSONDecoder().decode(Generation.self, from: data) { recovered = generation.key; break }
            }
            guard let key = recovered else { throw PolysciasStoreError.corrupt(url.lastPathComponent) }
            keys.append(key)
        }
        var set = Set(keys)
        for entry in try loadJournal()?.entries ?? [] { if entry.deleted { set.remove(entry.key) } else { set.insert(entry.key) } }
        return set.sorted()
    }

    public func allEntries() throws -> [String: String] {
        var entries: [String: String] = [:]
        for key in try allKeys() { entries[key] = try rawValue(forKey: key) }
        return entries
    }

    /// Clears documents of an import that was never committed (only the migration calls this, and only before its commit marker).
    func removeAllDocuments() throws {
        for url in try io.contents(of: documents) { try io.removeIfExists(url) }
        journalCache = .some(nil)
    }

    // MARK: Multi-key transaction (Gate3 G3C, Codex Continue Review08)
    // setValues writes every new generation first (a failure removes them: nothing changed), then ONE journal file naming them. The journal is
    // the commit point: while it exists, reads of its keys use it, so the keys are either all old (journal never written) or all new (journal
    // written), also after a cold start and while the disk stays full. The pointers are then switched and the journal removed; a write of a
    // journaled key first finishes that step (and fails while it cannot).

    private struct Journal: Codable, Equatable {
        struct Entry: Codable, Equatable { let key: String; let generation: Int; let sha256: String; let deleted: Bool }
        let entries: [Entry]
    }
    private var journalURL: URL { documents.appendingPathComponent("transaction-journal.json") }
    private var journalCache: Journal??

    private func loadJournal() throws -> Journal? {
        if let cached = journalCache { return cached }
        guard let data = try io.read(journalURL) else { journalCache = .some(nil); return nil }
        // A journal is verified when it is written; one that no longer decodes was damaged afterwards: the pointers stay the truth.
        guard let journal = try? JSONDecoder().decode(Journal.self, from: data) else {
            lastRecovery = "transaction journal undecodable: ignored"
            journalCache = .some(nil)
            return nil
        }
        journalCache = .some(journal)
        return journal
    }
    private func pendingEntry(_ key: String) throws -> Journal.Entry? { try loadJournal()?.entries.last { $0.key == key } }

    /// Switches the pointers of a committed journal and removes it. Throws (journal kept, reads still consistent) when a write fails.
    private func applyJournal() throws {
        guard let journal = try loadJournal() else { return }
        for entry in journal.entries { try commitPointer(Pointer(key: entry.key, generation: entry.generation, sha256: entry.sha256, deleted: entry.deleted)) }
        try io.removeIfExists(journalURL)
        journalCache = .some(nil)
    }

    /// Several keys as one unit (data-mode keys resolved as value / setValue do; nil = remove). Throws only when nothing changed.
    public func setValues(_ entries: [(key: String, value: String?)]) throws {
        try applyJournal()
        try io.createDirectory(documents)
        var written: [URL] = []
        var journalEntries: [Journal.Entry] = []
        func discard() { for url in written { try? io.removeIfExists(url) } }
        do {
            for (rawKey, value) in entries {
                let key = try resolvedKey(rawKey)
                if rawKey == Self.demoModeKey { demoModeCache = nil }
                let state = try pointerState(key)
                if let value {
                    var current = 0
                    if case .present(let pointer) = state { current = pointer.generation }
                    let next = max(current, try generations(key).last ?? 0, journalEntries.filter { $0.key == key }.map(\.generation).max() ?? 0) + 1
                    let generation = Generation(key: key, value: value, sha256: PolysciasDigest.sha256Hex(Data(value.utf8)))
                    let url = generationURL(key, next)
                    try io.writeAtomic(try JSONEncoder().encode(generation), to: url)
                    written.append(url)
                    guard decodeGeneration(try io.read(url), key: key) == generation else { throw PolysciasStoreError.readBackMismatch(key) }
                    journalEntries.append(.init(key: key, generation: next, sha256: generation.sha256, deleted: false))
                } else {
                    switch state {
                    case .missing: continue
                    case .present(let pointer):
                        if pointer.deleted { continue }
                        journalEntries.append(.init(key: key, generation: pointer.generation, sha256: pointer.sha256, deleted: true))
                    case .damaged:
                        let last = try generations(key).last ?? 0
                        journalEntries.append(.init(key: key, generation: last, sha256: "", deleted: true))
                    }
                }
            }
            let journal = Journal(entries: journalEntries)
            try io.writeAtomic(try JSONEncoder().encode(journal), to: journalURL)
            let back: Data?
            do { back = try io.read(journalURL) } catch {
                // Cannot confirm the journal: remove it; only when it is gone are its generations discarded (else they stay resolvable).
                if (try? io.removeIfExists(journalURL)) != nil { journalCache = nil; discard() } else { journalCache = nil }
                throw error
            }
            guard let back, (try? JSONDecoder().decode(Journal.self, from: back)) == journal else {
                if (try? io.removeIfExists(journalURL)) != nil { journalCache = nil; discard() } else { journalCache = nil }
                throw PolysciasStoreError.readBackMismatch("transaction journal")
            }
            journalCache = .some(journal)
        } catch let error as PolysciasStoreError where error == .readBackMismatch("transaction journal") {
            throw error
        } catch {
            journalCache = nil
            // Discard the new generations only when no journal can name them (absent for sure); a read failure keeps them.
            var journalAbsent = false
            do { journalAbsent = try io.read(journalURL) == nil } catch { journalAbsent = false }
            if journalAbsent { discard() }
            throw error
        }
        try? applyJournal()   // committed; a failure here leaves the journal for later (reads stay consistent)
    }
}
