import XCTest
@testable import PolysciasCore

// Gate2 (2026-11-25): an advancing clock. Codex's public Build99 e755 oracle advances the clock 1731 ms before every action; the
// native engines get the same time before each operation (`now`), so event times (occurredAt, undoneAt, ...) must match too.
// All 73 fields are compared, including the two record-save fields.

final class PolysciasDynamicClockParityTests: XCTestCase {
    struct Oracle: Decodable {
        struct Step: Decodable { let op: String; let now: String; let state: [String: PolysciasJSONValue]; let undoDepth: Int; let breakVisible: Bool }
        struct Case: Decodable { let id: String; let restored: Bool; let steps: [Step] }
        let publicIndexSHA: String
        let cases: [Case]
    }

    func testEveryCaseFollowsTheAdvancingClockLikeTheWebEngine() throws {
        let oracle = try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: PolysciasPoolResumeParityTests.url("gate2-public-oracle-dynamic-clock-r2.json")))
        XCTAssertEqual(oracle.publicIndexSHA, "8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c")
        XCTAssertEqual(oracle.cases.count, 61)
        var points = 0, values = 0
        var mismatches: [String] = []
        for c in oracle.cases {
            let text = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy[c.id], c.id))
            let payload = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text), c.id)
            func check(_ step: Oracle.Step, _ actual: [String: PolysciasJSONValue], _ depth: Int) {
                points += 1
                for key in Set(step.state.keys).union(actual.keys).sorted() {
                    values += 1
                    if step.state[key] != actual[key] { mismatches.append("\(c.id) \(step.op)@\(step.now) \(key): web=\(String(describing: step.state[key]).prefix(200)) swift=\(String(describing: actual[key]).prefix(200))") }
                }
                if step.undoDepth != depth { mismatches.append("\(c.id) \(step.op) undoDepth web=\(step.undoDepth) swift=\(depth)") }
            }
            XCTAssertEqual(c.steps.first?.op, "resume")
            if payload.discipline == "threeCushion" {
                var engine = try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: c.steps[0].now), c.id)
                check(c.steps[0], engine.snapshot(), engine.undoDepth)
                for step in c.steps.dropFirst() {
                    engine.now = step.now
                    switch step.op { case "point": engine.addPoint(); case "switch": engine.switchPlayer(); case "undo": engine.undo(); default: XCTFail(step.op) }
                    check(step, engine.snapshot(), engine.undoDepth)
                }
            } else {
                var engine = try XCTUnwrap(PolysciasPool.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: c.steps[0].now), c.id)
                check(c.steps[0], engine.snapshot(), engine.undoDepth)
                for step in c.steps.dropFirst() {
                    engine.now = step.now
                    switch step.op { case "point": engine.pocket(1); case "switch": engine.switchPlayer(); case "undo": engine.undo(); default: XCTFail(step.op) }
                    check(step, engine.snapshot(), engine.undoDepth)
                }
            }
        }
        print("DYNAMIC-CLOCK TOTAL cases=\(oracle.cases.count) points=\(points) fieldValues=\(values) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches, [], mismatches.prefix(10).joined(separator: "\n"))
    }

    func testClockTextMatchesJavaScriptToISOString() {
        XCTAssertEqual(PolysciasClock.isoString(Date(timeIntervalSince1970: 1_800_000_001.731)), "2027-01-15T08:00:01.731Z")
        XCTAssertEqual(PolysciasClock.isoString(Date(timeIntervalSince1970: 0)), "1970-01-01T00:00:00.000Z")
    }
}
