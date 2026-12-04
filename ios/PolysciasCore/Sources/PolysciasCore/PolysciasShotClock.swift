import Foundation

// Polyscias full-native Gate3 G3C (2026-11-26 resume): CueScore Shot Clock v1 (public shotclock-v1.js, Decision 046-048): a manual three-button
// clock (start / pause / resume, reset, extend) under the match log. Zero linkage: it never reads or writes match data, score, log, stats or
// Backup / QR keys, and no scoring / Undo code calls it. Default OFF. State only under "cueScore.shotClock.v1". Deadline based (absolute ms).

public enum PolysciasShotClock {
    public static let key = "cueScore.shotClock.v1"
    public static let bases = [30, 35, 40, 45, 60], defaultBase = 45
    public static let exts = [25, 30, 45, 60], defaultExt = 60
    public static let undoMs = 3000.0, maxMs = 24 * 3600 * 1000.0

    public enum State: String, Codable { case idle, running, paused, expired }
    public struct Undo: Equatable { public var wasExpired: Bool; public var at: Double; public var added: Double; public var prevRef: Double }

    /// `createClock(base, extSec)`: every method takes `now` in ms.
    public struct Clock: Equatable {
        public private(set) var state: State = .idle
        public private(set) var base: Int
        public private(set) var extMs: Double
        public private(set) var remainMs: Double
        public private(set) var deadline: Double = 0
        public private(set) var extCount = 0
        public private(set) var undo: Undo?
        public private(set) var refMs: Double

        public init(base: Int, extSec: Int) {
            self.base = bases.contains(base) ? base : defaultBase
            self.extMs = Double(exts.contains(extSec) ? extSec : defaultExt) * 1000
            self.remainMs = Double(self.base) * 1000
            self.refMs = self.remainMs
        }
        public var ext: Int { Int(extMs / 1000) }
        public func remaining(_ now: Double) -> Double { state == .running ? max(0, deadline - now) : remainMs }
        @discardableResult public mutating func sync(_ now: Double) -> Bool {
            if state == .running && deadline <= now { state = .expired; remainMs = 0; deadline = 0; undo = nil; return true }
            return false
        }
        public func fraction(_ now: Double) -> Double { state == .idle ? 1 : state == .expired ? 0 : max(0, min(1, remaining(now) / max(refMs, 1))) }
        public func seconds(_ now: Double) -> Int { state == .expired ? 0 : state == .idle ? base : Int((remaining(now) / 1000 - 1e-9).rounded(.up)) }
        @discardableResult public mutating func setBase(_ sec: Int) -> Bool {
            guard bases.contains(sec) else { return false }
            base = sec
            if state == .idle { remainMs = Double(sec) * 1000; refMs = remainMs }
            return true
        }
        /// start (idle / expired), pause (running), resume (paused).
        @discardableResult public mutating func toggle(_ now: Double) -> State {
            sync(now)
            switch state {
            case .idle: remainMs = Double(base) * 1000; refMs = remainMs; state = .running; deadline = now + remainMs
            case .running: remainMs = remaining(now); deadline = 0; state = .paused
            case .paused: state = .running; deadline = now + remainMs
            case .expired: remainMs = Double(base) * 1000; refMs = remainMs; extCount = 0; state = .running; deadline = now + remainMs
            }
            undo = nil
            return state
        }
        /// reset: back to the base time; running / paused kept, expired -> idle, no undo.
        @discardableResult public mutating func reset(_ now: Double) -> State {
            sync(now)
            extCount = 0; remainMs = Double(base) * 1000; refMs = remainMs; undo = nil
            if state == .expired { state = .idle }
            if state == .running { deadline = now + remainMs }
            return state
        }
        /// extend by the chosen seconds; disabled while idle; from expired it restarts at the chosen seconds; the bar is re-based.
        @discardableResult public mutating func extend(_ now: Double) -> Bool {
            sync(now)
            guard state != .idle else { return false }
            let wasExpired = state == .expired, prevRef = refMs
            if wasExpired { remainMs = extMs; state = .running; deadline = now + extMs }
            else if state == .running { deadline += extMs }
            else { remainMs += extMs }
            refMs = max(remaining(now), 1)
            extCount += 1
            undo = Undo(wasExpired: wasExpired, at: now, added: extMs, prevRef: prevRef)
            return true
        }
        /// undo of the last extension within 3 s (elapsed time is not given back).
        @discardableResult public mutating func undoExtend(_ now: Double) -> Bool {
            guard let u = undo, now - u.at <= undoMs else { undo = nil; return false }
            sync(now)
            if u.wasExpired { state = .expired; remainMs = 0; deadline = 0 }
            else if state == .running { deadline -= u.added; if deadline <= now { state = .expired; remainMs = 0; deadline = 0 } }
            else if state == .paused { remainMs = max(0, remainMs - u.added) }
            refMs = u.prevRef
            extCount = max(0, extCount - 1); undo = nil
            return true
        }
        @discardableResult public mutating func expireUndo(_ now: Double) -> Bool {
            if let u = undo, now - u.at > undoMs { undo = nil; return true }
            return false
        }
        public struct Snapshot: Equatable { public var state: State; public var remainMs: Double; public var extCount: Int; public var refMs: Double; public var extSec: Int }
        /// persistence: a running clock is stored with its remaining time and comes back paused.
        public mutating func snapshot(_ now: Double) -> Snapshot {
            sync(now)
            return Snapshot(state: state, remainMs: (remaining(now) + 0.5).rounded(.down), extCount: extCount, refMs: (refMs + 0.5).rounded(.down), extSec: ext)
        }
        @discardableResult public mutating func restore(state s: String?, remainMs r: Double?, extCount e: Double?, refMs ref: Double?, extSec x: Double?, now: Double) -> Bool {
            guard let s, let st = State(rawValue: s), let r, r.isFinite, let e, e.rounded(.towardZero) == e, e >= 0, e <= 9999 else { return false }
            let count = Int(e)
            let extOK = x.map { allowed(exts, $0) != nil } ?? false   // EXTS.includes(extSec): Double comparison, no Int conversion of stored numbers
            let maxExt = extOK ? x! * 1000 : Double(exts.last!) * 1000
            let maxV = Double(base) * 1000 + Double(count) * maxExt
            let remain = min(max(0, r), min(maxV, maxMs))
            extCount = count; undo = nil; deadline = 0
            if extOK { extMs = x! * 1000 }
            if st == .idle { state = .idle; remainMs = Double(base) * 1000; refMs = remainMs; extCount = 0 }
            else if st == .expired || remain <= 0 { state = .expired; remainMs = 0; refMs = Double(base) * 1000 }
            else {
                state = .paused; remainMs = remain
                if let ref, ref.isFinite, ref >= remain, ref <= min(maxV, maxMs) { refMs = ref } else { refMs = max(Double(base) * 1000, remain) }
            }
            return true
        }
    }

    /// `LIST.includes(n)` for a stored number: compared as Double, so NaN / infinity / huge / fractional numbers are refused without an Int trap.
    static func allowed(_ list: [Int], _ n: Double) -> Int? { list.first { Double($0) == n } }

    /// The bar colour level: expired "over", idle "ok", <= 5 s "danger", <= 10 s "warn", extended "ext", else "ok".
    public static func level(_ clock: Clock, _ n: Int) -> String {
        clock.state == .expired ? "over" : clock.state == .idle ? "ok" : n <= 5 ? "danger" : n <= 10 ? "warn" : clock.extCount > 0 ? "ext" : "ok"
    }

    /// The stored settings + clock (`readStore`): invalid -> OFF, 45 s, +60 s.
    public struct Store: Equatable {
        public var enabled = false, base = defaultBase, ext = defaultExt
        public var clock: PolysciasJSONValue?
        public init() {}
    }
    public static func read(_ raw: String?) -> Store {
        var out = Store()
        guard let raw, !raw.isEmpty, let v = try? PolysciasJSONText.decode(raw), case .object = v, v["v"] == .number(1) else { return out }
        if v["enabled"] == .bool(true) { out.enabled = true }
        if case .number(let b)? = v["base"], let ok = allowed(bases, b) { out.base = ok }
        if case .number(let x)? = v["ext"], let ok = allowed(exts, x) { out.ext = ok }
        if case .object? = v["clock"], case .string? = v["clock"]?["key"] { out.clock = v["clock"] }
        return out
    }
    public static func write(_ store: Store) -> String {
        var o: [String: PolysciasJSONValue] = ["v": .number(1), "enabled": .bool(store.enabled), "base": .number(Double(store.base)),
                                               "ext": .number(Double(exts.contains(store.ext) ? store.ext : defaultExt)), "clock": store.clock ?? .null]
        if store.clock == nil { o["clock"] = .null }
        return (try? PolysciasBackup.encode(.object(o))) ?? "{}"
    }
    /// The stored clock entry for a match: key + snapshot.
    public static func clockEntry(key: String, _ s: Clock.Snapshot) -> PolysciasJSONValue {
        .object(["key": .string(key), "state": .string(s.state.rawValue), "remainMs": .number(s.remainMs), "extCount": .number(Double(s.extCount)),
                 "refMs": .number(s.refMs), "extSec": .number(Double(s.extSec))])
    }

    /// `matchKey()`: FNV-1a (32 bit) over "H:mm|player 1|player 2|title" as UTF-16 code units, "m" + hex.
    public static func matchKey(startTime: String, player1: String, player2: String, title: String) -> String {
        let time: String = {
            let trimmed = startTime.trimmingCharacters(in: .whitespacesAndNewlines)
            if let r = trimmed.range(of: "\\d{1,2}[:：]\\d{2}", options: .regularExpression) { return String(trimmed[r]) }
            return trimmed
        }()
        let text = [time, player1.trimmingCharacters(in: .whitespacesAndNewlines), player2.trimmingCharacters(in: .whitespacesAndNewlines),
                    title.trimmingCharacters(in: .whitespacesAndNewlines)].joined(separator: "|")
        var h: UInt32 = 0x811c9dc5
        for unit in text.utf16 { h ^= UInt32(unit); h = h &* 0x01000193 }
        return "m" + String(h, radix: 16)
    }
}
