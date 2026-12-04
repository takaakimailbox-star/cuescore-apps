import XCTest
@testable import PolysciasCore

// Gate3 G3B (2026-11-26): the native match detail model against the public Build99 e755 openMatchDetailV1 DOM (history and result modes,
// ja / en / zh-Hans, 49 records incl. the 9 completion records; tests/fixtures/polyscias-swiftui/match-detail-oracle.json).

final class PolysciasMatchDetailParityTests: XCTestCase {
    typealias J = PolysciasJSONValue

    func testMatchDetailModelMatchesThePublicScreen() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("match-detail-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        XCTAssertEqual(oracle["oracle"]?["indexSha256"], .string("8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c"))
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func str(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsStringOrEmpty($0) } ?? "" }
        func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
        var views = 0, values = 0, shareDiffs = 0
        var mismatches: [String] = []
        for run in arr(oracle["runs"]) {
            let lang = str(run["lang"])
            let records = arr(run["records"]), library = arr(run["library"])
            for result in arr(run["results"]) {
                views += 1
                let id = str(result["id"]), resultMode = result["mode"] == .string("result"), v = result["view"] ?? .null
                guard let record = records.first(where: { str($0["id"]) == id }) else { mismatches.append("\(id) record missing"); continue }
                let m = PolysciasMatchDetail.model(record, resultMode: resultMode, language: lang, catalog: catalog, timeZone: zone,
                                                   avatarSource: { PolysciasPlayerLibrary.historicalAvatarSource($0, players: library) })
                func check(_ field: String, _ web: String, _ native: String) {
                    values += 1
                    if web != native { mismatches.append("\(lang) \(id) \(resultMode ? "result" : "history") \(field): web=\(web.prefix(120)) swift=\(native.prefix(120))") }
                }
                check("title", str(v["title"]), m.title)
                check("back", str(v["back"]), m.backAccessibility ?? "")
                check("scroll", str(v["scrollAria"]), m.scrollAccessibility)
                check("date", str(v["date"]), "\(m.date) \(m.time)")
                check("icon", str(v["icon"]), m.gameIcon)
                check("iconAlt", str(v["iconAlt"]), m.gameIconAlt)
                let ps = arr(v["players"]), sides = [m.p1, m.p2], scores = arr(v["scores"])
                for i in 0..<2 {
                    check("p\(i + 1).name", str(ps[safe: i]?["name"]), sides[i].name)
                    check("p\(i + 1).skill", str(ps[safe: i]?["skill"]), sides[i].skill ?? "")
                    check("p\(i + 1).avatar", str(ps[safe: i]?["avatar"]), sides[i].avatar)
                    check("p\(i + 1).avatarAlt", str(ps[safe: i]?["avatarAlt"]), sides[i].avatarAlt)
                    check("p\(i + 1).score", str(scores[safe: i]?["text"]), sides[i].score)
                    check("p\(i + 1).cls", str(scores[safe: i]?["cls"]), sides[i].cls)
                }
                check("middle", str(v["middle"]), m.middle)
                check("middleAria", str(v["middleAria"]), m.middleAccessibility ?? "")
                check("conditions", arr(v["conditions"]).map { str($0) }.joined(separator: "|"), m.conditions.joined(separator: "|"))
                let rows = arr(v["summary"])
                check("summary.count", String(rows.count), String(m.summary.count))
                for (i, r) in rows.enumerated() where i < m.summary.count {
                    let n = m.summary[i]
                    check("summary[\(i)]", "\(str(r["label"]))|\(str(r["left"]))|\(str(r["right"]))|\(r["leftWinner"] == .bool(true))|\(r["rightWinner"] == .bool(true))",
                          "\(n.label)|\(n.left)|\(n.right)|\(n.leftWinner)|\(n.rightWinner)")
                }
                if let c = v["chart"], c != .null, let nc = m.chart {
                    check("chart.title", str(c["title"]), m.chartTitle)
                    check("chart.legend", arr(c["legend"]).map { str($0) }.joined(separator: "|"), m.legend.joined(separator: "|"))
                    check("chart.aria", str(c["aria"]), nc.aria)
                    check("chart.grid", arr(c["grid"]).map { str($0["y"]) + ":" + str($0["label"]) }.joined(separator: "|"), nc.grid.map { PolysciasInProgressSnapshot.jsNumberToString(Double($0.y)! + 4) + ":" + $0.label }.joined(separator: "|"))   // <text y="${y+4}">
                    check("chart.p1", str(c["p1"]), nc.p1Path)
                    check("chart.p2", str(c["p2"]), nc.p2Path)
                    check("chart.x", arr(c["xLabels"]).map { str($0["x"]) + ":" + str($0["text"]) }.joined(separator: "|"), nc.xLabels.map { $0.x + ":" + $0.text }.joined(separator: "|"))
                    check("chart.axis", str(c["axis"]), nc.axis)
                } else {
                    check("chart.present", String(v["chart"] != nil && v["chart"] != .null), String(m.chart != nil))
                }
                if let h = v["history"], h != .null {
                    check("history.title", str(h["title"]), m.historyTitle)
                    var lines: [String] = [], last: Int? = nil
                    for row in m.history {
                        if row.rack != last { lines.append("divider:Rack \(row.rack):\(m.rackAccessibility[row.rack] ?? "")"); last = row.rack }
                        func item(_ i: PolysciasMatchDetail.Item) -> String {
                            switch i { case .ball(let b): return "b\(b)"; case .dead(let b): return "d\(b)"; case .symbol(let s): return "s" + (s == "S" ? "s" : s) }
                        }
                        lines.append("row:\(row.label):\(row.p1.map(item).joined(separator: ",")):\(row.p2.map(item).joined(separator: ","))")
                    }
                    let web = arr(h["items"]).map { e -> String in
                        if let d = e["divider"] { return "divider:\(str(d)):\(str(e["aria"]))" }
                        func item(_ i: J) -> String { if let b = i["ball"] { return "b" + str(b) }; if let b = i["dead"] { return "d" + str(b) }; return "s" + str(i["symbol"]) }
                        return "row:\(str(e["label"])):\(arr(e["p1"]).map(item).joined(separator: ",")):\(arr(e["p2"]).map(item).joined(separator: ","))"
                    }
                    check("history.rows", web.joined(separator: "\n"), lines.joined(separator: "\n"))
                } else {
                    check("history.present", "false", String(!m.history.isEmpty))
                }
                check("delete", str(v["deleteLabel"]) + "|" + str(v["deleteNote"]), (m.deleteLabel ?? "") + "|" + (m.deleteNote ?? ""))
                check("footer", arr(v["footer"]).map { str($0) }.joined(separator: "|"), m.footer.joined(separator: "|"))
                if (v["share"] != nil && v["share"] != .null) != m.shareVisible { shareDiffs += 1 }
            }
        }
        print("MATCH-DETAIL TOTAL views=\(views) values=\(values) mismatches=\(mismatches.count) shareVisibleDiffs(G3C)=\(shareDiffs)")
        if let path = ProcessInfo.processInfo.environment["POLYSCIAS_MISMATCH_OUT"] { try? mismatches.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8) }
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }
}

extension Array { subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil } }
