import XCTest
@testable import PolysciasCore

// Gate3 G3B (2026-11-26): player match history / results by opponent / opponent history / trends against the public Build99 e755 DOM reached
// by real clicks from the final player hub (tests/fixtures/polyscias-swiftui/player-journey-oracle.json; ja / en / zh-Hans, Pro and Free).

final class PolysciasPlayerJourneyParityTests: XCTestCase {
    typealias J = PolysciasJSONValue

    func testJourneyScreensMatchThePublicScreens() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("player-journey-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        XCTAssertEqual(oracle["oracle"]?["indexSha256"], .string("8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c"))
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func str(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsStringOrEmpty($0) } ?? "" }
        func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
        func bool(_ v: J?) -> Bool { v == .bool(true) }
        func domText(_ s: String) -> String { s.replacingOccurrences(of: "[\\s\u{3000}\u{00A0}\u{FEFF}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        var views = 0, values = 0
        var mismatches: [String] = []
        for run in arr(oracle["runs"]) {
            let lang = str(run["lang"]), isPro = run["mode"] == .string("pro")
            let records = arr(run["records"]), library = arr(run["library"])
            for fact in arr(run["facts"]) where fact["opened"] == .bool(false) || fact["button"] == .bool(false) { mismatches.append("\(lang) fact \(fact)") }
            for result in arr(run["results"]) {
                views += 1
                let pid = str(result["player"]), disc = str(result["discipline"]), screen = str(result["screen"]), v = result["view"] ?? .null
                guard let player = library.first(where: { str($0["id"]) == pid }) else { mismatches.append("\(pid) missing"); continue }
                let where_ = "\(lang) \(isPro ? "pro" : "free") \(pid) \(disc) \(screen)\(result["key"].map { " " + str($0) } ?? "")"
                func check(_ field: String, _ web: String, _ native: String) {
                    values += 1
                    let n = native.split(separator: "\u{1F}", omittingEmptySubsequences: false).map { domText(String($0)) }.joined(separator: "\u{1F}")
                    if web != n { mismatches.append("\(where_) \(field): web=\(web.prefix(160)) swift=\(n.prefix(160))") }
                }
                let sep = "\u{1F}"
                switch screen {
                case "history", "opponentHistory":
                    let m = PolysciasPlayerJourney.history(player: player, records: records, library: library, isPro: isPro, discipline: disc,
                                                           opponentKey: screen == "opponentHistory" ? str(result["key"]) : nil, language: lang, catalog: catalog, timeZone: zone)
                    check("title", str(v["title"]), m.title); check("titleAria", str(v["titleAria"]), m.title); check("back", str(v["back"]), m.back)
                    check("summaryAria", str(v["summaryAria"]), m.summaryAria)
                    check("summary", arr(v["summary"]).map { "\(str($0["label"]))|\(str($0["value"]))|\(str($0["aria"]))" }.joined(separator: sep), m.summary.map { "\($0.label)|\($0.value)|\($0.aria)" }.joined(separator: sep))
                    check("chips/period/opponentCard/analysis", [v["chips"], v["period"], v["opponentCard"], v["analysisButtons"]].map { PolysciasThreeCushion.jsString($0 ?? .null) }.joined(separator: "|"), "0|0|0|0")
                    check("empty", str(v["empty"]), m.empty ?? "")
                    let groups = arr(v["groups"])
                    check("groups", groups.map { "\(str($0["month"])):\(arr($0["rows"]).count)" }.joined(separator: sep), m.groups.map { "\($0.month):\($0.rows.count)" }.joined(separator: sep))
                    for (gi, g) in groups.enumerated() where gi < m.groups.count {
                        for (ri, r) in arr(g["rows"]).enumerated() where ri < m.groups[gi].rows.count {
                            let x = m.groups[gi].rows[ri]
                            let av = r["avatar"]
                            check("row\(gi).\(ri)", [str(r["id"]), str(r["aria"]), str(r["game"]), str(r["icon"]), str(r["date"]), str(r["race"]), str(r["result"]), "\(bool(r["loss"]))", "\(bool(r["vs"]))",
                                                     av == .null || av == nil ? "-" : "\(str(av?["src"]))|\(str(av?["alt"]))", r["opponent"] == .null ? "-" : str(r["opponent"]),
                                                     arr(r["scores"]).map { "\(str($0["text"]))/\(str($0["cls"]))" }.joined(separator: ","), str(r["open"])].joined(separator: sep),
                                  [x.id, x.aria, x.game, x.icon, x.date, x.race, x.result, "\(x.loss)", "false", x.avatar.map { "\($0.src)|\($0.alt)" } ?? "-", x.opponent ?? "-",
                                   x.scores.map { "\($0.text)/\($0.cls)" }.joined(separator: ","), "›"].joined(separator: sep))
                        }
                    }
                case "rivals":
                    let m = PolysciasPlayerJourney.rivals(player: player, records: records, library: library, isPro: isPro, discipline: disc, language: lang, catalog: catalog)
                    check("head", [str(v["title"]), str(v["back"]), str(v["contextAria"]), str(v["avatar"]?["src"]), str(v["avatar"]?["alt"]), str(v["name"]), str(v["discipline"]), str(v["icon"]), str(v["heading"]), str(v["empty"])].joined(separator: sep),
                          [m.title, m.back, m.contextAria, m.avatar.src, m.avatar.alt, m.name, m.discipline, m.icon, m.heading, m.empty ?? ""].joined(separator: sep))
                    check("rows", arr(v["rows"]).map { [str($0["key"]), str($0["aria"]), str($0["avatar"]?["src"]), str($0["avatar"]?["alt"]), str($0["name"]), arr($0["meta"]).map { str($0) }.joined(separator: ","), str($0["rateLabel"]), str($0["rate"])].joined(separator: "|") }.joined(separator: sep),
                          m.rows.map { [$0.key, $0.aria, $0.avatar.src, $0.avatar.alt, $0.name, $0.meta.joined(separator: ","), $0.rateLabel, $0.rate].joined(separator: "|") }.joined(separator: sep))
                case "trends":
                    let m = PolysciasPlayerJourney.trends(player: player, records: records, isPro: isPro, discipline: disc, language: lang, catalog: catalog, timeZone: zone)
                    check("head", "\(str(v["title"]))|\(str(v["back"]))|\(arr(v["cards"]).count)", "\(m.title)|\(m.back)|\(m.cards.count)")
                    for (ci, c) in arr(v["cards"]).enumerated() where ci < m.cards.count {
                        let x = m.cards[ci]
                        check("card\(ci)", "\(str(c["label"]))|\(str(c["small"]))|\(str(c["latest"]))|\(str(c["empty"]))", "\(x.label)|\(x.small)|\(x.latest)|\(x.empty ?? "")")
                        let ch = c["chart"]
                        if ch == nil || ch == .null { check("chart\(ci)", "none", x.chart == nil ? "none" : "chart"); continue }
                        guard let xc = x.chart else { check("chart\(ci)", "chart", "none"); continue }
                        check("chart\(ci).aria", str(ch?["aria"]), xc.aria)
                        check("chart\(ci).grid", arr(ch?["grid"]).map { str($0) }.joined(separator: ","), xc.grid.joined(separator: ","))
                        check("chart\(ci).y", arr(ch?["yLabels"]).map { "\(str($0["y"]))|\(str($0["text"]))" }.joined(separator: ","), xc.yLabels.map { "\($0.y)|\($0.text)" }.joined(separator: ","))
                        check("chart\(ci).lines", arr(ch?["lines"]).map { str($0) }.joined(separator: sep), xc.lines.joined(separator: sep))
                        check("chart\(ci).points", arr(ch?["points"]).map { "\(str($0["cx"]))|\(str($0["cy"]))|\(str($0["aria"]))|\(str($0["date"]))|\(str($0["value"]))" }.joined(separator: sep),
                              xc.points.map { "\($0.cx)|\($0.cy)|\($0.aria)|\($0.date)|\($0.value)" }.joined(separator: sep))
                        check("chart\(ci).x", arr(ch?["xLabels"]).map { "\(str($0["x"]))|\(str($0["text"]))" }.joined(separator: ","), xc.xLabels.map { "\($0.x)|\($0.text)" }.joined(separator: ","))
                    }
                default: mismatches.append("\(where_) unknown screen")
                }
            }
        }
        XCTAssertEqual(views, 372)
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches / \(values) values in \(views) views:\n" + mismatches.prefix(40).joined(separator: "\n"))
        print("player journey parity: \(views) views, \(values) values, \(mismatches.count) mismatches")
    }
}
