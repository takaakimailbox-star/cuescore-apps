import XCTest
@testable import PolysciasCore

// Gate3 resume (2026-11-26): the shot clock state machine and storage against the public shotclock-v1.js loaded as its UMD module
// (tests/fixtures/polyscias-swiftui/shotclock-oracle.json: 60 sequences x 30 steps, storage read / write cases).

final class PolysciasShotClockParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    func n(_ v: J?) -> Double? { if case .number(let d)? = v { return d }; return nil }
    func str(_ v: J?) -> String? { if case .string(let s)? = v { return s }; return nil }
    func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }

    func testStateMachineMatchesThePublicModule() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("shotclock-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        var mismatches: [String] = []
        var steps = 0
        for (ci, c) in arr(oracle["cases"]).enumerated() {
            let ext = Int(n(c["ext"]) ?? 60)
            var clock = PolysciasShotClock.Clock(base: Int(n(c["base"]) ?? 45), extSec: ext)
            for (si, s) in arr(c["steps"]).enumerated() {
                steps += 1
                let now = n(s["now"]) ?? 0
                var result: J = .null
                switch str(s["op"]) ?? "" {
                case "toggle": result = .string(clock.toggle(now).rawValue)
                case "reset": result = .string(clock.reset(now).rawValue)
                case "extend": result = .bool(clock.extend(now))
                case "undoExtend": result = .bool(clock.undoExtend(now))
                case "expireUndo": result = .bool(clock.expireUndo(now))
                case "sync": result = .bool(clock.sync(now))
                case "setBase": result = .bool(clock.setBase(Int(n(s["arg"]) ?? 0)))
                case "persist":
                    let a = s["arg"] ?? .null
                    var fresh = PolysciasShotClock.Clock(base: clock.base, extSec: ext)
                    let snap = clock.snapshot(n(a["now"]) ?? now)
                    _ = snap
                    result = .bool(fresh.restore(state: str(a["state"]), remainMs: n(a["remainMs"]), extCount: n(a["extCount"]), refMs: n(a["refMs"]), extSec: n(a["extSec"]), now: now))
                    clock = fresh
                default: break
                }
                let v = s["view"] ?? .null
                let undo: String = {
                    guard let u = clock.undo else { return "null" }
                    return "\(u.wasExpired)|\(u.at)|\(u.added)|\(u.prevRef)"
                }()
                let webUndo: String = v["undo"] == .null || v["undo"] == nil ? "null" : "\(v["undo"]?["wasExpired"] == .bool(true))|\(n(v["undo"]?["at"]) ?? -1)|\(n(v["undo"]?["added"]) ?? -1)|\(n(v["undo"]?["prevRef"]) ?? -1)"
                let native = "\(result)|\(clock.state.rawValue)|\(clock.base)|\(clock.ext)|\(clock.extCount)|\(clock.refMs)|\(clock.remaining(now))|\(clock.seconds(now))|\(((clock.fraction(now) * 1e9).rounded()) / 1e9)|\(undo)"
                let web = "\(s["result"] ?? .null)|\(str(v["state"]) ?? "")|\(Int(n(v["base"]) ?? -1))|\(Int(n(v["ext"]) ?? -1))|\(Int(n(v["extCount"]) ?? -1))|\(n(v["refMs"]) ?? -1)|\(n(v["remaining"]) ?? -1)|\(Int(n(v["seconds"]) ?? -1))|\(n(v["fraction"]) ?? -1)|\(webUndo)"
                if web != native { mismatches.append("case \(ci) step \(si) \(str(s["op"]) ?? ""): web=\(web) swift=\(native)") }
            }
        }
        for c in arr(oracle["storeCases"]) {
            let s = PolysciasShotClock.read(str(c["raw"]))
            let r = c["read"] ?? .null
            let web = "\(r["enabled"] == .bool(true))|\(Int(n(r["base"]) ?? -1))|\(Int(n(r["ext"]) ?? -1))|\(r["clock"] == .null || r["clock"] == nil ? "nil" : "clock")"
            let native = "\(s.enabled)|\(s.base)|\(s.ext)|\(s.clock == nil ? "nil" : "clock")"
            if web != native { mismatches.append("store \(String(describing: str(c["raw"]))): web=\(web) swift=\(native)") }
        }
        for c in arr(oracle["writeCases"]) {
            let d = c["data"] ?? .null
            var store = PolysciasShotClock.Store()
            store.enabled = d["enabled"] == .bool(true); store.base = Int(n(d["base"]) ?? 45); store.ext = Int(n(d["ext"]) ?? 60)
            store.clock = (d["clock"] == .null || d["clock"] == nil) ? nil : d["clock"]
            let written = try PolysciasJSONText.decode(PolysciasShotClock.write(store))
            if written != (try PolysciasJSONText.decode(str(c["written"]) ?? "{}")) { mismatches.append("write \(d): web=\(str(c["written"]) ?? "") swift=\(PolysciasShotClock.write(store))") }
        }
        XCTAssertEqual(PolysciasShotClock.matchKey(startTime: "Start 9:05", player1: "A", player2: "B", title: "Rotation"), PolysciasShotClock.matchKey(startTime: "開始 9:05", player1: "A", player2: "B", title: "Rotation"))
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches / \(steps) steps:\n" + mismatches.prefix(20).joined(separator: "\n"))
        print("shot clock parity: \(steps) steps, \(mismatches.count) mismatches")
    }
    /// Codex Resume Review02: stored numbers that do not fit an Int (1e100, -1e300, fractions) must be refused like BASES / EXTS.includes, not trap.
    func testStoredNumbersOutsideIntAreRefusedWithoutTrapping() {
        for raw in ["{\"v\":1,\"enabled\":true,\"base\":1e100,\"ext\":60}", "{\"v\":1,\"enabled\":true,\"base\":-1e300,\"ext\":1e100}",
                    "{\"v\":1,\"enabled\":true,\"base\":45.5,\"ext\":30.000001}", "{\"v\":1,\"enabled\":true,\"base\":9.3e18,\"ext\":-9.3e18}"] {
            let s = PolysciasShotClock.read(raw)
            XCTAssertEqual("\(s.enabled)|\(s.base)|\(s.ext)", "true|45|60", raw)
        }
        XCTAssertEqual(PolysciasShotClock.read("{\"v\":1,\"enabled\":true,\"base\":30,\"ext\":25}").base, 30)
        for bad in [1e100, -1e100, 9.3e18, 30.5, -30] {
            var c = PolysciasShotClock.Clock(base: 45, extSec: 60)
            XCTAssertTrue(c.restore(state: "paused", remainMs: 10000, extCount: 1, refMs: 45000, extSec: bad, now: 0))
            XCTAssertEqual("\(c.state.rawValue)|\(c.remaining(0))|\(c.ext)|\(c.extCount)", "paused|10000.0|60|1", "extSec \(bad)")
        }
        var c = PolysciasShotClock.Clock(base: 45, extSec: 60)
        XCTAssertTrue(c.restore(state: "paused", remainMs: 10000, extCount: 1, refMs: 45000, extSec: 30, now: 0))
        XCTAssertEqual(c.ext, 30)
        XCTAssertFalse(c.restore(state: "paused", remainMs: 1e100, extCount: 1e100, refMs: 1e100, extSec: 1e100, now: 0))
    }
}
