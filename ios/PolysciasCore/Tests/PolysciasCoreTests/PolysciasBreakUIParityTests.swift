import XCTest
@testable import PolysciasCore

// Gate2 (2026-11-25): the break screen through the normal UI of public Build99 e755 (Codex's oracle r3), replayed natively:
// resume with the break screen open, picks saved by pagehide and resumed, break confirmed, Undo re-opens the break screen, resume,
// re-confirm, turn change. Rotation, 9-Ball, 10-Ball, JPA 9-Ball. Complete snapshot and the complete Undo history are compared.

final class PolysciasBreakUIParityTests: XCTestCase {
    struct Point: Decodable { let label: String; let state: [String: PolysciasJSONValue]; let undo: [[String: PolysciasJSONValue]]; let payload: PolysciasJSONValue; let breakVisible: Bool }
    struct Run: Decodable { let discipline: String; let points: [Point] }

    func resume(_ payload: PolysciasJSONValue, now: String) throws -> PolysciasPool.Engine {
        let text = PolysciasPoolResumeParityTests.payloadText(payload)
        let parsed = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text))
        return try XCTUnwrap(PolysciasPool.Engine.resume(state: parsed.state, undoHistory: parsed.undoHistory, now: now))
    }

    func selection(from s: [String: PolysciasJSONValue]) -> PolysciasPool.Engine.BreakSelection {
        var balls: [Int] = []
        if case .array(let items)? = s["pendingBreakBallsV696"] { balls = items.compactMap { if case .number(let n) = $0 { return Int(n) } else { return nil } } }
        func flag(_ key: String) -> Bool { s[key] == .bool(true) }
        return .init(balls: balls, scratch: flag("pendingBreakScratchV696"), preBreakFoul: flag("pendingBreakPreFoulV1"),
                     illegalBreak: flag("pendingBreakIllegalV696"), noIn: flag("pendingBreakNoInV702"), pushOut: flag("pendingBreakPushOutV695"))
    }

    func testBreakScreenThroughTheNormalUIMatchesTheWebEngine() throws {
        let runs = try JSONDecoder().decode([Run].self, from: Data(contentsOf: PolysciasPoolResumeParityTests.url("gate2-ui-break-oracle-r3.json")))
        let now = "2027-01-15T08:00:00.000Z"
        var mismatches: [String] = []
        var points = 0
        for run in runs {
            let p = Dictionary(uniqueKeysWithValues: run.points.map { ($0.label, $0) })
            func check(_ label: String, _ engine: PolysciasPool.Engine) {
                guard let point = p[label] else { mismatches.append("\(run.discipline) \(label) missing"); return }
                points += 1
                let actual = engine.snapshot()
                for key in Set(point.state.keys).union(actual.keys).sorted() where point.state[key] != actual[key] {
                    mismatches.append("\(run.discipline) \(label) \(key): web=\(String(describing: point.state[key]).prefix(160)) swift=\(String(describing: actual[key]).prefix(160))")
                }
                if point.undo != engine.undoHistory { mismatches.append("\(run.discipline) \(label) undo history differs (web \(point.undo.count), swift \(engine.undoHistory.count))") }
                let open = (actual["pendingBreakPlayerV61"] ?? .null) != .null
                if point.breakVisible != open { mismatches.append("\(run.discipline) \(label) break screen web=\(point.breakVisible) swift=\(open)") }
            }
            var engine = try resume(p["initial-pending"]!.payload, now: now)
            check("initial-pending-resumed", engine)
            engine = try resume(p["pending-scratch-pagehide"]!.payload, now: now)
            check("pending-scratch-resumed", engine)
            engine.saveBreak(selection(from: engine.snapshot()))
            check("break-saved", engine)
            engine.undo()
            check("break-undone", engine)
            engine = try resume(p["break-undone"]!.payload, now: now)
            check("undo-break-prompt-resumed", engine)
            engine.saveBreak(selection(from: engine.snapshot()))
            check("break-reconfirmed", engine)
            engine.switchPlayer()
            check("turn-after-break", engine)
        }
        print("BREAK-UI TOTAL runs=\(runs.count) points=\(points) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches, [], mismatches.prefix(15).joined(separator: "\n"))
    }
}
