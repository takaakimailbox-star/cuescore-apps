import XCTest
@testable import PolysciasCore

// Gate3 G3B (2026-11-26): the native player hub model against the public Build99 e755 player hub DOM (navigation-phase2-6.js), every library
// player x 6 disciplines x tabs, ja / en / zh-Hans, Pro and Free (tests/fixtures/polyscias-swiftui/player-hub-oracle.json).

final class PolysciasPlayerHubParityTests: XCTestCase {
    typealias J = PolysciasJSONValue

    func testPlayerHubModelMatchesThePublicScreen() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("player-hub-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        XCTAssertEqual(oracle["oracle"]?["indexSha256"], .string("8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c"))
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Tokyo"))
        func str(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsStringOrEmpty($0) } ?? "" }
        func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
        func bool(_ v: J?) -> Bool { v == .bool(true) }
        var views = 0, values = 0
        var mismatches: [String] = []
        for run in arr(oracle["runs"]) {
            let lang = str(run["lang"]), isPro = run["mode"] == .string("pro")
            let records = arr(run["records"]), library = arr(run["library"])
            for result in arr(run["results"]) {
                views += 1
                let pid = str(result["player"]), disc = str(result["discipline"]), tab = str(result["tab"]), v = result["view"] ?? .null
                guard let player = library.first(where: { str($0["id"]) == pid }) else { mismatches.append("\(pid) missing"); continue }
                let m = PolysciasPlayerHub.model(player: player, records: records, library: library, discipline: disc, tab: tab, isPro: isPro,
                                                 language: lang, catalog: catalog, timeZone: zone)
                let where_ = "\(lang) \(isPro ? "pro" : "free") \(pid) \(disc) \(tab)"
                // The oracle's text() collapses JS whitespace (\s, incl. U+3000 / U+00A0) to one space and trims; the same is applied here
                // to the native strings (the catalog keeps the ideographic space the public DOM also contains).
                func domText(_ s: String) -> String {
                    s.replacingOccurrences(of: "[\\s\u{3000}\u{00A0}\u{FEFF}]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
                }
                func check(_ field: String, _ web: String, _ rawNative: String) {
                    values += 1
                    let native = rawNative.split(separator: ";", omittingEmptySubsequences: false).map { $0.split(separator: "|", omittingEmptySubsequences: false).map { domText(String($0)) }.joined(separator: "|") }.joined(separator: ";")
                    if web != native { mismatches.append("\(where_) \(field): web=\(web.prefix(140)) swift=\(native.prefix(140))") }
                }
                check("title", str(v["title"]), m.title); check("action", str(v["action"]), m.action)
                check("avatar", str(v["avatar"]), m.avatar); check("avatarAlt", str(v["avatarAlt"]), m.avatarAlt)
                check("name", str(v["name"]), m.name); check("main", str(v["badgeMain"]), m.badgeMain ?? "")
                check("disciplineAria", str(v["disciplineAria"]), m.disciplineAria); check("tabsAria", str(v["tabsAria"]), m.tabsAria)
                let ds = arr(v["disciplines"])
                check("8-Ball filter", "8ball|8-Ball|assets/icons/games/game-8ball.svg", m.disciplines.first.map { "\($0.id)|\($0.aria)|\($0.icon)" } ?? "")
                let legacy = Array(m.disciplines.dropFirst())
                check("disciplines.count", String(ds.count), String(legacy.count))
                for (i, d) in ds.enumerated() where i < legacy.count {
                    check("d\(i)", "\(str(d["id"]))|\(str(d["aria"]))|\(bool(d["selected"]))|\(str(d["icon"]))", "\(legacy[i].id)|\(legacy[i].aria)|\(legacy[i].selected)|\(legacy[i].icon)")
                }
                let tabs = arr(v["tabs"]); check("tabs.count", String(tabs.count), String(m.tabs.count))
                for (i, x) in tabs.enumerated() where i < m.tabs.count {
                    check("tab\(i)", "\(str(x["key"]))|\(str(x["label"]))|\(bool(x["selected"]))|\(bool(x["badge"]))", "\(m.tabs[i].key)|\(m.tabs[i].label)|\(m.tabs[i].selected)|\(m.tabs[i].proBadge)")
                }
                check("summary", arr(v["summary"]).map { "\(str($0["label"]))=\(str($0["value"]))" }.joined(separator: ";"), m.summary.map { "\($0.label)=\($0.value)" }.joined(separator: ";"))
                check("bests", arr(v["bests"]).map { "\(str($0["match"]))|\(str($0["value"]))|\(str($0["label"]))|\(str($0["small"]))" }.joined(separator: ";"),
                      m.bests.map { "\($0.match)|\($0.value)|\($0.label)|\($0.small)" }.joined(separator: ";"))
                check("locked", arr(v["locked"]).map { "\(str($0["attr"]))|\(str($0["strong"]))|\(str($0["small"]))|\(str($0["badge"]))" }.joined(separator: ";"),
                      m.locked.map { "\($0.attr)|\($0.strong)|\($0.small)|\($0.badge)" }.joined(separator: ";"))
                check("empties", arr(v["empties"]).map { str($0) }.joined(separator: ";"), m.empties.joined(separator: ";"))
                check("headings", arr(v["headings"]).map { "\(str($0["text"]))|\(bool($0["badge"]))" }.joined(separator: ";"), m.headings.map { "\($0.text)|\($0.proBadge)" }.joined(separator: ";"))
                check("matches", arr(v["matches"]).map { "\(str($0["match"]))|\(str($0["date"]))|\(str($0["avatar"]))|\(str($0["avatarAlt"]))|\(str($0["opponent"]))|\(str($0["result"]))|\(bool($0["win"]))|\(str($0["score"]))" }.joined(separator: ";"),
                      m.matches.map { "\($0.match)|\($0.date)|\($0.avatar)|\($0.avatarAlt)|\($0.opponent)|\($0.result)|\($0.win)|\($0.score)" }.joined(separator: ";"))
                check("links", arr(v["links"]).map { "\(str($0["key"]))|\(str($0["strong"]))|\(bool($0["badge"]))|\(str($0["small"]))" }.joined(separator: ";"),
                      m.links.map { "\($0.key)|\($0.strong)|\($0.proBadge)|\($0.small)" }.joined(separator: ";"))
                let now = v["now"]
                check("now", now == .null || now == nil ? "" : "\(str(now?["title"]))|\(str(now?["status"]))|\(str(now?["main"]))|\(str(now?["note"]))",
                      m.now.map { "\($0.title)|\($0.status)|\($0.main)|\($0.note)" } ?? "")
                check("metrics", arr(v["metrics"]).map { "\(str($0["value"]))|\(str($0["label"]))" }.joined(separator: ";"), m.metrics.map { "\($0.value)|\($0.label)" }.joined(separator: ";"))
                let pts = v["points"]
                check("points", pts == .null || pts == nil ? "" : str(pts?["title"]) + ":" + arr(pts?["rows"]).map { "\(str($0["label"]))|\(str($0["text"]))" }.joined(separator: ";"),
                      m.points.map { $0.title + ":" + $0.rows.map { "\($0.label)|\($0.value)" }.joined(separator: ";") } ?? "")
            }
        }
        XCTAssertEqual(views, 360)
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches / \(values) values in \(views) views:\n" + mismatches.prefix(40).joined(separator: "\n"))
        print("player hub parity: \(views) views, \(values) values, \(mismatches.count) mismatches")
    }

    /// Codex Review09: legacy records with invalid date text. The public order (actual e755 recordsForRegisteredPlayer + final recordsFor in
    /// node) is r4, r1, r0, r2, r3; V8 treats a NaN comparator result as 0.
    func testRecordsForPlayerKeepsThePublicOrderWithInvalidDates() throws {
        let player: J = .object(["id": .string("p1"), "name": .string("A")])
        func record(_ id: String, _ ended: String) -> J {
            .object(["id": .string(id), "endedAt": .string(ended), "winner": .number(1), "players": .object([
                "1": .object(["name": .string("A"), "registeredPlayerId": .string("p1")]), "2": .object(["name": .string("B")])])])
        }
        let stored = [record("r0", "2026-11-01T10:00:00.000Z"), record("r1", "2026-11-02T10:00:00.000Z"), record("r2", "bad-a"),
                      record("r3", "bad-b"), record("r4", "2026-11-03T10:00:00.000Z")]
        let ids = PolysciasPlayerHub.records(for: player, in: stored, isPro: true).map { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) }
        XCTAssertEqual(ids, ["r4", "r1", "r0", "r2", "r3"])
    }
}
