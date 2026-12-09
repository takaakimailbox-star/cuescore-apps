import Foundation

// Polyscias full-native Gate3 G3B (2026-11-26): the public Build99 player screen reached by a tap (Players -> "Show info" -> the player hub of
// navigation-phase2-6.js, which replaces the Build6 / openPlayerStats body on every render). Model = what the hub shows for one player,
// discipline and tab: profile, 6 discipline tabs, Stats / Matches / Analysis, with the Build4 metrics (analytics-build4-metrics.js aggregate /
// bests), recordsForRegisteredPlayer (Free: newest 20 eligible records), savedPlayerMetricsV113, analyticsCompletedTurns and the analysis-context
// discipline. Checked against tests/fixtures/polyscias-swiftui/player-hub-oracle.json (public DOM).

public enum PolysciasPlayerHub {
    public typealias J = PolysciasJSONValue
    static func n(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    static func str(_ v: J?) -> String { PolysciasThreeCushion.jsStringOrEmpty(v) }
    static func array(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    static func nullish(_ a: J?, _ b: @autoclosure () -> J?) -> J? { if let a, a != .null { return a }; return b() }
    static func finite(_ v: J?) -> Bool { n(v).isFinite }
    static func jsRound(_ d: Double) -> Double { (d + 0.5).rounded(.down) }
    static func numberText(_ d: Double) -> String { PolysciasInProgressSnapshot.jsNumberToString(d) }

    public static let disciplines: [(id: String, label: String, asset: String)] = [
        ("8ball", "8-Ball", "assets/icons/games/game-8ball.svg"), ("9ball", "9-Ball", "assets/icons/games/game-9ball.svg"), ("10ball", "10-Ball", "assets/icons/games/game-10ball.svg"),
        ("rotation", "Rotation", "assets/icons/games/game-rotation.svg"), ("straightPool", "14-1", "assets/icons/games/game-14-1.svg"),
        ("jpa9", "JPA 9-Ball", "assets/icons/games/game-jpa-9ball.svg"), ("threeCushion", "3 Cushion", "assets/icons/games/game-3cushion.svg")]
    static let metricKeys: [String: [String]] = ["9ball": ["shotRate", "breakInRate", "masuwariRate"], "10ball": ["shotRate", "breakInRate", "masuwariRate"],
                                                 "rotation": ["shotRate", "breakInRate", "highRun"], "jpa9": ["average", "breakInRate", "highRun"],
                                                 "straightPool": ["average", "highRun"], "threeCushion": ["average", "highRun"]]
    static let labelKeys = ["winRate": "p3.bab1876f", "shotRate": "p3.274e5e0c", "breakInRate": "p3.535112ba", "masuwariRate": "p3.991f3795", "average": "p3.d247b2e7", "highRun": "p3.761345d1"]
    static let bestLabelKeys = ["shotRate": "p3.0cb79ad2", "breakInRate": "p3.efe3b953", "masuwariRate": "p3.f2a866da", "masuwariCount": "p3.c4fa5775", "breakPocketCount": "p3.e3861823",
                                "breakScore": "p3.fd906f8d", "highRun": "p3.1badb93c", "score": "p3.176c82bc", "average": "p3.f92ff052", "leastWinningInnings": "p3.97184347"]

    // MARK: Record helpers (index.html / analysis context)

    /// `new Date(value).getTime()` (NaN when invalid; undefined -> NaN, null -> 0).
    static func jsDate(_ v: J?) -> Double {
        guard let v else { return .nan }
        switch v {
        case .array, .object: return .nan
        default: return PolysciasJS.dateTime(PolysciasRecordSummaries.scalar(v)) ?? .nan
        }
    }
    /// `dateValue(record)`: endedAt || playedAt || startedAt || 0, invalid -> 0.
    static func dateValue(_ r: J) -> Double {
        let raw: J? = truthy(r["endedAt"]) ? r["endedAt"] : truthy(r["playedAt"]) ? r["playedAt"] : truthy(r["startedAt"]) ? r["startedAt"] : .number(0)
        let t = jsDate(raw); return t.isFinite && t != 0 ? t : 0
    }
    /// CueScoreAnalysisV2Context.discipline(record).
    public static func analysisDiscipline(_ r: J) -> String {
        let source: J? = truthy(r["gameType"]) ? r["gameType"] : truthy(r["disciplineId"]) ? r["disciplineId"] : truthy(r["rulesEngine"]?["ruleId"]) ? r["rulesEngine"]?["ruleId"] : truthy(r["ruleId"]) ? r["ruleId"] : .string("rotation")
        let raw = str(source).precomposedStringWithCompatibilityMapping.lowercased().replacingOccurrences(of: "[\\s_.-]", with: "", options: .regularExpression)
        if ["8ball", "eightball", "8"].contains(raw) { return "8ball" }
        if ["9ball", "nineball", "nine", "9"].contains(raw) { return "9ball" }
        if ["10ball", "tenball", "ten", "10"].contains(raw) { return "10ball" }
        if ["jpa9", "jpa9ball", "jpanineball"].contains(raw) { return "jpa9" }
        if ["straightpool", "141", "14", "fourteenone"].contains(raw) { return "straightPool" }
        if ["threecushion", "3cushion", "3c", "carom"].contains(raw) { return "threeCushion" }
        return "rotation"
    }
    static func idText(_ v: J?) -> String { guard let v, v != .null else { return "" }; return PolysciasThreeCushion.jsString(v) }
    static func identity(_ v: J?) -> String { PolysciasJS.identityLower(PolysciasJS.trim(truthy(v) ? PolysciasThreeCushion.jsString(v!) : "")) }
    /// `playerSideInRecord(record, player)` (0 when not in the record).
    public static func side(_ r: J, _ player: J) -> Int {
        let p1 = r["players"]?["1"] ?? .object([:]), p2 = r["players"]?["2"] ?? .object([:])
        let pid = truthy(player["id"]) ? PolysciasThreeCushion.jsString(player["id"]!) : ""
        if !pid.isEmpty && str(p1["registeredPlayerId"]) == pid { return 1 }
        if !pid.isEmpty && str(p2["registeredPlayerId"]) == pid { return 2 }
        let name = identity(player["name"])
        func legacy(_ s: J) -> Bool { PolysciasJS.trim(str(s["registeredPlayerId"])).isEmpty && identity(s["name"]) == name }
        if legacy(p1) { return 1 }
        if legacy(p2) { return 2 }
        return 0
    }
    /// `won(record, side)`.
    static func won(_ r: J, _ s: Int) -> Bool {
        let v: J? = truthy(r["winner"]) ? r["winner"] : truthy(r["winnerSide"]) ? r["winnerSide"] : truthy(r["result"]?["winnerSide"]) ? r["result"]?["winnerSide"] : .number(0)
        return n(v) == Double(s)
    }
    struct Metric { var score: Double, pocketCount: Double, misses: Double, maxRun: Double, fouls: Double }
    /// `savedPlayerMetricsV113(record, side)` (the fields the hub reads).
    static func metric(_ r: J, _ s: Int) -> Metric {
        let own = r["players"]?[String(s)] ?? .object([:])
        func nonNeg(_ v: J?) -> Double { max(0, PolysciasThreeCushion.orZero(n(v))) }
        return Metric(score: nonNeg(own["score"]), pocketCount: nonNeg(own["pocketCount"]), misses: nonNeg(own["misses"]), maxRun: nonNeg(own["maxRun"]), fouls: nonNeg(own["fouls"]))
    }
    /// `analyticsCompletedTurns(record, side)`.
    static func completedTurns(_ r: J, _ s: Int) -> Double {
        let stored = n(r["players"]?[String(s)]?["completedTurns"])
        if stored.isFinite && stored > 0 { return stored }
        let isJPA = analysisDiscipline(r) == "jpa9"
        var turns = Set<String>()
        for e in array(r["eventLog"]?["events"]) {
            guard ["break_result", "ball_pocketed", "safety", "foul", "player_switch"].contains(str(e["sourceType"])) else { continue }
            guard n(nullish(e["data"]?["fromPlayer"], e["player"])) == Double(s) else { continue }
            let inning = n(nullish(e["data"]?["inningBefore"], nullish(e["inningNumber"], e["data"]?["inning"])))
            guard inning.isFinite, inning.rounded(.towardZero) == inning, inning >= 1 else { continue }
            let rack = isJPA ? max(1, PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], e["data"]?["rack"])), 1)) : 1
            turns.insert(numberText(rack) + ":" + numberText(inning))
        }
        return Double(turns.count)
    }

    /// V8 Array.prototype.sort for arrays shorter than 64 (one run + binary insertion). V8 turns a NaN comparator result into 0
    /// (equality) before using it (Codex Review09: the earlier run test kept a descending run going on NaN).
    static func v8Sort<T>(_ input: [T], _ rawCompare: (T, T) -> Double) -> [T] {
        func compare(_ x: T, _ y: T) -> Double { let c = rawCompare(x, y); return c.isNaN ? 0 : c }
        var a = input
        let count = a.count
        guard count >= 2 else { return a }
        guard count < 64 else { return stableSort(a) { let c = compare($0, $1); return c < 0 ? -1 : c > 0 ? 1 : 0 } }
        var run = 2
        let descending = compare(a[1], a[0]) < 0
        var previous = a[1]
        var i = 2
        while i < count {
            let order = compare(a[i], previous)
            if descending ? order >= 0 : order < 0 { break }
            previous = a[i]; run += 1; i += 1
        }
        if descending { a[0..<run].reverse() }
        for start in run..<count {
            var left = 0, right = start
            let pivot = a[start]
            while left < right {
                let mid = left + ((right - left) >> 1)
                if compare(pivot, a[mid]) < 0 { right = mid } else { left = mid + 1 }
            }
            var p = start
            while p > left { a[p] = a[p - 1]; p -= 1 }
            a[left] = pivot
        }
        return a
    }

    /// The hub's `recordsFor(player)`: recordsForRegisteredPlayer (eligible records, Free = newest 20) with a side, newest first.
    public static func records(for player: J, in stored: [J], isPro: Bool) -> [J] {
        v8Sort(registeredRecords(for: player, in: stored, isPro: isPro).filter { side($0, player) != 0 }) { a, b in dateValue(b) - dateValue(a) }
    }

    /// `recordsForRegisteredPlayer(player)`: eligible records (Free = newest 20) of the player (registered id, else legacy name), sorted by
    /// `new Date(endedAt || playedAt)` newest first.
    public static func registeredRecords(for player: J, in stored: [J], isPro: Bool) -> [J] {
        let summaries = stored.map { PolysciasRecordSummaries.summary($0, withDate: false, language: "en", timeZone: TimeZone(identifier: "UTC")!) }
        let indices = Array(stored.indices)
        let eligible: [Int] = isPro ? indices : Array(stableSort(indices) { PolysciasRecordPolicy.stableNewestComparator(summaries[$0], summaries[$1]) }.prefix(PolysciasRecordPolicy.freeLimit))
        let pid = PolysciasJS.trim(truthy(player["id"]) ? PolysciasThreeCushion.jsString(player["id"]!) : "")
        let name = identity(player["name"])
        func matches(_ s: J?) -> Bool {
            let registered = PolysciasJS.trim(str(s?["registeredPlayerId"]))
            if !registered.isEmpty { return registered == pid }
            return identity(s?["name"]) == name
        }
        let matched = eligible.map { stored[$0] }.filter { matches($0["players"]?["1"]) || matches($0["players"]?["2"]) }
        func listTime(_ r: J) -> Double { jsDate(truthy(r["endedAt"]) ? r["endedAt"] : r["playedAt"]) }
        return v8Sort(matched) { a, b in listTime(b) - listTime(a) }
    }

    // MARK: Build4 metrics (analytics-build4-metrics.js)

    static func value(_ e: J, _ key: String) -> J? { nullish(e["data"]?[key], e[key]) }
    static func eventType(_ e: J) -> String {
        let raw: J? = truthy(e["sourceType"]) ? e["sourceType"] : truthy(e["type"]) ? e["type"] : nil
        return str(raw).precomposedStringWithCompatibilityMapping.lowercased()
    }
    static func eventPlayer(_ e: J) -> Double { n(nullish(value(e, "breakPlayer"), nullish(value(e, "player"), value(e, "fromPlayer")))) }
    static func eventPlayers(_ e: J) -> [Double] { ["breakPlayer", "player", "fromPlayer", "toPlayer"].map { n(value(e, $0)) }.filter { $0 == 1 || $0 == 2 } }
    static func rackOf(_ e: J) -> Double { max(1, PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], value(e, "rack"))), 1)) }
    static func commonEvents(_ r: J) -> [J] { array(r["eventLog"]?["events"]) }
    static func detailedEvents(_ r: J) -> [J] { let c = commonEvents(r); return c.isEmpty ? array(r["analysis"]?["events"]) : c }
    static func percent(_ num: Double, _ den: Double) -> Double? { den > 0 ? num / den * 100 : nil }
    static let breakDisciplines: Set<String> = ["9ball", "10ball", "rotation", "jpa9"]
    static let foulKeys = ["foul", "scratch", "breakFoul", "illegalBreak", "preBreakFoul", "breakFailed"]

    static func isBreakEventEligible(_ e: J) -> Bool {
        guard eventType(e) == "break_result" else { return false }
        let p = eventPlayer(e); guard p == 1 || p == 2 else { return false }
        let balls = value(e, "pocketedBalls"), count = value(e, "pocketCount")
        var isArray = false; if case .array? = balls { isArray = true }
        let pocketEvidence = isArray || finite(count)
        var decision = ["scratch", "breakFoul", "illegalBreak", "preBreakFoul", "breakFailed", "foul"].contains { if case .bool? = value(e, $0) { return true }; return false }
        if !decision { decision = str(value(e, "schemaVersion")).hasPrefix("break-") }
        return pocketEvidence && decision
    }
    struct Rate { var eligible: Bool; var numerator: Double; var denominator: Double; var rate: Double? }
    static func breakIn(_ r: J, _ s: Int, _ disc: String) -> Rate {
        let no = Rate(eligible: false, numerator: 0, denominator: 0, rate: nil)
        guard breakDisciplines.contains(disc) else { return no }
        let events = detailedEvents(r).filter { eventType($0) == "break_result" && eventPlayer($0) == Double(s) }
        let eligible = events.filter(isBreakEventEligible)
        guard !eligible.isEmpty, eligible.count == events.count else { return no }
        let num = Double(eligible.filter { e in
            let balls = value(e, "pocketedBalls")
            let pc: Double = { if case .array(let a)? = balls { return Double(a.count) }; return PolysciasThreeCushion.orZero(n(value(e, "pocketCount"))) }()
            return pc > 0 && !foulKeys.contains { truthy(value(e, $0)) }
        }.count)
        return Rate(eligible: true, numerator: num, denominator: Double(eligible.count), rate: percent(num, Double(eligible.count)))
    }
    static func breakBest(_ r: J, _ s: Int, _ disc: String) -> (eligible: Bool, pocketCount: Double?, score: Double?) {
        guard breakDisciplines.contains(disc) else { return (false, nil, nil) }
        let events = detailedEvents(r).filter { eventType($0) == "break_result" && eventPlayer($0) == Double(s) }
        let eligible = events.filter(isBreakEventEligible)
        guard !eligible.isEmpty, eligible.count == events.count else { return (false, nil, nil) }
        let legal = eligible.filter { e in !foulKeys.contains { truthy(value(e, $0)) } }
        guard !legal.isEmpty else { return (true, nil, nil) }
        var pocketCount: Double?, score: Double?
        for e in legal {
            let balls = value(e, "pocketedBalls")
            let count: Double = { if case .array(let a)? = balls { return Double(a.count) }; return n(value(e, "pocketCount")) }()
            if count.isFinite && count > 0 { pocketCount = max(pocketCount ?? 0, count) }
            if disc == "rotation", case .array(let list)? = balls {
                var seen: [Double] = []
                for b in list.map({ n($0) }) where !seen.contains(where: { $0 == b || ($0.isNaN && b.isNaN) }) { seen.append(b) }
                let valid = seen.filter { $0.isFinite && $0.rounded(.towardZero) == $0 && $0 >= 1 && $0 <= 15 }
                if valid.count == list.count && !valid.isEmpty { score = max(score ?? 0, valid.reduce(0, +)) }
            }
        }
        return (true, pocketCount, score)
    }
    static func masuwari(_ r: J, _ s: Int, _ disc: String) -> Rate {
        let no = Rate(eligible: false, numerator: 0, denominator: 0, rate: nil)
        guard disc == "9ball" || disc == "10ball" else { return no }
        let events = commonEvents(r); guard !events.isEmpty else { return no }
        func unique(_ values: [Double]) -> [Double] { var out: [Double] = []; for v in values where !out.contains(v) { out.append(v) }; return out }
        let completed = unique(events.filter { eventType($0) == "rack_end" }.map(rackOf))
        guard !completed.isEmpty else { return no }
        let breaks = events.filter { eventType($0) == "break_result" }
        let breakRacks = unique(breaks.map(rackOf))
        let ledger = completed.count == breakRacks.count && completed.allSatisfy { rack in
            breakRacks.contains(rack) && breaks.filter { rackOf($0) == rack }.count == 1 && isBreakEventEligible(breaks.first { rackOf($0) == rack }!)
        }
        guard ledger else { return no }
        let den = Double(completed.filter { rack in breaks.first { rackOf($0) == rack }.map(eventPlayer) == Double(s) }.count)
        guard den > 0 else { return no }
        let counts = PolysciasMatchDetail.masuwari(r)
        let num = max(0, Double(s < counts.count ? counts[s] : 0))
        guard num <= den else { return no }
        return Rate(eligible: true, numerator: num, denominator: den, rate: percent(num, den))
    }
    static func shot(_ m: Metric) -> Rate {
        m.pocketCount + m.misses > 0 ? Rate(eligible: true, numerator: m.pocketCount, denominator: m.pocketCount + m.misses, rate: percent(m.pocketCount, m.pocketCount + m.misses))
            : Rate(eligible: false, numerator: 0, denominator: 0, rate: nil)
    }
    static func average(_ m: Metric, _ turns: Double) -> Rate {
        turns > 0 ? Rate(eligible: true, numerator: m.score, denominator: turns, rate: m.score / turns) : Rate(eligible: false, numerator: 0, denominator: 0, rate: nil)
    }

    public struct Aggregate: Equatable {
        public var games = 0, wins = 0, losses = 0
        public var winRate: Double?, shotRate: Double?, breakInRate: Double?, masuwariRate: Double?, highRun: Double = 0, average: Double?
        func value(_ key: String) -> Double? {
            switch key { case "winRate": return winRate; case "shotRate": return shotRate; case "breakInRate": return breakInRate
            case "masuwariRate": return masuwariRate; case "highRun": return highRun; case "average": return average; default: return nil }
        }
    }
    public static func aggregate(_ items: [J], player: J) -> Aggregate {
        var wins = 0, pockets = 0.0, shots = 0.0, totalScore = 0.0, totalTurns = 0.0, bIn = 0.0, breaks = 0.0, mas = 0.0, breakRacks = 0.0, highRun = 0.0
        for r in items {
            let s = side(r, player); guard s != 0 else { continue }
            if won(r, s) { wins += 1 }
            let m = metric(r, s)
            let sh = shot(m); if sh.eligible { pockets += sh.numerator; shots += sh.denominator }
            highRun = max(highRun, m.maxRun)
            let av = average(m, completedTurns(r, s)); if av.eligible { totalScore += av.numerator; totalTurns += av.denominator }
            let disc = analysisDiscipline(r)
            let b = breakIn(r, s, disc); if b.eligible { bIn += b.numerator; breaks += b.denominator }
            let ma = masuwari(r, s, disc); if ma.eligible { mas += ma.numerator; breakRacks += ma.denominator }
        }
        var a = Aggregate()
        a.games = items.count; a.wins = wins; a.losses = max(0, items.count - wins)
        a.winRate = items.isEmpty ? nil : Double(wins) / Double(items.count) * 100
        a.shotRate = percent(pockets, shots); a.breakInRate = percent(bIn, breaks); a.masuwariRate = percent(mas, breakRacks)
        a.highRun = highRun; a.average = totalTurns > 0 ? totalScore / totalTurns : nil
        return a
    }
    public struct Best: Equatable { public var key: String; public var value: Double; public var recordId: String; public var record: J }
    public static func bests(_ items: [J], player: J, discipline: String) -> [Best] {
        struct Row { var record: J; var won: Bool; var score: Double; var highRun: Double; var shot: Rate; var breakIn: Rate; var breakBest: (eligible: Bool, pocketCount: Double?, score: Double?); var masuwari: Rate; var average: Rate }
        let rows: [Row] = items.compactMap { r in
            let s = side(r, player); guard s != 0, truthy(r["id"]) else { return nil }
            let m = metric(r, s)
            return Row(record: r, won: won(r, s), score: m.score, highRun: m.maxRun, shot: shot(m), breakIn: breakIn(r, s, discipline), breakBest: breakBest(r, s, discipline),
                       masuwari: masuwari(r, s, discipline), average: average(m, completedTurns(r, s)))
        }
        func candidate(_ key: String, ascending: Bool = false, _ getter: (Row) -> Double?) -> Best? {
            let list = rows.compactMap { row -> (J, Double)? in guard let v = getter(row), v.isFinite, v > 0 else { return nil }; return (row.record, v) }
            let sorted = stableSort(list) { a, b in
                let order = ascending ? a.1 - b.1 : b.1 - a.1
                if order != 0 { return order < 0 ? -1 : 1 }
                let date = dateValue(b.0) - dateValue(a.0)
                if date != 0 { return date < 0 ? -1 : 1 }
                return PolysciasJS.localeCompare(idText(a.0["id"]), idText(b.0["id"]), numeric: false)
            }
            return sorted.first.map { Best(key: key, value: $0.1, recordId: idText($0.0["id"]), record: $0.0) }
        }
        let map: [String: () -> Best?] = [
            "highRun": { candidate("highRun") { $0.highRun } }, "score": { candidate("score") { $0.score } },
            "shotRate": { candidate("shotRate") { $0.shot.eligible ? $0.shot.rate : nil } },
            "breakInRate": { candidate("breakInRate") { $0.breakIn.eligible ? $0.breakIn.rate : nil } },
            "masuwariRate": { candidate("masuwariRate") { $0.masuwari.eligible ? $0.masuwari.rate : nil } },
            "masuwariCount": { candidate("masuwariCount") { $0.masuwari.eligible ? $0.masuwari.numerator : nil } },
            "breakPocketCount": { candidate("breakPocketCount") { $0.breakBest.eligible ? $0.breakBest.pocketCount : nil } },
            "breakScore": { candidate("breakScore") { $0.breakBest.eligible ? $0.breakBest.score : nil } },
            "average": { candidate("average") { $0.average.eligible ? $0.average.rate : nil } },
            "leastWinningInnings": { candidate("leastWinningInnings", ascending: true) { $0.won && $0.average.eligible ? $0.average.denominator : nil } }]
        let keys: [String] = ["9ball": ["shotRate", "masuwariCount", "breakPocketCount"], "10ball": ["shotRate", "masuwariCount", "breakPocketCount"],
                              "rotation": ["shotRate", "highRun", "breakScore"], "jpa9": ["highRun", "average", "leastWinningInnings"],
                              "straightPool": ["highRun", "average"], "threeCushion": ["highRun", "average", "leastWinningInnings"]][discipline] ?? []
        return keys.compactMap { map[$0]?() }
    }

    /// The hub's `fmt(key, value)`.
    public static func fmt(_ key: String, _ value: Double?) -> String {
        guard let value else { return "—" }
        if ["winRate", "shotRate", "breakInRate", "masuwariRate"].contains(key) { return PolysciasMatchDetail.toFixed(value, 1) + "%" }
        if key == "average" {
            var t = PolysciasMatchDetail.toFixed(value, 3)
            while t.hasSuffix("0") { t.removeLast() }
            if t.hasSuffix(".") { t.removeLast() }
            return t
        }
        return numberText(jsRound(value * 100) / 100)
    }

    // MARK: Model

    public struct Tab: Equatable { public var key: String; public var label: String; public var selected: Bool; public var proBadge: Bool }
    public struct Item: Equatable { public var value: String; public var label: String }
    public struct BestCard: Equatable { public var match: String; public var value: String; public var label: String; public var small: String }
    public struct Locked: Equatable { public var attr: String; public var strong: String; public var small: String; public var badge: String }
    public struct MatchRow: Equatable { public var match: String; public var date: String; public var avatar: String; public var avatarAlt: String; public var opponent: String; public var result: String; public var win: Bool; public var score: String }
    public struct Link: Equatable { public var key: String; public var strong: String; public var proBadge: Bool; public var small: String }
    public struct Heading: Equatable { public var text: String; public var proBadge: Bool }
    public struct Now: Equatable { public var title: String; public var status: String; public var main: String; public var note: String }
    public struct Points: Equatable { public var title: String; public var rows: [Item] }
    public struct Model: Equatable {
        public var title = "", action = "", avatar = "", avatarAlt = "", name = "", badgeMain: String?, disciplineAria = "", tabsAria = ""
        public var disciplines: [(id: String, aria: String, selected: Bool, icon: String)] = []
        public var tabs: [Tab] = [], summary: [Item] = [], bests: [BestCard] = [], locked: [Locked] = [], empties: [String] = [], headings: [Heading] = []
        public var matches: [MatchRow] = [], links: [Link] = [], now: Now?, metrics: [Item] = [], points: Points?, proBadgeAccessibility = ""
        public static func == (l: Model, r: Model) -> Bool {
            l.title == r.title && l.action == r.action && l.avatar == r.avatar && l.avatarAlt == r.avatarAlt && l.name == r.name && l.badgeMain == r.badgeMain
                && l.disciplineAria == r.disciplineAria && l.tabsAria == r.tabsAria && l.disciplines.map { "\($0)" } == r.disciplines.map { "\($0)" } && l.tabs == r.tabs
                && l.summary == r.summary && l.bests == r.bests && l.locked == r.locked && l.empties == r.empties && l.headings == r.headings && l.matches == r.matches
                && l.links == r.links && l.now == r.now && l.metrics == r.metrics && l.points == r.points
        }
    }

    /// `playerAvatarHtmlV2(player)` alt text.
    public static func avatarAlt(_ player: J?, language: String? = nil, t: (String, [String: String]) -> String) -> String {
        let avatar = PolysciasPlayerLibrary.normalizeAvatar(player?["avatar"])
        if case .string(let id)? = avatar["id"], avatar["type"] == .string("preset") {
            let label = PolysciasPlayerLibrary.presetLabel(id, language: language, t: t); if !label.isEmpty { return label }
        }
        return avatar["type"] == .string("photo") ? t("p3.663327e2", [:]) : t("p3.19246c63", [:])
    }

    public static func model(player: J, records stored: [J], library: [J], discipline: String, tab: String, isPro: Bool, language: String,
                             catalog: PolysciasCatalog, timeZone: TimeZone = .current) -> Model {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        func dateText(_ r: J) -> String {
            let v = dateValue(r); return v != 0 ? PolysciasDateFormat.format(Date(timeIntervalSince1970: v / 1000), "md", language: language, timeZone: timeZone) : t("p3.6b344146")
        }
        let label = disciplines.first { $0.id == discipline }?.label ?? "9-Ball"
        let records = self.records(for: player, in: stored, isPro: isPro).filter { analysisDiscipline($0) == discipline }
        var m = Model()
        m.title = t("p3.3a30a11d"); m.action = ""
        m.avatar = PolysciasPlayerLibrary.avatarSource(player); m.avatarAlt = avatarAlt(player, language: language, t: t)
        m.name = str(player["name"]); m.badgeMain = player["isPrimary"] == .bool(true) ? t("p3.af7f8f12") : nil
        m.disciplineAria = t("p3.839449dc"); m.tabsAria = t("p3.6144e404"); m.proBadgeAccessibility = t("p3.e0149628")
        m.disciplines = disciplines.map { ($0.id, $0.label, $0.id == discipline, $0.asset) }
        m.tabs = [("results", "p3.b65af422"), ("matches", "p3.3573405f"), ("analysis", "p3.9c00c951")].map { Tab(key: $0.0, label: t($0.1), selected: $0.0 == tab, proBadge: !isPro && $0.0 == "analysis") }
        func bestCards(_ list: [Best]) -> [BestCard] {
            list.map { b in BestCard(match: b.recordId, value: fmt(b.key, b.value), label: b.key == "leastWinningInnings" && discipline == "jpa9" ? t("p3.2c53b0db") : bestLabelKeys[b.key].map { t($0) } ?? b.key,
                                     small: t("p3.f3717e0d", ["p": dateText(b.record)])) }
        }
        let keys = metricKeys[discipline] ?? []
        switch tab {
        case "matches":
            m.headings = [Heading(text: t("p3.499d9c85"), proBadge: false), Heading(text: t("p3.3a25b687"), proBadge: false)]
            m.matches = records.prefix(3).map { r in
                let s = side(r, player), o = s == 1 ? 2 : 1
                let data = r["players"]?[String(o)] ?? .object([:])
                let rid = str(data["registeredPlayerId"])
                let profile = library.first { idText($0["id"]) == rid } ?? data
                let win = won(r, s)
                return MatchRow(match: idText(r["id"]), date: dateText(r), avatar: PolysciasPlayerLibrary.avatarSource(profile), avatarAlt: avatarAlt(profile, language: language, t: t),
                                opponent: truthy(profile["name"]) ? str(profile["name"]) : t("p3.b448aa33"), result: win ? t("p3.2c8bd192") : t("p3.0e371a7b"), win: win,
                                score: numberText(metric(r, s).score) + "−" + numberText(metric(r, o).score))
            }
            if records.isEmpty { m.empties = [t("p3.98769795")] }
            m.links = [Link(key: "allMatches", strong: t("p3.7e415f2b"), proBadge: false, small: t("p3.172c9590", ["label": label])),
                       Link(key: "opponents", strong: t("p3.0214e271"), proBadge: !isPro, small: t("p3.73f3ded2"))]
        case "analysis":
            if !isPro {
                m.locked = [Locked(attr: "analysis", strong: t("p3.9c00c951"), small: t("p3.bc5bde5a"), badge: "🔒 Pro")]
                return m
            }
            let current = aggregate(Array(records.prefix(10)), player: player), previous = aggregate(Array(records.dropFirst(10).prefix(10)), player: player)
            let status: String = current.games < 3 ? "p3.4888b9a0" : previous.games < 3 ? "p3.a5c2a649" : (current.winRate ?? 0) > (previous.winRate ?? 0) ? "p3.6f24b9c6" : (current.winRate ?? 0) < (previous.winRate ?? 0) ? "p3.df94c8f6" : "p3.a5c2a649"
            let main = current.games > 0 ? t("p3.921f213e", ["games": String(current.games), "wins": String(current.wins), "losses": String(current.losses),
                                                            "round": numberText(jsRound(current.winRate ?? 0)), "count": String(current.games)]) : t("p3.e63fcd05")
            m.now = Now(title: t("p3.e91a2ca3"), status: t(status), main: main, note: t("p3.9db4f96e"))
            m.metrics = keys.map { Item(value: fmt($0, current.value($0)), label: t(labelKeys[$0]!)) }
            m.links = [Link(key: "trends", strong: t("p3.ad2c6057"), proBadge: false, small: t("p3.29fc9aba"))]
            var strength = "", challenge = ""
            if previous.games < 1 { strength = t("p3.6e4e6503"); challenge = t("p3.c75087a3") } else {
                let changes: [(key: String, score: Double)] = keys.compactMap { k in
                    guard let now = current.value(k), let before = previous.value(k), now.isFinite, before.isFinite else { return nil }; return (k, now - before)
                }
                if changes.isEmpty { strength = t("p3.0416920e"); challenge = t("p3.c75087a3") } else {
                    let best = stableSort(changes) { a, b in let d = b.score - a.score; return d < 0 ? -1 : d > 0 ? 1 : 0 }[0]
                    let worst = stableSort(changes) { a, b in let d = a.score - b.score; return d < 0 ? -1 : d > 0 ? 1 : 0 }[0]
                    strength = best.score > 0 ? t("p3.9d4a24be", ["p": t(labelKeys[best.key]!)]) : t("p3.c101bd31", ["p": t(labelKeys[best.key]!)])
                    challenge = worst.score < 0 ? t("p3.e1495236", ["p": t(labelKeys[worst.key]!)]) : t("p3.8697157f")
                }
            }
            m.points = Points(title: t("p3.c159d19f"), rows: [Item(value: strength, label: t("p3.1cd6f4c3")), Item(value: challenge, label: t("p3.fd2bbedb"))])
            m.headings = [Heading(text: t("p3.c81f42f6"), proBadge: false), Heading(text: t("p3.d134cd45"), proBadge: false)]
            m.bests = bestCards(Array(bests(records, player: player, discipline: discipline).prefix(3)))
            if m.bests.isEmpty { m.empties = [t("p3.70add6e1")] }
        default:
            let all = aggregate(records, player: player)
            m.summary = [Item(value: String(all.games), label: t("p3.7437a3a0")), Item(value: String(all.wins), label: t("p3.5408a70d")),
                         Item(value: String(all.losses), label: t("p3.dfc2567e")), Item(value: fmt("winRate", all.winRate), label: t("p3.bab1876f"))]
            if isPro {
                m.bests = bestCards(Array(bests(records, player: player, discipline: discipline).prefix(3)))
                if m.bests.isEmpty { m.empties = [t("p3.70add6e1")] }
            } else {
                m.locked = [Locked(attr: "personalBest", strong: t("p3.d134cd45"), small: t("p3.a06f3aa0"), badge: "🔒 Pro")]
            }
        }
        return m
    }
}
