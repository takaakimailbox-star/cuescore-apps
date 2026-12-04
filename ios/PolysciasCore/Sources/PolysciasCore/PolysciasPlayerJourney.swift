import Foundation

// Polyscias full-native Gate3 G3B (2026-11-26): the screens the public player hub opens — CueScore Player Journey v2.0 (index.html 29052-29110:
// player match history, results by opponent, opponent match history) after ui-revision-v12.js reviseHistory / reviseRivals, and the trend page
// (ui-revision-v12.js openTrends + analysis-build4.js chart). Checked against tests/fixtures/polyscias-swiftui/player-journey-oracle.json.

public enum PolysciasPlayerJourney {
    public typealias J = PolysciasJSONValue
    typealias Hub = PolysciasPlayerHub
    static func n(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    static func str(_ v: J?) -> String { PolysciasThreeCushion.jsStringOrEmpty(v) }
    static func numberText(_ d: Double) -> String { PolysciasInProgressSnapshot.jsNumberToString(d) }
    static func disciplineLabel(_ id: String) -> String { Hub.disciplines.first { $0.id == id }?.label ?? "Rotation" }
    static func asset(_ id: String) -> String { Hub.disciplines.first { $0.id == id }?.asset ?? "assets/icons/games/game-rotation.svg" }

    /// `timeOf(record)`: new Date(endedAt || playedAt || startedAt || 0) (NaN when invalid).
    static func timeOf(_ r: J) -> Double {
        let raw: J? = truthy(r["endedAt"]) ? r["endedAt"] : truthy(r["playedAt"]) ? r["playedAt"] : truthy(r["startedAt"]) ? r["startedAt"] : .number(0)
        return Hub.jsDate(raw)
    }
    /// The journey's `records(p)`: recordsForRegisteredPlayer with a side, newest first by timeOf (NaN compares equal, as in V8).
    public static func records(for player: J, in stored: [J], isPro: Bool) -> [J] {
        Hub.v8Sort(Hub.registeredRecords(for: player, in: stored, isPro: isPro).filter { Hub.side($0, player) != 0 }) { a, b in timeOf(b) - timeOf(a) }
    }
    static func winnerSide(_ r: J) -> Int {
        let v: J? = truthy(r["winner"]) ? r["winner"] : truthy(r["winnerSide"]) ? r["winnerSide"] : truthy(r["result"]?["winnerSide"]) ? r["result"]?["winnerSide"] : .number(0)
        let d = PolysciasThreeCushion.orZero(n(v)); return d == 1 ? 1 : d == 2 ? 2 : (d == 0 ? 0 : -1)
    }
    struct Stats { var games: Int; var resolved: Int; var wins: Int; var losses: Int; var rate: Double? }
    static func stats(_ items: [J], _ player: J) -> Stats {
        let resolved = items.filter { [1, 2].contains(winnerSide($0)) }
        let wins = resolved.filter { winnerSide($0) == Hub.side($0, player) }.count
        return Stats(games: items.count, resolved: resolved.count, wins: wins, losses: max(0, resolved.count - wins), rate: resolved.isEmpty ? nil : Double(wins) / Double(resolved.count) * 100)
    }
    static func rateText(_ v: Double?) -> String { v.map { PolysciasMatchDetail.toFixed($0, 1) + "%" } ?? "—" }
    /// `historicalPlayerProfileV1(data, library)`: the registered player, else the record side with the default avatar.
    static func profile(_ data: J?, library: [J]) -> J {
        let source: J = { if case .object? = data { return data! }; return .object([:]) }()
        let rid = PolysciasJS.trim(str(source["registeredPlayerId"]))
        let name = PolysciasJS.identityLower(PolysciasJS.trim(str(source["name"])))
        let registered = rid.isEmpty ? library.first { PolysciasJS.identityLower(PolysciasJS.trim(str($0["name"]))) == name } : library.first { PolysciasJS.trim(str($0["id"])) == rid }
        if let registered { return registered }
        guard case .object(var o) = source else { return source }
        o["avatar"] = .object(["type": .string("default"), "id": .string(PolysciasPlayerLibrary.defaultAvatarId)])
        return .object(o)
    }
    static func opponentRaw(_ r: J, _ s: Int) -> J { s != 0 ? (r["players"]?[s == 1 ? "2" : "1"] ?? .object([:])) : .object([:]) }
    static func keyOf(_ raw: J) -> String { truthy(raw["registeredPlayerId"]) ? str(raw["registeredPlayerId"]) : str(raw["name"]) }
    static func scoreOf(_ r: J, _ s: Int) -> Double { PolysciasThreeCushion.orZero(n(Hub.nullish(r["players"]?[String(s)]?["score"], Hub.nullish(r["finalScore"]?[String(s)], .number(0))))) }
    static func raceOf(_ r: J) -> String {
        let g1 = PolysciasThreeCushion.orZero(n(r["players"]?["1"]?["goal"])), g2 = PolysciasThreeCushion.orZero(n(r["players"]?["2"]?["goal"]))
        if g1 == 0 && g2 == 0 { return "" }
        return g1 != 0 && g2 != 0 && g1 != g2 ? "Race to \(numberText(g1)) / \(numberText(g2))" : "Race to \(numberText(g1 != 0 ? g1 : g2))"
    }

    public struct Avatar: Equatable { public var src: String; public var alt: String }
    public struct SummaryItem: Equatable { public var label: String; public var value: String; public var aria: String }
    public struct HistoryRow: Equatable {
        public var id: String, aria: String, game: String, icon: String, date: String, race: String, result: String, loss: Bool
        public var avatar: Avatar?, opponent: String?, scores: [(text: String, cls: String)]
        public static func == (l: HistoryRow, r: HistoryRow) -> Bool {
            l.id == r.id && l.aria == r.aria && l.game == r.game && l.icon == r.icon && l.date == r.date && l.race == r.race && l.result == r.result && l.loss == r.loss
                && l.avatar == r.avatar && l.opponent == r.opponent && l.scores.map { "\($0.text)|\($0.cls)" } == r.scores.map { "\($0.text)|\($0.cls)" }
        }
    }
    public struct HistoryModel: Equatable {
        public var title = "", back = "", summaryAria = "", summary: [SummaryItem] = [], groups: [(month: String, rows: [HistoryRow])] = [], empty: String?
        public static func == (l: HistoryModel, r: HistoryModel) -> Bool {
            l.title == r.title && l.back == r.back && l.summaryAria == r.summaryAria && l.summary == r.summary && l.empty == r.empty
                && l.groups.map(\.month) == r.groups.map(\.month) && l.groups.map(\.rows) == r.groups.map(\.rows)
        }
    }

    /// Player match history opened from the hub (discipline fixed) or from an opponent row (`opponentKey`, discipline fixed, opponent fixed).
    public static func history(player: J, records stored: [J], library: [J], isPro: Bool, discipline: String, opponentKey: String? = nil,
                               language: String, catalog: PolysciasCatalog, timeZone: TimeZone = .current) -> HistoryModel {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        let all = records(for: player, in: stored, isPro: isPro)
        var items = all.filter { Hub.analysisDiscipline($0) == discipline }
        var selectedOpponent: J?
        if let key = opponentKey {
            let groups = rivalGroups(all, player, library: library)
            selectedOpponent = groups.first { $0.key == key }?.opponent
            items = items.filter { keyOf(opponentRaw($0, Hub.side($0, player))) == key }
        }
        let st = stats(items, player)
        var m = HistoryModel()
        let label = disciplineLabel(discipline)
        if let key = opponentKey {
            _ = key
            let oname = truthy(selectedOpponent?["name"]) ? str(selectedOpponent?["name"]) : t("p3.b448aa33")
            m.title = selectedOpponent != nil ? t("p3.d25c64b5", ["p": oname, "label": label, "count": label]) : t("p3.9c30ceac", ["name": str(player["name"])])
        } else {
            m.title = t("p3.ecef9277", ["label": label])
        }
        m.back = t("p3.60a1005b")
        m.summaryAria = t("p3.98d1e3d9")
        let wl = st.resolved > 0 ? t("p3.67723116", ["wins": String(st.wins), "losses": String(st.losses)]) : "—"
        m.summary = [SummaryItem(label: t("p3.3573405f"), value: String(st.games), aria: t("p3.4eedd0dd", ["games": String(st.games)])),
                     SummaryItem(label: t("p3.0c8bd857"), value: wl, aria: t("p3.436820ed", ["p": st.resolved > 0 ? wl : t("p3.e26ff755")])),
                     SummaryItem(label: t("p3.bab1876f"), value: rateText(st.rate), aria: t("p3.b7330965", ["p": rateText(st.rate)]))]
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        for r in items {
            let time = timeOf(r)
            let month: String = {
                guard time.isFinite else { return t("p3.6b344146") }
                let c = calendar.dateComponents([.year, .month], from: Date(timeIntervalSince1970: time / 1000))
                return t("p3.4ff977be", ["getFullYear": String(c.year ?? 0), "p": String(c.month ?? 0)])
            }()
            let s = Hub.side(r, player), o = profile(opponentRaw(r, s), library: library), d = Hub.analysisDiscipline(r), win = winnerSide(r) == s
            let oname = truthy(o["name"]) ? str(o["name"]) : t("p3.b448aa33")
            let date = time.isFinite ? PolysciasDateFormat.format(Date(timeIntervalSince1970: time / 1000), "md-w-sp-hm", language: language, timeZone: timeZone) : t("p3.6b344146")
            let row = HistoryRow(id: Hub.idText(r["id"]), aria: t("p3.e97202a3", ["p": disciplineLabel(d), "p2": oname]) + t("p3.989a1a74"), game: disciplineLabel(d), icon: asset(d), date: date,
                                 race: raceOf(r), result: win ? t("p3.2c8bd192") : t("p3.0e371a7b"), loss: !win,
                                 avatar: opponentKey == nil ? Avatar(src: PolysciasPlayerLibrary.avatarSource(o), alt: Hub.avatarAlt(o, language: language, t: t)) : nil,
                                 opponent: opponentKey == nil ? oname : nil,
                                 scores: [(numberText(scoreOf(r, s)), win ? "winner" : "loser"), (numberText(scoreOf(r, s == 1 ? 2 : 1)), win ? "loser" : "winner")])
            if let last = m.groups.indices.last, m.groups[last].month == month { m.groups[last].rows.append(row) }
            else if let index = m.groups.firstIndex(where: { $0.month == month }) { m.groups[index].rows.append(row) }
            else { m.groups.append((month, [row])) }
        }
        if items.isEmpty { m.empty = t("p3.9fa9885d") }
        return m
    }

    struct Group { var key: String; var opponent: J; var items: [J] }
    static func rivalGroups(_ items: [J], _ player: J, library: [J]) -> [Group] {
        var groups: [Group] = []
        for r in items {
            let s = Hub.side(r, player); guard s != 0 else { continue }
            let raw = opponentRaw(r, s), key = keyOf(raw); guard !key.isEmpty else { continue }
            if let i = groups.firstIndex(where: { $0.key == key }) { groups[i].items.append(r) } else { groups.append(Group(key: key, opponent: profile(raw, library: library), items: [r])) }
        }
        return groups
    }

    public struct RivalRow: Equatable { public var key: String, aria: String, avatar: Avatar, name: String, meta: [String], rateLabel: String, rate: String }
    public struct RivalsModel: Equatable {
        public var title = "", back = "", contextAria = "", avatar = Avatar(src: "", alt: ""), name = "", discipline = "", icon = "", heading = "", rows: [RivalRow] = [], empty: String?
    }

    /// Results by opponent (renderRivals + reviseRivals: rows ordered by the latest match with that opponent, then key).
    public static func rivals(player: J, records stored: [J], library: [J], isPro: Bool, discipline: String, language: String, catalog: PolysciasCatalog) -> RivalsModel {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        let filtered = records(for: player, in: stored, isPro: isPro).filter { Hub.analysisDiscipline($0) == discipline }
        let groups = rivalGroups(filtered, player, library: library)
        var latest: [String: Double] = [:]
        for r in Hub.registeredRecords(for: player, in: stored, isPro: isPro) where Hub.analysisDiscipline(r) == discipline {
            let s = Hub.side(r, player)
            let raw = r["players"]?[s == 1 ? "2" : "1"] ?? .object([:])
            let key = keyOf(raw)
            let tv = timeOf(r); let time = tv.isFinite && tv != 0 ? tv : 0
            latest[key] = max(latest[key] ?? 0, time)
        }
        let ordered = groups.sorted { a, b in
            let la = latest[a.key] ?? 0, lb = latest[b.key] ?? 0
            if la != lb { return la > lb }
            return PolysciasJS.localeCompare(a.key, b.key, numeric: true) < 0
        }
        let label = disciplineLabel(discipline)
        var m = RivalsModel()
        m.title = t("p3.683549f7"); m.back = t("p3.60a1005b")
        m.name = str(player["name"]); m.discipline = label; m.icon = asset(discipline)
        m.contextAria = t("p3.b53a7134", ["p": truthy(player["name"]) ? str(player["name"]) : "Player", "p2": label])
        m.avatar = Avatar(src: PolysciasPlayerLibrary.avatarSource(player), alt: Hub.avatarAlt(player, language: language, t: t))
        m.heading = t("p3.b448aa33")
        m.rows = ordered.map { g in
            let s = stats(g.items, player), name = truthy(g.opponent["name"]) ? str(g.opponent["name"]) : t("p3.b448aa33")
            return RivalRow(key: g.key, aria: t("p3.a8545ecb", ["p": name, "p2": label, "count": label]), avatar: Avatar(src: PolysciasPlayerLibrary.avatarSource(g.opponent), alt: Hub.avatarAlt(g.opponent, language: language, t: t)),
                            name: name, meta: [t("p3.2a6cdf39", ["games": String(s.games), "count": String(s.games)]), s.resolved > 0 ? t("p3.f3a01e79", ["wins": String(s.wins), "losses": String(s.losses)]) : t("p3.b597d966")],
                            rateLabel: t("p3.bab1876f"), rate: rateText(s.rate))
        }
        if groups.isEmpty { m.empty = t("p3.21cf867d") }
        return m
    }

    // MARK: Trends (ui-revision-v12 openTrends + analysis-build4 chart)

    public struct ChartPoint: Equatable { public var cx: String, cy: String, aria: String, date: String, value: String }
    public struct TrendChart: Equatable {
        public var aria = "", grid: [String] = [], yLabels: [(y: String, text: String)] = [], lines: [String] = [], points: [ChartPoint] = [], xLabels: [(x: String, text: String)] = []
        public var gridValues: [Double] = [], lineValues: [[(x: Double, y: Double)]] = [], pointValues: [(x: Double, y: Double)] = []
        public static func == (l: TrendChart, r: TrendChart) -> Bool {
            l.aria == r.aria && l.grid == r.grid && l.yLabels.map { "\($0.y)|\($0.text)" } == r.yLabels.map { "\($0.y)|\($0.text)" } && l.lines == r.lines && l.points == r.points
                && l.xLabels.map { "\($0.x)|\($0.text)" } == r.xLabels.map { "\($0.x)|\($0.text)" }
        }
    }
    public struct TrendCard: Equatable { public var key: String, label: String, small: String, latest: String, empty: String?, chart: TrendChart? }
    public struct TrendsModel: Equatable { public var title = "", back = "", cards: [TrendCard] = [] }
    public static let chartWidth = 620.0, chartHeight = 190.0
    static let trendOrder: [String: [String]] = ["9ball": ["winRate", "shotRate", "breakInRate", "masuwariRate"], "10ball": ["winRate", "shotRate", "breakInRate", "masuwariRate"],
                                                 "rotation": ["winRate", "shotRate", "breakInRate", "highRun"], "straightPool": ["winRate", "average", "highRun"],
                                                 "jpa9": ["winRate", "average", "breakInRate", "highRun"], "threeCushion": ["winRate", "average", "highRun"]]

    public static func trends(player: J, records stored: [J], isPro: Bool, discipline: String, language: String, catalog: PolysciasCatalog, timeZone: TimeZone = .current) -> TrendsModel {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        let records = Hub.v8Sort(Hub.registeredRecords(for: player, in: stored, isPro: isPro).filter { Hub.analysisDiscipline($0) == discipline }) { a, b in timeOf(a) - timeOf(b) }
        var m = TrendsModel()
        m.title = t("p3.61a33b00", ["label": disciplineLabel(discipline)]); m.back = t("p3.923d9e58")
        let rawDates = records.map { r -> String in
            let time = timeOf(r)
            return time.isFinite ? PolysciasDateFormat.format(Date(timeIntervalSince1970: time / 1000), "md", language: language, timeZone: timeZone) : t("p3.6b344146")
        }
        var totals: [String: Int] = [:]; rawDates.forEach { totals[$0, default: 0] += 1 }
        var seen: [String: Int] = [:]
        let marks = ["①", "②", "③", "④", "⑤"]
        let dates = rawDates.map { date -> String in
            seen[date, default: 0] += 1
            let k = seen[date]!
            return (totals[date] ?? 0) > 1 ? date + (k <= marks.count ? marks[k - 1] : "(\(k))") : date
        }
        for key in trendOrder[discipline] ?? ["winRate"] {
            let values: [Double?] = records.indices.map { i in Hub.aggregate(Array(records[0...i]), player: player).value(key) }
            let latest = values.reversed().first { $0 != nil && $0!.isFinite } ?? nil
            let chartModel = chart(values.map { $0 ?? .nan }, key: key, dates: dates, t: t)
            m.cards.append(TrendCard(key: key, label: t(Hub.labelKeys[key]!), small: records.isEmpty ? t("p3.e63fcd05") : t("p3.d8d0de1a", ["length": String(records.count), "count": String(records.count)]),
                                     latest: Hub.fmt(key, latest), empty: chartModel == nil ? t("p3.648653de") : nil, chart: chartModel))
        }
        return m
    }

    static func chart(_ values: [Double], key: String, dates: [String], t: (String, [String: String]) -> String) -> TrendChart? {
        let finite = values.filter { $0.isFinite }
        guard !finite.isEmpty else { return nil }
        let percent = ["winRate", "shotRate", "breakInRate", "masuwariRate"].contains(key)
        let rawMin = finite.min()!, rawMax = finite.max()!
        let minV = percent ? 0 : Swift.min(0, rawMin), maxV = percent ? 100 : Swift.max(1, rawMax), range = Swift.max(1, maxV - minV)
        let w = chartWidth, h = chartHeight, left = 48.0, right = 48.0, top = 16.0, bottom = 38.0
        func x(_ i: Int) -> Double { values.count == 1 ? w / 2 : left + Double(i) * (w - left - right) / Double(values.count - 1) }
        func y(_ v: Double) -> Double { h - bottom - ((v - minV) / range) * (h - top - bottom) }
        let ticks = percent ? [100.0, 75, 50, 25, 0] : [maxV, (maxV + minV) / 2, minV]
        let labelEvery = Swift.max(1, Int((Double(values.count) / 5).rounded(.up)))
        var c = TrendChart()
        c.aria = t("p3.79eac287", ["p": t(Hub.labelKeys[key]!, [:])])
        c.gridValues = ticks.map(y)
        c.grid = ticks.map { numberText(y($0)) }
        c.yLabels = ticks.map { (numberText(y($0) + 4), percent ? numberText(Hub.jsRound($0)) + "%" : numberText(Hub.jsRound($0 * 100) / 100)) }
        var current: [(Double, Double)] = []
        for (i, v) in values.enumerated() {
            if v.isFinite { current.append((x(i), y(v))) } else if !current.isEmpty { c.lineValues.append(current.map { (x: $0.0, y: $0.1) }); current = [] }
        }
        if !current.isEmpty { c.lineValues.append(current.map { (x: $0.0, y: $0.1) }) }
        c.lines = c.lineValues.map { $0.map { numberText($0.x) + "," + numberText($0.y) }.joined(separator: " ") }
        for (i, v) in values.enumerated() where v.isFinite {
            let text = Hub.fmt(key, v)
            c.points.append(ChartPoint(cx: numberText(x(i)), cy: numberText(y(v)), aria: "\(dates[i]) \(text)", date: dates[i], value: text))
            c.pointValues.append((x(i), y(v)))
            if i == 0 || i == values.count - 1 || i % labelEvery == 0 { c.xLabels.append((numberText(x(i)), dates[i])) }
        }
        return c
    }
}
