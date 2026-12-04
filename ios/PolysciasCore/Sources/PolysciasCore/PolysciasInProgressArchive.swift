import Foundation

// Polyscias full-native Gate2 (2026-11-25): the native format of the single in-progress match.
//
// Build99 saved {schemaVersion:1, state, undoHistory:<up to 50 full snapshots>} in localStorage; every snapshot repeats the
// growing event arrays, so a long match could not keep its Undo states inside the ~5M-char Web quota (Rotation 304: 50 states =
// 15.9M chars). The PO removed new->old compatibility (Decision 20261123-01), so the native app keeps its own format:
//   - the current state in full;
//   - each Undo state as the difference from the next newer state (the newest Undo state is compared with the current state):
//     the four append-only arrays as "same first N elements + the rest", every other field only when it changed.
// Decoding rebuilds every Undo state exactly (tested for equality on engine-generated chains, including Undo branches).
// Up to 300 Undo states are kept, as in the Web engine's memory. Build99 schema-1 saves are read once (forward migration).

public enum PolysciasInProgressArchive {
    public static let format = "polyscias.native.in-progress"
    public static let version = 2
    public static let undoLimit = 300
    static let appendOnlyArrays: Set<String> = ["rows", "analysisEventsV60", "commonEventsV7", "commonEventJournalV72"]

    public struct Payload: Equatable {
        public var savedAt: String
        public var state: [String: PolysciasJSONValue]
        /// Oldest first, at most `undoLimit`.
        public var undoHistory: [[String: PolysciasJSONValue]]
        public init(savedAt: String, state: [String: PolysciasJSONValue], undoHistory: [[String: PolysciasJSONValue]]) {
            self.savedAt = savedAt; self.state = state; self.undoHistory = Array(undoHistory.suffix(PolysciasInProgressArchive.undoLimit))
        }
        public var sessionId: String? { if case .string(let id)? = state["currentGameSessionIdV104"] { return id }; return nil }
        public var discipline: String? { if case .string(let d)? = state["activeGameTypeV1"] { return d }; return nil }
    }

    public enum ArchiveError: Error, Equatable {
        case malformed(String)
        case unsupportedFormat
        case undoDecodeMismatch(Int)
    }

    // MARK: Encoding

    private struct Field: Codable, Equatable {
        /// Full value, wrapped in a one-element array so a JSON null value stays distinct from "no full value".
        var v: [PolysciasJSONValue]?
        /// For an append-only array: number of leading elements equal to the newer state's array, and the elements after them.
        var p: Int?
        var t: [PolysciasJSONValue]?
    }
    private struct UndoEntry: Codable, Equatable {
        /// Every key of the state (so a field absent in the newer state is not lost and a field absent here is not invented).
        var keys: [String]
        var changed: [String: Field]
    }
    private struct Document: Codable {
        var format: String
        var version: Int
        var savedAt: String
        var state: [String: PolysciasJSONValue]
        /// Oldest first.
        var undo: [UndoEntry]
    }

    private static func entry(for older: [String: PolysciasJSONValue], newer: [String: PolysciasJSONValue]) -> UndoEntry {
        var changed: [String: Field] = [:]
        for (key, value) in older {
            if newer[key] == value { continue }
            if appendOnlyArrays.contains(key), case .array(let items) = value, case .array(let newerItems)? = newer[key] {
                var same = 0
                while same < items.count, same < newerItems.count, items[same] == newerItems[same] { same += 1 }
                changed[key] = Field(v: nil, p: same, t: Array(items[same...]))
            } else {
                changed[key] = Field(v: [value], p: nil, t: nil)
            }
        }
        return UndoEntry(keys: older.keys.sorted(), changed: changed)
    }

    private static func rebuild(_ entry: UndoEntry, newer: [String: PolysciasJSONValue]) throws -> [String: PolysciasJSONValue] {
        // r2 (Codex Gate2 review): every malformed input is rejected as an error, never trapped (negative / too-large prefix,
        // a field that is neither a value nor a prefix, a changed field that is not one of the state's keys, duplicate keys).
        guard Set(entry.keys).count == entry.keys.count, Set(entry.changed.keys).isSubset(of: entry.keys) else {
            throw ArchiveError.malformed("keys")
        }
        var state: [String: PolysciasJSONValue] = [:]
        for key in entry.keys {
            if let field = entry.changed[key] {
                if let wrapped = field.v {
                    guard wrapped.count == 1 else { throw ArchiveError.malformed("value \(key)") }
                    state[key] = wrapped[0]; continue
                }
                guard let same = field.p, same >= 0, let tail = field.t, case .array(let newerItems)? = newer[key], same <= newerItems.count, field.v == nil else {
                    throw ArchiveError.malformed("field \(key)")
                }
                state[key] = .array(Array(newerItems[..<same]) + tail)
            } else {
                guard let value = newer[key] else { throw ArchiveError.malformed("missing \(key)") }
                state[key] = value
            }
        }
        return state
    }

    /// Encodes and checks that decoding gives back exactly the same states (a mismatch throws; nothing is returned to save).
    public static func encode(_ payload: Payload) throws -> String {
        var entries: [UndoEntry] = []
        var newer = payload.state
        for older in payload.undoHistory.reversed() {
            entries.append(entry(for: older, newer: newer))
            newer = older
        }
        let document = Document(format: format, version: version, savedAt: payload.savedAt, state: payload.state, undo: entries.reversed())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(document)
        guard let text = String(data: data, encoding: .utf8) else { throw ArchiveError.malformed("utf8") }
        let check = try decode(text)
        guard check == payload else {
            let index = zip(check.undoHistory, payload.undoHistory).enumerated().first { $0.element.0 != $0.element.1 }?.offset ?? -1
            throw ArchiveError.undoDecodeMismatch(index)
        }
        return text
    }

    public static func decode(_ text: String) throws -> Payload {
        guard let data = text.data(using: .utf8) else { throw ArchiveError.malformed("utf8") }
        let document: Document
        do { document = try JSONDecoder().decode(Document.self, from: data) } catch { throw ArchiveError.malformed("json") }
        guard document.format == format, document.version == version else { throw ArchiveError.unsupportedFormat }
        var states: [[String: PolysciasJSONValue]] = []
        var newer = document.state
        for entry in document.undo.reversed() {
            let older = try rebuild(entry, newer: newer)
            states.append(older)
            newer = older
        }
        return Payload(savedAt: document.savedAt, state: document.state, undoHistory: states.reversed())
    }

    // MARK: Build99 schema 1 (read once, forward migration)

    /// Reads a Build99 in-progress save (`cueScore.inProgressMatch.v1`). Only saves the Build99 reader would accept are read
    /// (`PolysciasInProgressSnapshot.classify`); the raw text itself is never changed or deleted here.
    public static func fromBuild99(_ raw: String) -> Payload? {
        guard PolysciasInProgressSnapshot.classify(raw: raw).verdict == .accepted,
              case .object(let object)? = try? PolysciasJSONText.decode(raw),
              case .object(let state)? = object["state"] else { return nil }
        var undo: [[String: PolysciasJSONValue]] = []
        if case .array(let items)? = object["undoHistory"] {
            for item in items { if case .object(let snapshot) = item { undo.append(snapshot) } else { return nil } }
        }
        let savedAt: String
        if case .string(let text)? = object["savedAt"] { savedAt = text } else { savedAt = "" }
        return Payload(savedAt: savedAt, state: state, undoHistory: undo)
    }
}
