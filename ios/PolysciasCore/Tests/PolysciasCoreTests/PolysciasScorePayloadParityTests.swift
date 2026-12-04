import XCTest
@testable import PolysciasCore

// Gate2 (2026-11-25): the native score-screen payload against the bridge payload on the public Build99 e755 screen, ja / en / zh-Hans
// (tests/fixtures/polyscias-swiftui/score-payload-oracle.json). States are rebuilt with the engine (parity proven on the same lists).

final class PolysciasScorePayloadParityTests: XCTestCase {
    struct Oracle: Decodable {
        struct Point: Decodable { let step: String; let payload: PolysciasJSONValue }
        struct Run: Decodable { let lang: String; let htmlLang: String; let id: String; let kind: String; let ops: [String]; let resumedOk: Bool; let points: [Point] }
        struct Meta: Decodable { let indexSha256: String; let timezone: String; let frozenNow: String }
        let oracle: Meta
        let runs: [Run]
    }

    static func catalog() throws -> PolysciasCatalog {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("App/App/PolysciasCatalog.json")
        return try PolysciasCatalog.load(Data(contentsOf: url))
    }

    static func diff(_ a: PolysciasJSONValue, _ b: PolysciasJSONValue, _ path: String = "", into out: inout [String]) {
        switch (a, b) {
        case (.object(let x), .object(let y)):
            for key in Set(x.keys).union(y.keys).sorted() { diff(x[key] ?? .null, y[key] ?? .null, path + "." + key, into: &out) }
        case (.array(let x), .array(let y)) where x.count == y.count:
            for (i, (p, q)) in zip(x, y).enumerated() { diff(p, q, path + "[\(i)]", into: &out) }
        default:
            if a != b { out.append("\(path): web=\(String(describing: a).prefix(140)) swift=\(String(describing: b).prefix(140))") }
        }
    }

    func testTheNativeScorePayloadMatchesTheBridgePayloadOnPublicBuild99() throws {
        let oracle = try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: PolysciasPoolResumeParityTests.url("score-payload-oracle.json")))
        XCTAssertEqual(oracle.oracle.indexSha256, "8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c")
        let catalog = try Self.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: oracle.oracle.timezone))
        var points = 0
        var mismatches: [String] = []
        for run in oracle.runs {
            XCTAssertEqual(run.htmlLang, run.lang)
            let text = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy[run.id]))
            let saved = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text))
            var engine = try XCTUnwrap(PolysciasPool.Engine.resume(state: saved.state, undoHistory: saved.undoHistory, now: oracle.oracle.frozenNow))
            func check(_ point: Oracle.Point) {
                points += 1
                let native = PolysciasScorePayloadBuilder.payload(snapshot: engine.snapshot(), undoDepth: engine.undoDepth, language: run.lang, catalog: catalog,
                                                                    timeZone: zone, canMarkDead: engine.canMarkJPADeadNow)
                var out: [String] = []
                Self.diff(point.payload, native, into: &out)
                mismatches += out.map { "\(run.lang) \(run.id) \(run.kind) \(point.step) \($0)" }
            }
            check(run.points[0])
            for (index, op) in run.ops.enumerated() {
                let parts = op.split(separator: ":").map(String.init)
                switch parts[0] {
                case "openBreak": engine.openBreakPrompt(player: Int(parts[1])!, rack: Double(parts[2])!)
                case "clickBall": engine.toggleBreakBall(Int(parts[1])!)
                case "clickScratch": engine.toggleBreakSpecial("scratch")
                case "clickBreaker": engine.selectBreakPlayer(Int(parts[1])!)
                default: XCTAssertTrue(PolysciasPoolParityTests.apply(op, to: &engine), op)
                }
                check(run.points[index + 1])
            }
        }
        print("SCORE-PAYLOAD TOTAL runs=\(oracle.runs.count) points=\(points) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }

    func testCatalogLookupRules() throws {
        let catalog = try Self.catalog()
        XCTAssertEqual(catalog.t("p3.8a322512", "ja", ["number": "3", "p": ""]), "3番ボール")
        XCTAssertEqual(catalog.t("p3.8a322512", "zh-Hans", ["number": "3", "p": catalog.t("p3.c421f554", "zh-Hans")]), "3号球（已进袋）")
        XCTAssertEqual(catalog.t("no.such.key", "en"), "no.such.key")
        XCTAssertEqual(catalog.t("p3.768d7954", "en", [:]), "Start time {cueDate}", "a missing parameter keeps the placeholder")
    }
}
