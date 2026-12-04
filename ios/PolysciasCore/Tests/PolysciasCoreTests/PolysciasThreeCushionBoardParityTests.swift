import XCTest
@testable import PolysciasCore

// Gate2 resume (2026-11-25): the native 3 Cushion board payload against what the public Build99 e755 3 Cushion board shows (DOM text,
// aria labels, disabled states, run in play, innings table) after restoreInProgressMatchV1() and each +1 / switch / Undo, ja / en /
// zh-Hans; and the Rotation / 14-1 consecutive-foul goal labels (tests/fixtures/polyscias-swiftui/three-cushion-board-oracle.json).

final class PolysciasThreeCushionBoardParityTests: XCTestCase {
    struct Oracle: Decodable {
        struct Player: Decodable { let name: String; let score: String; let goalLabel: String; let goal: String }
        struct Row: Decodable { let p1: String; let inning: String; let p2: String; let current: Bool }
        struct Action: Decodable { let id: String; let strong: String; let span: String; let aria: String; let disabled: Bool }
        struct Board: Decodable {
            let title: String; let startTime: String; let players: [Player]; let runLabel: String; let runValue: String; let runHidden: Bool
            let head: [String]; let rows: [Row]; let actions: [Action]; let turnArrowToward: Int
        }
        struct Point: Decodable { let step: String; let board: Board }
        struct Run: Decodable { let lang: String; let htmlLang: String; let id: String; let ops: [String]; let resumedOk: Bool; let points: [Point] }
        struct LabelPoint: Decodable { let step: String; let labels: [String] }
        struct LabelRun: Decodable { let lang: String; let id: String; let ops: [String]; let resumedOk: Bool; let points: [LabelPoint] }
        struct Meta: Decodable { let indexSha256: String; let timezone: String; let frozenNow: String }
        let oracle: Meta
        let runs: [Run]
        let goalLabels: [LabelRun]
    }

    static func boardOracle() throws -> Oracle {
        try JSONDecoder().decode(Oracle.self, from: Data(contentsOf: PolysciasPoolResumeParityTests.url("three-cushion-board-oracle.json")))
    }

    func testTheNative3CushionBoardMatchesThePublicBuild99Board() throws {
        let oracle = try Self.boardOracle()
        XCTAssertEqual(oracle.oracle.indexSha256, "8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c")
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: oracle.oracle.timezone))
        var points = 0, values = 0
        var mismatches: [String] = []
        XCTAssertEqual(oracle.runs.count, 30)
        for run in oracle.runs {
            XCTAssertTrue(run.resumedOk)
            XCTAssertEqual(run.htmlLang, run.lang)
            let text = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy[run.id]))
            let saved = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text))
            var engine = try XCTUnwrap(PolysciasThreeCushion.Engine.resume(state: saved.state, undoHistory: saved.undoHistory, now: oracle.oracle.frozenNow))
            func check(_ point: Oracle.Point) throws {
                points += 1
                let json = PolysciasScorePayloadBuilder.payload(snapshot: engine.snapshot(), undoDepth: engine.undoDepth, language: run.lang, catalog: catalog,
                                                                timeZone: zone, canMarkDead: false)
                let native = try JSONDecoder().decode(NativeBoard.self, from: JSONEncoder().encode(json))
                let web = point.board
                var pairs: [(String, String, String)] = []
                func add(_ name: String, _ w: String, _ n: String) { pairs.append((name, w, n)) }
                add("title", web.title, native.title)
                add("startTime", web.startTime, native.startTime)
                add("runLabel", web.runLabel, native.threeCushion.runLabel)
                add("runValue", web.runValue, native.threeCushion.runValue)
                add("runHidden", String(web.runHidden), "false")
                add("discipline", "threeCushion", native.discipline)
                add("turnArrowToward", String(web.turnArrowToward), String(native.turnArrowToward))
                add("head", web.head.joined(separator: "|"), native.threeCushion.head.joined(separator: "|"))
                add("rows.count", String(web.rows.count), String(native.threeCushion.rows.count))
                add("actions.count", String(web.actions.count), String(native.actions.count))
                add("balls.count", "0", String(native.balls.count))
                add("log.count", "0", String(native.log.count))
                for n in 0..<min(web.players.count, native.players.count) {
                    let w = web.players[n], x = native.players[n], tag = "p" + String(n + 1)
                    add(tag + ".name", w.name, x.name)
                    add(tag + ".score", w.score, x.score)
                    add(tag + ".goalLabel", w.goalLabel, x.goalLabel)
                    add(tag + ".goal", w.goal, x.goal)
                    add(tag + ".active", String(web.turnArrowToward == n + 1), String(x.active))
                }
                let nativeRows = native.threeCushion.rows
                for i in 0..<min(web.rows.count, nativeRows.count) {
                    let w = web.rows[i], x = nativeRows[i], tag = "row" + String(i)
                    add(tag + ".p1", w.p1, x.p1)
                    add(tag + ".inning", w.inning, x.inning)
                    add(tag + ".p2", w.p2, x.p2)
                    add(tag + ".current", String(w.current), String(x.current))
                }
                for i in 0..<min(web.actions.count, native.actions.count) {
                    let w = web.actions[i], x = native.actions[i]
                    add(w.id + ".id", w.id, x.id)
                    add(w.id + ".strong", w.strong, x.strong ?? "")
                    add(w.id + ".label", w.span, x.label)
                    add(w.id + ".aria", w.aria, x.accessibility)
                    add(w.id + ".disabled", String(w.disabled), String(x.disabled))
                }
                values += pairs.count
                mismatches += pairs.filter { $0.1 != $0.2 }.map { "\(run.lang) \(run.id) \(point.step) \($0.0): web=\($0.1) swift=\($0.2)" }
            }
            try check(run.points[0])
            for (index, op) in run.ops.enumerated() {
                switch op {
                case "carom": engine.addPoint()
                case "caromSwitch": engine.switchPlayer()
                case "undo": engine.undo()
                default: XCTFail(op)
                }
                try check(run.points[index + 1])
            }
        }
        print("THREE-CUSHION-BOARD TOTAL runs=\(oracle.runs.count) points=\(points) values=\(values) mismatches=\(mismatches.count)")
        XCTAssertEqual(points, 270)
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }

    func testRotationAnd14_1GoalLabelsShowTheConsecutiveFoulWarningLikeThePublicScreen() throws {
        let oracle = try Self.boardOracle()
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: oracle.oracle.timezone))
        var points = 0
        var warnings = Set<String>()
        var mismatches: [String] = []
        XCTAssertEqual(oracle.goalLabels.count, 12)
        for run in oracle.goalLabels {
            XCTAssertTrue(run.resumedOk)
            let text = PolysciasPoolResumeParityTests.payloadText(try XCTUnwrap(PolysciasPoolResumeParityTests.legacy[run.id]))
            let saved = try XCTUnwrap(PolysciasInProgressArchive.fromBuild99(text))
            var engine = try XCTUnwrap(PolysciasPool.Engine.resume(state: saved.state, undoHistory: saved.undoHistory, now: oracle.oracle.frozenNow))
            func check(_ point: Oracle.LabelPoint) throws {
                points += 1
                let json = PolysciasScorePayloadBuilder.payload(snapshot: engine.snapshot(), undoDepth: engine.undoDepth, language: run.lang, catalog: catalog,
                                                                timeZone: zone, canMarkDead: engine.canMarkJPADeadNow)
                let native = try JSONDecoder().decode(NativeBoard.self, from: JSONEncoder().encode(json)).players.map(\.goalLabel)
                point.labels.filter { $0.contains("Foul") || $0.contains("犯规") }.forEach { warnings.insert($0) }
                if native != point.labels { mismatches.append("\(run.lang) \(run.id) \(point.step): web=\(point.labels) swift=\(native)") }
            }
            try check(run.points[0])
            for (index, op) in run.ops.enumerated() {
                XCTAssertTrue(PolysciasPoolParityTests.apply(op == "switch" ? "switch" : op, to: &engine), op)
                try check(run.points[index + 1])
            }
        }
        print("GOAL-LABEL TOTAL runs=\(oracle.goalLabels.count) points=\(points) warnings=\(warnings.sorted()) mismatches=\(mismatches.count)")
        XCTAssertEqual(points, 228)
        XCTAssertTrue(warnings.count >= 6, "the oracle must reach the 2-foul and 3-foul labels in all three languages: \(warnings)")
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }

    /// Decoding view of the payload the App's PolysciasScorePayload reads (3 Cushion fields included).
    struct NativeBoard: Decodable {
        struct Player: Decodable { let name: String; let score: String; let goalLabel: String; let goal: String; let active: Bool }
        struct Action: Decodable { let id: String; let strong: String?; let label: String; let disabled: Bool; let accessibility: String }
        struct Row: Decodable { let p1: String; let inning: String; let p2: String; let current: Bool }
        struct Board: Decodable { let runLabel: String; let runValue: String; let head: [String]; let rows: [Row] }
        struct Empty: Decodable {}
        let discipline: String; let title: String; let startTime: String; let players: [Player]; let turnArrowToward: Int
        let actions: [Action]; let balls: [Empty]; let log: [Empty]
        let threeCushionBoard: Board?
        var threeCushion: Board { threeCushionBoard ?? Board(runLabel: "", runValue: "", head: [], rows: []) }
        enum CodingKeys: String, CodingKey { case discipline, title, startTime, players, turnArrowToward, actions, balls, log, threeCushionBoard = "threeCushion" }
    }
}
