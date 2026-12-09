import Foundation

// Polyscias full-native Gate3 G3B (2026-11-26): the match detail / result detail screen model, ported from the public Build99 e755
// (index.html): openMatchDetailV1 23716-23863 (history and result modes), datePartsV1 23388, shotRateV1 23398, averagePerInningV1 23421,
// inningsCountNumberV1 / inningsCountV1 23431-23448, chartSvgV1 23456 with scoreProgressForRecordV1 15440 (the stored-record version),
// historyRowsV1 23514, rackGameMasuwariCountsV1 23618, jpa9MatchPointsForPlayersV1 9337 / calculateJPA9MatchPointsV1 9329, recordDisciplineV2
// 16814, recordsDisciplineDefsV2 16805. Texts come from the shipped catalogs; numbers keep the Web formatting (Number#toString / toFixed).
// The QR share button (Match Sharing sender eligibility) is G3C; `shareVisible` stays false here.

public enum PolysciasMatchDetail {
    public typealias J = PolysciasJSONValue
    static func n(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    static func s(_ d: Double) -> String { PolysciasInProgressSnapshot.jsNumberToString(d) }
    static func array(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    static func nullish(_ a: J?, _ b: @autoclosure () -> J?) -> J? { if let a, a != .null { return a }; return b() }
    static func isInteger(_ d: Double) -> Bool { d.isFinite && d.rounded(.towardZero) == d }

    /// `Number#toFixed(digits)` as a string.
    public static func toFixed(_ value: Double, _ digits: Int) -> String {
        guard value.isFinite else { return s(value) }
        let rounded = PolysciasMatchRecord.toFixedNumber(value, digits)
        return String(format: "%.\(digits)f", rounded == 0 ? 0 : rounded)
    }

    /// `recordDisciplineV2(record)`.
    public static func discipline(_ record: J) -> String {
        let source: J = truthy(record["gameType"]) ? record["gameType"]! : truthy(record["disciplineId"]) ? record["disciplineId"]! : truthy(record["rulesEngine"]?["ruleId"]) ? record["rulesEngine"]!["ruleId"]! : .string("rotation")
        let raw = PolysciasThreeCushion.jsString(source).precomposedStringWithCompatibilityMapping.lowercased()
            .replacingOccurrences(of: "[\\s_.-]", with: "", options: .regularExpression)
        if ["8ball", "eightball", "8"].contains(raw) { return "8ball" }
        if ["9ball", "nineball", "nine", "9"].contains(raw) { return "9ball" }
        if ["10ball", "tenball", "ten", "10"].contains(raw) { return "10ball" }
        if ["jpa9", "jpa9ball", "jpanineball"].contains(raw) { return "jpa9" }
        if ["straightpool", "141", "14", "fourteenone"].contains(raw) { return "straightPool" }
        if ["threecushion", "3cushion", "3c", "carom"].contains(raw) { return "threeCushion" }
        return "rotation"
    }
    public static let disciplineAssets: [String: String] = ["8ball": "assets/icons/games/game-8ball.svg", "9ball": "assets/icons/games/game-9ball.svg", "10ball": "assets/icons/games/game-10ball.svg",
                                                            "rotation": "assets/icons/games/game-rotation.svg", "straightPool": "assets/icons/games/game-14-1.svg",
                                                            "jpa9": "assets/icons/games/game-jpa-9ball.svg", "threeCushion": "assets/icons/games/game-3cushion.svg"]

    static func dateMillis(_ v: J?) -> Double? {
        switch v {
        case .string(let t)?: return t.isEmpty ? nil : PolysciasJS.dateTime(.string(t))
        case .number(let d)?: return d.isFinite ? d : nil
        case .bool(let b)?: return b ? 1 : 0
        default: return nil
        }
    }

    /// `datePartsV1(record)`: ("ymd-w", "hm") of startedAt || playedAt || endedAt; "—" for an invalid date.
    public static func dateParts(_ record: J, language: String, timeZone: TimeZone) -> (date: String, time: String) {
        let source: J? = truthy(record["startedAt"]) ? record["startedAt"] : truthy(record["playedAt"]) ? record["playedAt"] : record["endedAt"]
        guard truthy(source), let ms = dateMillis(source) else { return ("—", "—") }
        let date = Date(timeIntervalSince1970: ms / 1000)
        return (PolysciasDateFormat.format(date, "ymd-w", language: language, timeZone: timeZone), PolysciasDateFormat.format(date, "hm", language: language, timeZone: timeZone))
    }

    /// `shotRateV1(player)`.
    public static func shotRate(_ player: J?) -> String {
        let pockets = n(player?["pocketCount"]), misses = n(player?["misses"])
        if pockets.isFinite && misses.isFinite {
            if pockets + misses <= 0 { return "—" }
            return s(PolysciasMatchRecord.jsRound(pockets / (pockets + misses) * 1000) / 10) + "%"
        }
        let stored = n(player?["shotRate"])
        if let value = player?["shotRate"], value != .null, stored.isFinite {
            return s(max(0, min(100, PolysciasMatchRecord.jsRound(stored * 10) / 10))) + "%"
        }
        return "—"
    }

    /// `inningsCountNumberV1(record, player)`.
    public static func inningsCountNumber(_ record: J, _ player: Int) -> Double {
        let stored = n(record["players"]?[String(player)]?["completedTurns"])
        if stored.isFinite && stored > 0 { return stored }
        var innings = Set<Double>()
        for event in array(record["eventLog"]?["events"]) where n(nullish(event["player"], event["data"]?["player"])) == Double(player == 2 ? 2 : 1) {
            let value = n(nullish(event["inningNumber"], nullish(event["data"]?["inning"], event["inning"])))
            if isInteger(value) && value > 0 { innings.insert(value) }
        }
        if !innings.isEmpty { return Double(innings.count) }
        let fallback = n(record["inning"])
        return fallback.isFinite && fallback > 0 ? fallback : 0
    }

    public static func inningsCount(_ record: J, _ player: Int) -> String { let v = inningsCountNumber(record, player); return v > 0 ? s(v) : "—" }

    /// `averagePerInningV1(record, player)`.
    public static func averagePerInning(_ record: J, _ player: Int) -> String {
        let stored = n(record["players"]?[String(player)]?["average"])
        if stored.isFinite && stored > 0 { return toFixed(stored, 2) }
        let innings = inningsCountNumber(record, player), score = n(record["players"]?[String(player)]?["score"])
        return innings.isFinite && innings > 0 && score.isFinite ? toFixed(score / innings, 2) : "—"
    }

    /// `Number.isFinite(Number(v)) ? String(Number(v)) : "—"`.
    static func numberOrDash(_ v: J?) -> String { let d = n(v); return d.isFinite ? s(d) : "—" }

    /// `rackGameMasuwariCountsV1(record)`.
    public static func masuwari(_ record: J) -> [Int] {
        var counts = [0, 0, 0]
        let disc = discipline(record)
        guard disc == "9ball" || disc == "10ball" else { return counts }
        let target = disc == "10ball" ? 10 : 9
        let common = array(record["eventLog"]?["events"]), analysis = array(record["analysis"]?["events"])
        let events = common.isEmpty ? analysis : common
        guard !events.isEmpty else { return counts }
        func value(_ e: J, _ key: String) -> J? { nullish(e["data"]?[key], e[key]) }
        func type(_ e: J) -> String { (truthy(e["sourceType"]) ? PolysciasThreeCushion.jsString(e["sourceType"]!) : truthy(e["type"]) ? PolysciasThreeCushion.jsString(e["type"]!) : "").lowercased() }
        func typeLower(_ e: J) -> String { truthy(e["type"]) ? PolysciasThreeCushion.jsString(e["type"]!).lowercased() : "" }
        func rackOf(_ e: J) -> Double { max(1, PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], value(e, "rack"))), 1)) }
        var racks: [Double] = []
        for e in events { let r = rackOf(e); if !racks.contains(r) { racks.append(r) } }
        for rack in racks {
            let rackEvents = events.filter { rackOf($0) == rack }
            guard let breakEvent = rackEvents.first(where: { type($0) == "break_result" || typeLower($0) == "break" }) else { continue }
            let breaker = n(nullish(value(breakEvent, "breakPlayer"), value(breakEvent, "player"))) == 2 ? 2 : 1
            if truthy(value(breakEvent, "foul")) || truthy(value(breakEvent, "scratch")) || truthy(value(breakEvent, "illegalBreak")) || truthy(value(breakEvent, "preBreakFoul")) { continue }
            guard let rackEnd = rackEvents.first(where: { type($0) == "rack_end" || typeLower($0) == "rackend" }), n(value(rackEnd, "winner")) == Double(breaker) else { continue }
            let breakIndex = rackEvents.firstIndex(of: breakEvent), endIndex = rackEvents.firstIndex(of: rackEnd)
            let interrupted = rackEvents.enumerated().contains { index, e in
                if index == breakIndex || index == endIndex { return false }
                let t = type(e)
                let player = n(nullish(value(e, "player"), value(e, "fromPlayer")))
                if t == "player_switch" { return true }
                if t == "foul" && player == Double(breaker) { return true }
                if ["ball_pocketed", "shot", "safety", "foul", "shot_missed", "miss", "break_result"].contains(t) && truthy(.number(player)) && player != Double(breaker) { return true }
                return false
            }
            if interrupted { continue }
            var onTable = Set(1...target)
            let breakBalls: [J] = { if case .array(let a)? = value(breakEvent, "pocketedBalls") { return a }; if case .array(let a)? = value(breakEvent, "scoredBalls") { return a }; return [] }()
            for b in breakBalls.map({ n($0) }) where isInteger(b) && b >= 1 && b <= Double(target) { onTable.remove(Int(b)) }
            for e in rackEvents {
                let t = type(e)
                if t == "ball_pocketed" && n(value(e, "player")) == Double(breaker) {
                    let b = n(nullish(value(e, "ball"), value(e, "ballNumber")))
                    if isInteger(b) && b >= 1 && b <= Double(target) { onTable.remove(Int(b)) }
                }
                if t == "spot_ball" || typeLower(e) == "spotball" {
                    let b = n(nullish(value(e, "ballNumber"), value(e, "ball")))
                    if isInteger(b) && b >= 1 && b <= Double(target) { onTable.insert(Int(b)) }
                }
            }
            if onTable.isEmpty { counts[breaker] += 1 }
        }
        return counts
    }

    static let jpaBounds: [Int: [Double]] = [1: [2, 3, 4, 6, 7, 8, 10, 11, 13], 2: [3, 5, 7, 8, 10, 12, 14, 16, 18], 3: [4, 6, 9, 11, 14, 16, 19, 21, 24],
                                             4: [5, 8, 11, 14, 18, 21, 24, 27, 30], 5: [6, 10, 14, 18, 22, 26, 29, 33, 37], 6: [8, 12, 17, 22, 27, 31, 36, 40, 45],
                                             7: [10, 15, 21, 26, 32, 37, 43, 49, 54], 8: [13, 19, 26, 32, 39, 45, 52, 58, 64], 9: [17, 24, 31, 38, 46, 53, 60, 67, 74]]

    /// `jpa9MatchPointsForPlayersV1(winner, players, skillLevels)` -> [p1, p2] or nil.
    public static func jpaMatchPoints(winner: Double, players: J?, skillLevels: J?) -> [Double]? {
        guard winner == 1 || winner == 2 else { return nil }
        let loserSide = winner == 1 ? "2" : "1"
        let loser = players?[loserSide] ?? .object([:])
        let level = nullish(loser["skillLevel"], nullish(skillLevels?[loserSide], skillLevels?[loserSide]))
        let skill = n(level), score = n(loser["score"])
        guard isInteger(skill), let bounds = jpaBounds[Int(skill)], isInteger(score), score >= 0,
              score < PolysciasThreeCushion.jsNumber(PolysciasMatchRecord.jpa9SlTargets[s(skill)]) else { return nil }
        guard let loserPoints = bounds.firstIndex(where: { score <= $0 }) else { return nil }
        let winnerPoints = Double(20 - loserPoints)
        return winner == 1 ? [winnerPoints, Double(loserPoints)] : [Double(loserPoints), winnerPoints]
    }

    // MARK: scoreProgressForRecordV1 (stored record)

    public struct Progress: Equatable { public var p1: [Double]; public var p2: [Double]; public var steps: [Double]; public var rackAxis: Bool }

    public static func progress(_ record: J, disciplineOverride: String) -> Progress? {
        func normalize(_ value: String) -> String {
            let key = value.lowercased().replacingOccurrences(of: "[\\s_-]", with: "", options: .regularExpression)
            if key == "eightball" || key == "8ball" { return "8ball" }
            if key == "nineball" || key == "9ball" { return "9ball" }
            if key == "tenball" || key == "10ball" { return "10ball" }
            if key == "jpa9" || key == "jpa9ball" { return "jpa9" }
            if key == "straightpool" || key == "141" || key == "14.1" { return "straightPool" }
            if key == "threecushion" || key == "3c" || key == "3cushion" { return "threeCushion" }
            return "rotation"
        }
        let source: String = !disciplineOverride.isEmpty ? disciplineOverride
            : truthy(record["disciplineId"]) ? PolysciasThreeCushion.jsString(record["disciplineId"]!) : truthy(record["gameType"]) ? PolysciasThreeCushion.jsString(record["gameType"]!)
            : truthy(record["rulesEngine"]?["ruleId"]) ? PolysciasThreeCushion.jsString(record["rulesEngine"]!["ruleId"]!) : ""
        let disc = normalize(source)
        let common = array(record["eventLog"]?["events"]), analysisEvents = array(record["analysis"]?["events"])
        let events = (common.isEmpty ? analysisEvents : common).filter { truthy($0) }
        func src(_ e: J) -> String { (truthy(e["sourceType"]) ? PolysciasThreeCushion.jsString(e["sourceType"]!) : truthy(e["type"]) ? PolysciasThreeCushion.jsString(e["type"]!) : "").lowercased() }
        func typeLower(_ e: J) -> String { truthy(e["type"]) ? PolysciasThreeCushion.jsString(e["type"]!).lowercased() : "" }
        func data(_ e: J) -> J { if case .object? = e["data"] { return e["data"]! }; return e }
        func player(_ e: J) -> Int { n(nullish(e["player"], data(e)["player"])) == 2 ? 2 : 1 }
        func inning(_ e: J) -> Double { max(1, PolysciasThreeCushion.orValue(n(nullish(e["inningNumber"], nullish(data(e)["inning"], e["inning"]))), 1)) }
        let rackAxis = disc == "8ball" || disc == "9ball" || disc == "10ball"
        func stored() -> Progress? {
            let p1 = array(record["progress"]?["p1"]).map { n($0) }.filter { $0.isFinite }, p2 = array(record["progress"]?["p2"]).map { n($0) }.filter { $0.isFinite }
            guard !p1.isEmpty, !p2.isEmpty else { return nil }
            let length = max(p1.count, p2.count)
            func fill(_ values: [Double]) -> [Double] { (0..<length).map { PolysciasThreeCushion.orZero(values[min($0, values.count - 1)]) } }
            return Progress(p1: fill(p1), p2: fill(p2), steps: (0..<length).map(Double.init), rackAxis: rackAxis)
        }
        if rackAxis {
            let disciplineResults = disc == "10ball" ? record["tenBall"]?["rackResults"] : record["nineBall"]?["rackResults"]
            var results: [J] = !array(record["rackResults"]).isEmpty ? array(record["rackResults"]) : array(disciplineResults)
            if results.isEmpty {
                results = events.filter { src($0) == "rack_end" || typeLower($0) == "rackend" }.map { e in
                    .object(["rack": .number(PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], nullish(data(e)["rack"], e["rack"]))), 1)),
                             "winner": .number(n(nullish(data(e)["winner"], nullish(e["winner"], e["player"]))))])
                }
            }
            if !results.isEmpty {
                let ordered = results.enumerated().sorted { a, b in
                    let x = PolysciasThreeCushion.orZero(n(a.element["rack"])), y = PolysciasThreeCushion.orZero(n(b.element["rack"]))
                    return x != y ? x < y : a.offset < b.offset
                }.map(\.element)
                var out = Progress(p1: [0], p2: [0], steps: [0], rackAxis: true), a = 0.0, b = 0.0
                for (index, r) in ordered.enumerated() {
                    let w = n(nullish(r["winner"], r["player"]))
                    if w == 1 { a += 1 }
                    if w == 2 { b += 1 }
                    out.p1.append(a); out.p2.append(b); out.steps.append(PolysciasThreeCushion.orValue(n(r["rack"]), Double(index + 1)))
                }
                return out
            }
            return stored()
        }
        if common.isEmpty, let legacy = stored() { return legacy }
        let scoringSources: Set<String> = ["ball_pocketed", "break_result", "carom_point", "foul", "straight_pool_three_foul"]
        let scoring = events.filter { scoringSources.contains(src($0)) || typeLower($0) == "foulpenalty" }
        if scoring.isEmpty && disc == "threeCushion" {
            let innings = array(record["threeCushion"]?["innings"])
            if !innings.isEmpty {
                let ordered = innings.enumerated().sorted { a, b in
                    let x = PolysciasThreeCushion.orZero(n(a.element["inning"])), y = PolysciasThreeCushion.orZero(n(b.element["inning"]))
                    return x != y ? x < y : a.offset < b.offset
                }.map(\.element)
                var out = Progress(p1: [0], p2: [0], steps: [0], rackAxis: false)
                for (index, row) in ordered.enumerated() {
                    out.p1.append(PolysciasThreeCushion.orZero(n(row["p1Total"]))); out.p2.append(PolysciasThreeCushion.orZero(n(row["p2Total"])))
                    out.steps.append(PolysciasThreeCushion.orValue(n(row["inning"]), Double(index + 1)))
                }
                return out
            }
        }
        if scoring.isEmpty { return stored() }
        let highest = Int(scoring.map(inning).reduce(1, max))
        var delta: [[Double]] = [[], Array(repeating: 0, count: highest + 1), Array(repeating: 0, count: highest + 1)]
        for (index, e) in scoring.enumerated() {
            let source = src(e), d = data(e), who = player(e), target = Int(inning(e))
            var points = 0.0
            if source == "ball_pocketed" || source == "carom_point" { points = PolysciasThreeCushion.orZero(n(nullish(d["points"], nullish(d["pocketCount"], d["ball"])))) }
            else if source == "break_result" { points = PolysciasThreeCushion.orZero(n(nullish(d["scoreAdded"], d["pocketPoints"]))) }
            else if disc == "straightPool" && (source == "straight_pool_three_foul" || typeLower(e) == "foulpenalty") { points = PolysciasThreeCushion.orValue(n(d["penalty"]), -16) }
            else if disc == "straightPool" && source == "foul" {
                if index + 1 < scoring.count {
                    let next = scoring[index + 1], nextSource = src(next)
                    if player(next) == who && (nextSource == "straight_pool_three_foul" || typeLower(next) == "foulpenalty") { continue }
                }
                let foulType = truthy(d["foulType"]) ? PolysciasThreeCushion.jsString(d["foulType"]!) : ""
                points = foulType.contains("break") ? -2 : -1
            }
            delta[who][target] += points
        }
        var out = Progress(p1: [0], p2: [0], steps: [0], rackAxis: false), a = 0.0, b = 0.0
        for value in 1...highest { a += delta[1][value]; b += delta[2][value]; out.p1.append(a); out.p2.append(b); out.steps.append(Double(value)) }
        return out
    }

    // MARK: chartSvgV1

    public struct Chart: Equatable {
        public var maxScore: Double
        public var grid: [(y: String, label: String)]
        public var p1Path: String, p2Path: String
        public var p1Points: [(x: Double, y: Double)], p2Points: [(x: Double, y: Double)]
        public var xLabels: [(x: String, text: String)]
        public var axis: String, aria: String
        public static func == (l: Chart, r: Chart) -> Bool {
            l.maxScore == r.maxScore && l.grid.map { $0.y + "|" + $0.label } == r.grid.map { $0.y + "|" + $0.label } && l.p1Path == r.p1Path && l.p2Path == r.p2Path
                && l.xLabels.map { $0.x + "|" + $0.text } == r.xLabels.map { $0.x + "|" + $0.text } && l.axis == r.axis && l.aria == r.aria
        }
    }
    public static let chartWidth = 680.0, chartHeight = 205.0, chartLeft = 42.0, chartRight = 56.0, chartTop = 24.0, chartBottom = 34.0

    public static func chart(_ record: J, t: (String, [String: String]) -> String) -> Chart? {
        guard let progress = progress(record, disciplineOverride: discipline(record)) else { return nil }
        let chartW = chartWidth - chartLeft - chartRight, chartH = chartHeight - chartTop - chartBottom
        let p1Score = PolysciasThreeCushion.orZero(n(record["players"]?["1"]?["score"])), p2Score = PolysciasThreeCushion.orZero(n(record["players"]?["2"]?["score"]))
        let rackScoreMode = ["8ball", "9ball", "10ball"].contains(discipline(record))
        let maxScore = [p1Score, p2Score, PolysciasThreeCushion.orZero(n(record["players"]?["1"]?["goal"])), PolysciasThreeCushion.orZero(n(record["players"]?["2"]?["goal"])), rackScoreMode ? 1 : 10].max()!
        let maxIndex = Double(max(progress.p1.count - 1, 1))
        func point(_ value: Double, _ index: Int) -> (x: Double, y: Double) {
            (chartLeft + (Double(index) / maxIndex) * chartW, chartTop + chartH - (max(0, PolysciasThreeCushion.orZero(value)) / maxScore) * chartH)
        }
        func path(_ values: [Double]) -> (String, [(x: Double, y: Double)]) {
            let pts = values.enumerated().map { point($0.element, $0.offset) }
            return (pts.enumerated().map { "\($0.offset == 0 ? "M" : "L") \(toFixed($0.element.x, 1)) \(toFixed($0.element.y, 1))" }.joined(separator: " "), pts)
        }
        let grid = [0, 0.25, 0.5, 0.75, 1].map { part -> (y: String, label: String) in
            let y = chartTop + chartH - chartH * part
            return (s(y), s(PolysciasMatchRecord.jsRound(maxScore * part)))
        }
        let labelEvery = max(1, Int((maxIndex / 7).rounded(.up)))
        var xLabels: [(x: String, text: String)] = []
        for index in 0..<progress.p1.count where index == 0 || Double(index) == maxIndex || index % labelEvery == 0 {
            xLabels.append((toFixed(point(0, index).x, 1), String(index)))
        }
        let axis = t(progress.rackAxis ? "p3.e03b7761" : "p3.36e33545", [:])
        let (p1Path, p1Points) = path(progress.p1), (p2Path, p2Points) = path(progress.p2)
        return Chart(maxScore: maxScore, grid: grid, p1Path: p1Path, p2Path: p2Path, p1Points: p1Points, p2Points: p2Points, xLabels: xLabels, axis: axis,
                     aria: t("p3.154ef798", ["axis": axis]))
    }

    // MARK: historyRowsV1

    public enum Item: Equatable { case ball(Int), dead(Int), symbol(String) }
    public struct Row: Equatable { public var rack: Int; public var label: String; public var p1: [Item]; public var p2: [Item] }

    static func deadBallNumber(_ v: J?) -> Int? { let b = n(v); return isInteger(b) && b >= 1 && b <= 8 ? Int(b) : nil }

    public static func historyRows(_ record: J) -> [Row] {
        if discipline(record) == "8ball", case .array(let rows)? = record["eightBallRows"] {
            func items(_ values: J?) -> [Item] {
                array(values).compactMap {
                    switch $0 {
                    case .number(let value): return Int(exactly: value).map(Item.ball)
                    case .string(let text): return .symbol(text)
                    default: return nil
                    }
                }
            }
            return rows.compactMap { row in
                guard case .number(let value)? = row["rack"], let rack = Int(exactly: value) else { return nil }
                return Row(rack: rack, label: PolysciasThreeCushion.jsStringOrEmpty(row["label"]), p1: items(row["p1"]), p2: items(row["p2"]))
            }
        }
        let common = array(record["eventLog"]?["events"])
        let map: [String: String] = ["break_result": "Break", "ball_pocketed": "Shot", "carom_point": "Shot", "safety": "Safety", "foul": "Foul", "consecutive_foul": "FoulCount"]
        let events: [J] = !common.isEmpty ? common : array(record["analysis"]?["events"]).map { e in
            guard case .object(var o) = e else { return e }
            let type = PolysciasThreeCushion.jsStringOrEmpty(e["type"])
            o["sourceType"] = e["type"] ?? .null
            o["type"] = .string(map[type] ?? type)
            if let rack = e["rack"] { o["rackNumber"] = rack } else { o["rackNumber"] = nil }
            if let inning = e["inning"] { o["inningNumber"] = inning } else { o["inningNumber"] = nil }
            o["data"] = e
            return .object(o)
        }
        guard !events.isEmpty else { return [] }
        var rows: [Row] = [], index: [String: Int] = [:]
        func rowIndex(_ e: J) -> Int {
            let rack = Int(max(1, PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], nullish(e["data"]?["rack"], e["rack"]))), 1)))
            let inning = Int(max(1, PolysciasThreeCushion.orValue(n(nullish(e["inningNumber"], nullish(e["data"]?["inning"], e["inning"]))), 1)))
            let key = "\(rack):\(inning)"
            if let i = index[key] { return i }
            rows.append(Row(rack: rack, label: String(inning), p1: [], p2: [])); index[key] = rows.count - 1
            return rows.count - 1
        }
        for e in events {
            let player = n(nullish(e["player"], e["data"]?["player"])) == 2 ? 2 : 1
            let i = rowIndex(e)
            var target = player == 1 ? rows[i].p1 : rows[i].p2
            let type = PolysciasThreeCushion.jsStringOrEmpty(e["type"]), source = PolysciasThreeCushion.jsStringOrEmpty(e["sourceType"])
            if type == "Break" && source == "break_result" {
                if truthy(e["data"]?["preBreakFoul"]) { target.append(.symbol("f")); target.append(.symbol("/")) }
                else {
                    target.append(.symbol("B"))
                    let balls: [J] = { if case .array(let a)? = e["data"]?["pocketedBalls"] { return a }; if case .array(let a)? = e["data"]?["scoredBalls"] { return a }; return [] }()
                    let dead = Set(array(e["data"]?["deadBalls"]).compactMap(deadBallNumber))       // jpaBreakDeadBallsV1(deadBalls, true)
                    for b in balls.map({ n($0) }) where isInteger(b) && b > 0 { target.append(dead.contains(Int(b)) ? .dead(Int(b)) : .ball(Int(b))) }
                    if truthy(e["data"]?["foul"]) || truthy(e["data"]?["scratch"]) || truthy(e["data"]?["illegalBreak"]) { target.append(.symbol("F")) }
                    target.append(.symbol("/"))
                }
            } else if type == "Shot" && source == "ball_pocketed" {
                let b = n(e["data"]?["ball"])
                if isInteger(b) && b > 0 { target.append(truthy(e["data"]?["dead"]) ? .dead(Int(b)) : .ball(Int(b))) }
            } else if type == "DeadBall" || source == "ball_dead" {
                guard let b = deadBallNumber(e["data"]?["ball"]) else { rows[i].p1 = player == 1 ? target : rows[i].p1; continue }
                if let at = target.lastIndex(where: { $0 == .ball(b) || $0 == .dead(b) }) { target[at] = .dead(b) }
            } else if type == "Safety" || source == "safety" {
                target.append(.symbol("S"))
            } else if type == "Foul" || source == "foul" {
                let foulType = PolysciasThreeCushion.jsStringOrEmpty(nullish(e["data"]?["foulType"], e["foulType"]))
                let foulSource = PolysciasThreeCushion.jsStringOrEmpty(nullish(e["data"]?["source"], e["source"]))
                let linked = nullish(e["data"]?["parentBreakEvent"], e["parentBreakEvent"])
                let isBreakFoul = truthy(linked) || foulSource == "break_prompt" || foulType == "break_scratch" || foulType == "illegal_break"
                if !isBreakFoul { target.append(.symbol("F")) }
            } else if type == "FoulCount" || source == "consecutive_foul" {
                let count = PolysciasThreeCushion.orZero(n(nullish(e["data"]?["count"], e["count"])))
                let at = max(target.lastIndex(of: .symbol("F")) ?? -1, target.lastIndex(of: .symbol("f")) ?? -1)
                if at >= 0 && count == 2 { target[at] = .symbol("2 Fouls") }
                if at >= 0 && count == 3 { target[at] = .symbol("3 Fouls!") }
            }
            if player == 1 { rows[i].p1 = target } else { rows[i].p2 = target }
        }
        return rows.filter { !$0.p1.isEmpty || !$0.p2.isEmpty }
    }

    // MARK: Screen model

    public struct Side: Equatable { public var name: String; public var skill: String?; public var score: String; public var cls: String; public var avatar: String; public var avatarAlt: String }
    public struct SummaryRow: Equatable { public var label: String; public var left: String; public var right: String; public var leftWinner: Bool; public var rightWinner: Bool }
    public struct Model: Equatable {
        public var resultMode: Bool
        public var title: String, backAccessibility: String?, scrollAccessibility: String
        public var date: String, time: String, gameIcon: String, gameIconAlt: String
        public var p1: Side, p2: Side
        public var middle: String, middleAccessibility: String?, jpa: Bool
        public var conditions: [String]
        public var summary: [SummaryRow]
        public var winner: Int
        public var chartTitle: String, legend: [String], chart: Chart?
        public var historyTitle: String, history: [Row], rackAccessibility: [Int: String]
        public var deleteLabel: String?, deleteNote: String?
        public var footer: [String]
        public var shareVisible: Bool
    }

    public static func model(_ record: J, resultMode: Bool, language: String, catalog: PolysciasCatalog, timeZone: TimeZone = .current,
                             avatarSource: (J) -> String) -> Model {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        let p1 = record["players"]?["1"] ?? .object([:]), p2 = record["players"]?["2"] ?? .object([:])
        let w = n(record["winner"])
        let winner = w == 0 ? 0 : w == 2 ? 2 : 1
        let disc = discipline(record)
        let date = dateParts(record, language: language, timeZone: timeZone)
        let goal1 = PolysciasThreeCushion.orZero(n(p1["goal"])), goal2 = PolysciasThreeCushion.orZero(n(p2["goal"]))
        let race1 = goal1 != 0 ? goal1 : goal2, race2 = goal2 != 0 ? goal2 : goal1
        let raceTag = "Race to \(race1 != 0 ? s(race1) : "—")-\(race2 != 0 ? s(race2) : "—")"
        let jpa = disc == "jpa9"
        let points = jpa ? jpaMatchPoints(winner: Double(winner), players: record["players"], skillLevels: record["jpa9"]?["skillLevels"]) : nil
        func name(_ p: J, _ fallback: String) -> String { truthy(p["name"]) ? PolysciasThreeCushion.jsString(p["name"]!) : fallback }
        func skill(_ p: J) -> String? { guard jpa else { return nil }; let v = n(p["skillLevel"]); return "SL " + (v.isFinite ? s(v) : "—") }
        func side(_ p: J, _ slot: Int) -> Side {
            let nm = name(p, "Player\(slot)")
            let cls = winner == slot ? "winner" : winner == (slot == 1 ? 2 : 1) ? "loser" : ""
            return Side(name: nm, skill: skill(p), score: s(PolysciasThreeCushion.orZero(n(p["score"]))), cls: cls, avatar: avatarSource(p), avatarAlt: t("p3.139ce0f5", ["p": nm]))
        }
        let masu = masuwari(record)
        let shot = SummaryRow(label: t("p3.274e5e0c"), left: shotRate(p1), right: shotRate(p2), leftWinner: winner == 1, rightWinner: winner == 2)
        func row(_ label: String, _ l: String, _ r: String) -> SummaryRow { SummaryRow(label: label, left: l, right: r, leftWinner: winner == 1, rightWinner: winner == 2) }
        let highRun = row(t("p3.761345d1"), numberOrDash(p1["maxRun"]), numberOrDash(p2["maxRun"]))
        let average = row(t("p3.d247b2e7"), averagePerInning(record, 1), averagePerInning(record, 2))
        let foul = row(t("p3.4923e874"), numberOrDash(p1["fouls"]), numberOrDash(p2["fouls"]))
        let innings = row(t("p3.36e33545"), inningsCount(record, 1), inningsCount(record, 2))
        let safety = row(t("p3.b057ac3f"), numberOrDash(p1["safety"]), numberOrDash(p2["safety"]))
        let summary: [SummaryRow]
        switch disc {
        case "9ball", "10ball": summary = [shot, row(t("p3.d3bde92d"), String(masu[1]), String(masu[2])), foul]
        case "rotation": summary = [shot, highRun, foul]
        case "straightPool": summary = [average, highRun, foul]
        case "jpa9": summary = [innings, safety, average, highRun, foul]
        default: summary = [innings, highRun, average]
        }
        let history = resultMode ? [] : historyRows(record)
        var rackAX: [Int: String] = [:]
        for r in history { rackAX[r.rack] = t("p3.1bc8e751", ["rack": String(r.rack)]) }
        return Model(resultMode: resultMode, title: resultMode ? t("p3.2e5ce8d5") : t("p3.ed90dfce"), backAccessibility: resultMode ? nil : t("p3.271d5e1e"),
                     scrollAccessibility: t("p3.d76ee651"), date: date.date, time: date.time, gameIcon: disciplineAssets[disc] ?? disciplineAssets["rotation"]!, gameIconAlt: t("p3.58008e3c"),
                     p1: side(p1, 1), p2: side(p2, 2),
                     middle: jpa ? (points.map { "\(s($0[0]))–\(s($0[1]))" } ?? "—") : "−",
                     middleAccessibility: jpa ? (points.map { t("p3.e072bc84", ["p": s($0[0]), "p2": s($0[1])]) } ?? t("p3.6e70b360")) : nil, jpa: jpa,
                     conditions: [raceTag], summary: summary, winner: winner,
                     chartTitle: t("p3.ad5b81d4"), legend: [name(p1, "Player1"), name(p2, "Player2")], chart: chart(record, t: t),
                     historyTitle: t("p3.9b87bc06"), history: history, rackAccessibility: rackAX,
                     deleteLabel: resultMode ? nil : t("p3.bd523be0"), deleteNote: resultMode ? nil : t("p3.f37d0ea6"),
                     footer: resultMode ? [t("p3.9439fa2a"), t("p3.84d5e4af"), t("p3.da5c094b")] : [], shareVisible: false)
    }
}
