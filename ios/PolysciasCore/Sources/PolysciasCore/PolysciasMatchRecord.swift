import Foundation

// Polyscias full-native Gate2 resume (2026-11-25): the completed-match record and the history list, ported from the public Build99 e755
// engine (index.html): saveCurrentMatchRecord 17016-17137, calculateResultStats 15391-15435 (with calculatePocketStatsFromEventsV112,
// calculateManualMissesV107, calculateCompletedTurnsFromEventsV1), buildScoreProgress / scoreProgressForRecordV1 / currentProgressRecordV1
// 15440-15525, analysisSummaryV60 13267-13303, buildMatchAnalysisV64 / buildPlayerMatchAnalysisV64 13159-13253, readMatchRecords +
// normalizeMatchRecordV680 9511-9519 / 9707-9727. The record is built from the engine snapshot (the same 73 fields the Web engine reads)
// with the shipped constants (PolysciasRecordConstantsSource, extracted unchanged) and the shipped catalogs for the analysis texts.
//
// One deliberate difference: the Web engine reads `new Date()` separately for endedAt / analysis.summary.generatedAt /
// analysis.report.generatedAt (normally the same millisecond); the native record uses one `endedAt` for all three.

public enum PolysciasMatchRecord {
    public typealias J = PolysciasJSONValue
    public static let historyKey = "rotationScoreboard.matchRecords.v1"
    public static let appVersion = "1.4"                 // CUESCORE_APP_VERSION
    public static let recordSchemaVersion = 4.0          // ROTATION_RECORD_SCHEMA_VERSION
    public static let commonEventSchemaVersion = 5.0     // COMMON_EVENT_SCHEMA_VERSION_V7
    public static let analysisSchemaVersion = 2.0        // ANALYSIS_SCHEMA_VERSION_V60

    static let constants: [String: J] = {
        guard let data = PolysciasRecordConstantsSource.json.data(using: .utf8),
              let value = try? JSONDecoder().decode([String: J].self, from: data) else { return [:] }
        return value
    }()
    public static var billiardRules: [String: J] { if case .object(let o)? = constants["billiardRules"] { return o }; return [:] }
    public static var jpa9SlTargets: [String: J] { if case .object(let o)? = constants["jpa9SlTargets"] { return o }; return [:] }
    static func resultLabel(_ key: String) -> String { if case .string(let s)? = constants["resultLabels"]?[key] { return s }; return key }

    // MARK: JS helpers

    static func n(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    /// JSON.stringify writes NaN / Infinity as null.
    static func num(_ d: Double) -> J { d.isFinite ? .number(d) : .null }
    /// `Math.round`.
    static func jsRound(_ x: Double) -> Double { x.isFinite ? (x + 0.5).rounded(.down) : x }
    /// `Number(x.toFixed(digits))` (the larger candidate on an exact tie, as ECMAScript Number.prototype.toFixed).
    static func toFixedNumber(_ x: Double, _ digits: Int) -> Double {
        guard x.isFinite else { return x }
        let scale = pow(10.0, Double(digits))
        let negative = x < 0
        let a = abs(x)
        let y = a * scale
        let e = fma(a, scale, -y)       // exact residual of the product
        let floorY = y.rounded(.down)
        let d = y - floorY
        let k = d > 0.5 ? floorY + 1 : d < 0.5 ? floorY : (e >= 0 ? floorY + 1 : floorY)
        let value = k / scale
        return negative ? -value : value
    }
    static func pair(_ a: J, _ b: J) -> J { .object(["1": a, "2": b]) }
    static func array(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    static func object(_ v: J?) -> [String: J] { if case .object(let o)? = v { return o }; return [:] }
    static func isInteger(_ d: Double) -> Bool { d.isFinite && d.rounded(.towardZero) == d }
    /// `{...value}` (own enumerable properties of an object; anything else spreads to {}).
    static func spread(_ v: J?) -> J { .object(object(v)) }
    /// `a ?? b` on JSON values (missing or null -> b).
    static func nullish(_ a: J?, _ b: @autoclosure () -> J?) -> J? { if let a, a != .null { return a }; return b() }
    static func put(_ o: inout [String: J], _ key: String, _ value: J?) { if let value { o[key] = value } }

    // MARK: calculateResultStats

    public struct Stats {
        public var nineBall: J, maxRun: J, turnCount: J, completedTurns: J, average: J, pocketCount: J, share: J, shotRate: J, manualMisses: J
    }

    static func discipline(_ s: [String: J]) -> String { if case .string(let t)? = s["activeGameTypeV1"] { return t }; return "rotation" }
    static func isRackGame(_ type: String) -> Bool { type == "eightBall" || type == "nineBall" || type == "tenBall" }

    static func pocketStats(_ s: [String: J], type: String) -> (pocket: [Double], nine: [Double]) {
        var pocket = [0.0, 0, 0], nine = [0.0, 0, 0], scoring = 0
        for event in array(s["commonEventsV7"]) {
            let player = n(event["player"]) == 2 ? 2 : 1
            if event["type"] == .string("Shot") && event["sourceType"] == .string("ball_pocketed") {
                let ball = n(event["data"]?["ball"])
                guard isInteger(ball), ball >= 1 else { continue }
                pocket[player] += 1
                if ball == 9 { nine[player] += 1 }
                scoring += 1
                continue
            }
            if event["type"] == .string("Break") && event["sourceType"] == .string("break_result") {
                let source = isRackGame(type) ? event["data"]?["pocketedBalls"] : event["data"]?["scoredBalls"]
                let balls = array(source).map { n($0) }.filter { isInteger($0) && $0 > 0 }
                pocket[player] += Double(balls.count)
                nine[player] += Double(balls.filter { $0 == 9 }.count)
                scoring += balls.count
            }
        }
        if scoring == 0 {
            for row in array(s["rows"]) {
                for player in [1, 2] {
                    let balls = array(row[player == 1 ? "p1" : "p2"]).compactMap { item -> Double? in if case .number(let v) = item { return v }; return nil }
                    pocket[player] += Double(balls.count)
                    nine[player] += Double(balls.filter { $0 == 9 }.count)
                }
            }
        }
        return (pocket, nine)
    }

    static func manualMisses(_ s: [String: J]) -> [Double] {
        var derived = [0.0, 0, 0]
        for event in array(s["commonEventsV7"]) {
            guard event["type"] == .string("TurnChange"), event["sourceType"] == .string("player_switch") else { continue }
            let data = event["data"] ?? .null
            let reason = truthy(data["reason"]) ? PolysciasThreeCushion.jsString(data["reason"]!) : ""
            guard reason == "miss" || reason == "dry_break" else { continue }
            let player = n(nullish(data["fromPlayer"], event["player"])) == 2 ? 2 : 1
            derived[player] += 1
        }
        return derived
    }

    static func completedTurnsFromEvents(_ s: [String: J], type: String) -> [Double] {
        var turns: [Set<String>] = [[], [], []]
        let sources: Set<String> = ["break_result", "ball_pocketed", "safety", "foul", "player_switch"]
        for event in array(s["commonEventsV7"]) {
            let source = truthy(event["sourceType"]) ? PolysciasThreeCushion.jsString(event["sourceType"]!) : ""
            guard sources.contains(source) else { continue }
            let player = n(nullish(event["data"]?["fromPlayer"], event["player"])) == 2 ? 2 : 1
            let inning = n(nullish(event["data"]?["inningBefore"], nullish(event["inningNumber"], event["data"]?["inning"])))
            guard isInteger(inning), inning >= 1 else { continue }
            let rack = type == "jpa9Ball" ? max(1, PolysciasThreeCushion.orValue(n(nullish(event["rackNumber"], event["data"]?["rack"])), 1)) : 1
            turns[player].insert("\(PolysciasInProgressSnapshot.jsNumberToString(rack)):\(PolysciasInProgressSnapshot.jsNumberToString(inning))")
        }
        return [0, Double(turns[1].count), Double(turns[2].count)]
    }

    public static func stats(_ s: [String: J]) -> Stats {
        let type = discipline(s)
        let scores = [0, n(s["scores"]?["1"]), n(s["scores"]?["2"])]
        func average(_ turns: [Double]) -> J {
            pair(turns[1] != 0 && !turns[1].isNaN ? num(toFixedNumber(scores[1] / turns[1], 3)) : .number(0),
                 turns[2] != 0 && !turns[2].isNaN ? num(toFixedNumber(scores[2] / turns[2], 3)) : .number(0))
        }
        let zero = pair(.number(0), .number(0))
        if type == "threeCushion" {
            let state = s["threeCushionStateV1"]
            let turns = [0, PolysciasThreeCushion.orZero(n(state?["completedTurns"]?["1"])), PolysciasThreeCushion.orZero(n(state?["completedTurns"]?["2"]))]
            let completed = pair(.number(turns[1]), .number(turns[2]))
            return Stats(nineBall: zero, maxRun: spread(state?["highRun"]), turnCount: completed, completedTurns: completed, average: average(turns),
                         pocketCount: zero, share: zero, shotRate: zero, manualMisses: zero)
        }
        var turnCount = [0.0, 0, 0]
        for row in array(s["rows"]) { for player in [1, 2] where !array(row[player == 1 ? "p1" : "p2"]).isEmpty { turnCount[player] += 1 } }
        let (pocket, nine) = pocketStats(s, type: type)
        let total = pocket[1] + pocket[2]
        let share = [0, total != 0 ? jsRound(pocket[1] / total * 100) : 0, total != 0 ? jsRound(pocket[2] / total * 100) : 0]
        let misses = manualMisses(s)
        func rate(_ p: Int) -> Double { pocket[p] + misses[p] > 0 ? jsRound(pocket[p] / (pocket[p] + misses[p]) * 100) : 0 }
        let maxRun = [0, PolysciasThreeCushion.jsMax(n(s["maxRun"]?["1"]), n(s["currentRun"]?["1"])), PolysciasThreeCushion.jsMax(n(s["maxRun"]?["2"]), n(s["currentRun"]?["2"]))]
        let completed = completedTurnsFromEvents(s, type: type)
        func p(_ v: [Double]) -> J { pair(num(v[1]), num(v[2])) }
        return Stats(nineBall: p(nine), maxRun: p(maxRun), turnCount: p(turnCount), completedTurns: p(completed), average: average(completed),
                     pocketCount: p(pocket), share: p(share), shotRate: pair(.number(rate(1)), .number(rate(2))), manualMisses: p(misses))
    }

    // MARK: buildScoreProgress (scoreProgressForRecordV1 on currentProgressRecordV1())

    public static func scoreProgress(_ s: [String: J]) -> (p1: [Double], p2: [Double]) {
        let type = discipline(s)
        let fallback: ([Double], [Double]) = ([0], [0])   // storedProgress() is null for the live record (no `progress`)
        let normalized: String = {
            let key = type.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "_", with: "").replacingOccurrences(of: "-", with: "")
            if key == "eightball" || key == "8ball" { return "8ball" }
            if key == "nineball" || key == "9ball" { return "9ball" }
            if key == "tenball" || key == "10ball" { return "10ball" }
            if key == "jpa9" || key == "jpa9ball" { return "jpa9" }
            if key == "straightpool" || key == "141" || key == "14.1" { return "straightPool" }
            if key == "threecushion" || key == "3c" || key == "3cushion" { return "threeCushion" }
            return "rotation"
        }()
        let commonEvents = array(s["commonEventsV7"])
        let events = commonEvents.filter { truthy($0) }
        func source(_ e: J) -> String {
            let v: J? = truthy(e["sourceType"]) ? e["sourceType"] : (truthy(e["type"]) ? e["type"] : nil)
            return v.map { PolysciasThreeCushion.jsString($0) }?.lowercased() ?? ""
        }
        func typeLower(_ e: J) -> String { truthy(e["type"]) ? PolysciasThreeCushion.jsString(e["type"]!).lowercased() : "" }
        func data(_ e: J) -> J { if case .object? = e["data"] { return e["data"]! }; return e }
        func player(_ e: J) -> Int { n(nullish(e["player"], data(e)["player"])) == 2 ? 2 : 1 }
        func inning(_ e: J) -> Double { max(1, PolysciasThreeCushion.orValue(n(nullish(e["inningNumber"], nullish(data(e)["inning"], e["inning"]))), 1)) }

        if normalized == "8ball" || normalized == "9ball" || normalized == "10ball" {
            let rackState = type == "eightBall" ? s["eightBallState"] : type == "tenBall" ? s["tenBallStateV1"] : s["nineBallStateV1"]
            let active = isRackGame(type) ? array(rackState?["rackResults"]) : []
            let disciplineResults = normalized == "10ball" ? s["tenBallStateV1"]?["rackResults"] : s["nineBallStateV1"]?["rackResults"]
            var results: [J] = !active.isEmpty ? active : array(disciplineResults)
            if results.isEmpty {
                results = events.filter { source($0) == "rack_end" || typeLower($0) == "rackend" }.map { e in
                    .object(["rack": .number(PolysciasThreeCushion.orValue(n(nullish(e["rackNumber"], nullish(data(e)["rack"], e["rack"]))), 1)),
                             "winner": .number(n(nullish(data(e)["winner"], nullish(e["winner"], e["player"]))))])
                }
            }
            guard !results.isEmpty else { return fallback }
            let ordered = results.enumerated().sorted { a, b in
                let x = PolysciasThreeCushion.orZero(n(a.element["rack"])), y = PolysciasThreeCushion.orZero(n(b.element["rack"]))
                return x != y ? x < y : a.offset < b.offset   // Array.prototype.sort is stable
            }.map(\.element)
            var p1: [Double] = [0], p2: [Double] = [0], a = 0.0, b = 0.0
            for result in ordered {
                let winner = n(nullish(result["winner"], result["player"]))
                if winner == 1 { a += 1 }
                if winner == 2 { b += 1 }
                p1.append(a); p2.append(b)
            }
            return (p1, p2)
        }
        // !commonEvents.length -> storedProgress() is null for the live record, so the reconstruction below runs.
        let scoringSources: Set<String> = ["ball_pocketed", "break_result", "carom_point", "foul", "straight_pool_three_foul"]
        let scoring = events.filter { scoringSources.contains(source($0)) || typeLower($0) == "foulpenalty" }
        if scoring.isEmpty && normalized == "threeCushion" {
            let innings = array(s["threeCushionStateV1"]?["innings"])
            if !innings.isEmpty {
                let ordered = innings.enumerated().sorted { a, b in
                    let x = PolysciasThreeCushion.orZero(n(a.element["inning"])), y = PolysciasThreeCushion.orZero(n(b.element["inning"]))
                    return x != y ? x < y : a.offset < b.offset
                }.map(\.element)
                return ([0] + ordered.map { PolysciasThreeCushion.orZero(n($0["p1Total"])) }, [0] + ordered.map { PolysciasThreeCushion.orZero(n($0["p2Total"])) })
            }
        }
        guard !scoring.isEmpty else { return fallback }
        let highest = Int(scoring.map(inning).reduce(1, max))
        var delta: [[Double]] = [[], Array(repeating: 0, count: highest + 1), Array(repeating: 0, count: highest + 1)]
        for (index, e) in scoring.enumerated() {
            let src = source(e), d = data(e), who = player(e), target = Int(inning(e))
            var points = 0.0
            if src == "ball_pocketed" || src == "carom_point" { points = PolysciasThreeCushion.orZero(n(nullish(d["points"], nullish(d["pocketCount"], d["ball"])))) }
            else if src == "break_result" { points = PolysciasThreeCushion.orZero(n(nullish(d["scoreAdded"], d["pocketPoints"]))) }
            else if normalized == "straightPool" && (src == "straight_pool_three_foul" || typeLower(e) == "foulpenalty") { points = PolysciasThreeCushion.orValue(n(d["penalty"]), -16) }
            else if normalized == "straightPool" && src == "foul" {
                if index + 1 < scoring.count {
                    let next = scoring[index + 1], nextSource = source(next)
                    if player(next) == who && (nextSource == "straight_pool_three_foul" || typeLower(next) == "foulpenalty") { continue }
                }
                let foulType = truthy(d["foulType"]) ? PolysciasThreeCushion.jsString(d["foulType"]!) : ""
                points = foulType.contains("break") ? -2 : -1
            }
            delta[who][target] += points
        }
        var p1: [Double] = [0], p2: [Double] = [0], a = 0.0, b = 0.0
        for value in 1...highest { a += delta[1][value]; b += delta[2][value]; p1.append(a); p2.append(b) }
        return (p1, p2)
    }

    // MARK: analysisSummaryV60 / buildMatchAnalysisV64

    static func analysisSummary(_ events: [J], generatedAt: String) -> J {
        var byType: [String: Double] = [:]
        var safety = [[String: Double]](repeating: ["total": 0, "success": 0, "failed": 0], count: 3)
        var foul = [[String: Double]](repeating: ["total": 0, "opening": 0, "middle": 0, "late": 0, "punished": 0, "noScore": 0], count: 3)
        for event in events {
            let type = event["type"].map { PolysciasThreeCushion.jsString($0) } ?? "undefined"
            byType[type, default: 0] += 1
            let p = n(event["player"]) == 2 ? 2 : 1
            if event["type"] == .string("safety") { safety[p]["total"]! += 1 }
            if event["type"] == .string("safety_result") {
                if event["outcome"] == .string("success") { safety[p]["success"]! += 1 }
                if event["outcome"] == .string("failed") { safety[p]["failed"]! += 1 }
            }
            if event["type"] == .string("foul") {
                foul[p]["total"]! += 1
                if case .string(let phase)? = event["phase"], ["opening", "middle", "late"].contains(phase) { foul[p][phase]! += 1 }
            }
            if event["type"] == .string("foul_result") {
                if event["outcome"] == .string("opponent_scored") { foul[p]["punished"]! += 1 }
                if event["outcome"] == .string("no_score") { foul[p]["noScore"]! += 1 }
            }
        }
        func player(_ p: Int) -> J {
            var sv = safety[p].mapValues { J.number($0) }, fv = foul[p].mapValues { J.number($0) }
            let judged = safety[p]["success"]! + safety[p]["failed"]!
            sv["successRate"] = judged != 0 ? .number(jsRound(safety[p]["success"]! / judged * 100)) : .null
            let foulJudged = foul[p]["punished"]! + foul[p]["noScore"]!
            fv["punishedRate"] = foulJudged != 0 ? .number(jsRound(foul[p]["punished"]! / foulJudged * 100)) : .null
            return .object(["safety": .object(sv), "foul": .object(fv)])
        }
        return .object(["schemaVersion": .number(analysisSchemaVersion), "eventCount": .number(Double(events.count)),
                        "byType": .object(byType.mapValues { .number($0) }), "players": pair(player(1), player(2)), "generatedAt": .string(generatedAt)])
    }

    static func playerAnalysis(_ player: J, _ opponent: J, _ summaryPlayer: J?, won: Bool, events: [J], playerNumber: Int,
                               t: (String, [String: String]) -> String) -> J {
        func s(_ d: Double) -> String { PolysciasInProgressSnapshot.jsNumberToString(d) }
        let shotRate = n(player["shotRate"])
        let maxRun = PolysciasThreeCushion.orZero(n(player["maxRun"]))
        let foulCount = PolysciasThreeCushion.orZero(n(player["fouls"]))
        let safetyCount = PolysciasThreeCushion.orZero(n(player["safety"]))
        let score = PolysciasThreeCushion.orZero(n(player["score"]))
        let opponentScore = PolysciasThreeCushion.orZero(n(opponent["score"]))
        let safetyData = summaryPlayer?["safety"] ?? .object([:])
        let foulData = summaryPlayer?["foul"] ?? .object([:])
        let playerEvents = events.filter { n($0["player"]) == Double(playerNumber) }
        let breakEvents = playerEvents.filter { $0["type"] == .string("break_result") }
        func label(_ e: J) -> String {
            let v: J? = truthy(e["resultLabel"]) ? e["resultLabel"] : (truthy(e["result"]) ? e["result"] : nil)
            return v.map { PolysciasThreeCushion.jsString($0) } ?? ""
        }
        let scoredLabels = ["ONE", "TWO", "TWO_OR_MORE", "THREE_OR_MORE"].map(resultLabel)
        let troubleLabels = ["SCRATCH", "BREAK_FAILED", "BREAK_FOUL", "ILLEGAL"].map(resultLabel)
        let breakScored = breakEvents.filter { scoredLabels.contains(label($0)) }.count
        let breakNoScore = breakEvents.filter { label($0) == resultLabel("NO_SCORE") }.count
        let breakTrouble = breakEvents.filter { truthy($0["scratch"]) || truthy($0["breakFailed"]) || truthy($0["breakFoul"]) || truthy($0["illegalBreak"]) || troubleLabels.contains(label($0)) }.count
        let breakRunOuts = breakEvents.filter { truthy($0["breakRunOut"]) }.count
        var strengths: [String] = [], challenges: [String] = []
        let scoreGap = abs(score - opponentScore)
        if shotRate.isFinite {
            let r = s(jsRound(shotRate))
            if shotRate >= 80 { strengths.append(t("p3.5bc518ba", ["round": r])) }
            else if shotRate >= 70 { strengths.append(t("p3.e0fbb64a", ["round": r])) }
            else if shotRate < 45 { challenges.append(t("p3.b6224eea", ["round": r])) }
            else if shotRate < 60 { challenges.append(t("p3.47d62ccd", ["round": r])) }
        }
        if maxRun >= 45 { strengths.append(t("p3.9da4af20", ["maxRun": s(maxRun)])) }
        else if maxRun >= 25 { strengths.append(t("p3.c8cbed98", ["maxRun": s(maxRun)])) }
        else if maxRun > 0 && maxRun < 12 { challenges.append(t("p3.effee5dc", ["maxRun": s(maxRun)])) }
        let successRateValue = safetyData["successRate"]
        if let successRateValue, successRateValue != .null {
            let rate = PolysciasThreeCushion.orZero(n(successRateValue))
            if rate >= 80 { strengths.append(t("p3.727ee5a8", ["rate": s(rate)])) }
            else if rate >= 60 { strengths.append(t("p3.090c06f3", ["rate": s(rate)])) }
            else if safetyCount > 0 { challenges.append(t("p3.d9eb8e34", ["rate": s(rate)])) }
        } else if safetyCount >= 3 {
            strengths.append(t("p3.1670cac5", ["safetyCount": s(safetyCount), "count": s(safetyCount)]))
        }
        if foulCount == 0 {
            strengths.append(t("p3.bceae47e", [:]))
        } else {
            let late = PolysciasThreeCushion.orZero(n(foulData["late"]))
            let punishedValue = foulData["punishedRate"]
            let punishedRate: Double? = (punishedValue == nil || punishedValue == .null) ? nil : n(punishedValue)
            if late >= 2 { challenges.append(t("p3.b594ba0d", ["late": s(late)])) }
            else if late == 1 { challenges.append(t("p3.e5eadb71", [:])) }
            else if foulCount >= 3 { challenges.append(t("p3.4306447b", ["foulCount": s(foulCount), "count": s(foulCount)])) }
            if let punishedRate, punishedRate >= 60 { challenges.append(t("p3.c6a6692a", ["punishedRate": s(punishedRate)])) }
            else if let punishedRate, punishedRate < 40, foulCount < 3 { challenges.append(t("p3.3f2228fd", [:])) }
        }
        if !breakEvents.isEmpty {
            if breakRunOuts > 0 { strengths.append(t("p3.839dbc78", ["breakRunOuts": String(breakRunOuts), "count": String(breakRunOuts)])) }
            if breakScored == breakEvents.count && breakTrouble == 0 { strengths.append(t("p3.e8251ef2", ["length": String(breakEvents.count)])) }
            else if breakScored > 0 && breakTrouble == 0 { strengths.append(t("p3.1de5c910", ["length": String(breakEvents.count), "breakScored": String(breakScored)])) }
            if breakTrouble > 0 { challenges.append(t("p3.23737b92", ["breakTrouble": String(breakTrouble)])) }
            else if breakNoScore >= 2 { challenges.append(t("p3.28f09f36", ["breakNoScore": String(breakNoScore)])) }
        }
        let scores = ["score": s(score), "opponentScore": s(opponentScore)]
        if won && score > opponentScore {
            if scoreGap >= 60 { strengths.insert(t("p3.1707657e", scores), at: 0) }
            else if scoreGap <= 15 { strengths.insert(t("p3.6cc68d68", scores), at: 0) }
            else { strengths.insert(t("p3.99cc7115", scores), at: 0) }
        }
        if !won && score < opponentScore {
            if scoreGap <= 15 { challenges.insert(t("p3.60cc6aab", scores), at: 0) }
            else { challenges.insert(t("p3.3183eaf8", scores), at: 0) }
        }
        let safetyRate = PolysciasThreeCushion.orZero(n(safetyData["successRate"]))
        var style = t("p3.4ddbe44c", [:])
        if maxRun >= 35 && shotRate.isFinite && shotRate >= 70 { style = t("p3.241dbba7", [:]) }
        else if safetyCount >= 2 && safetyRate >= 70 { style = t("p3.ca423c82", [:]) }
        else if foulCount == 0 && shotRate.isFinite && shotRate >= 65 { style = t("p3.da2f3e85", [:]) }
        else if maxRun >= 25 && safetyCount >= 2 && safetyRate >= 60 { style = t("p3.30d4d541", [:]) }
        else if maxRun >= 30 { style = t("p3.e7de8626", [:]) }
        let strength = strengths.first ?? t("p3.58f09a5b", [:])
        let challenge = challenges.first ?? t("p3.da989e34", [:])
        return .object(["style": .string(style), "strength": .string(strength), "challenge": .string(challenge), "overview": .string("\(strength) \(challenge)"),
                        "strengths": .array(strengths.prefix(3).map { .string($0) }), "challenges": .array(challenges.prefix(3).map { .string($0) })])
    }

    static func matchAnalysis(winner: Double, players: J, summary: J, recordingMode: J?, events: [J], generatedAt: String,
                              t: (String, [String: String]) -> String) -> J {
        var result: [String: J] = ["version": .number(2), "method": .string("rule_based_enhanced"), "generatedAt": .string(generatedAt)]
        put(&result, "recordingMode", recordingMode)
        var byPlayer: [String: J] = [:]
        for p in [1, 2] {
            let opponent = p == 1 ? 2 : 1
            byPlayer[String(p)] = playerAnalysis(players[String(p)] ?? .null, players[String(opponent)] ?? .null, summary["players"]?[String(p)],
                                                 won: winner == Double(p), events: events, playerNumber: p, t: t)
        }
        result["players"] = .object(byPlayer)
        result["note"] = .string(recordingMode == .string("detail") ? t("p3.f9f915cf", [:]) : t("p3.547cd49d", [:]))
        return .object(result)
    }

    // MARK: saveCurrentMatchRecord (the record object)

    /// The completed record for the ended match in `s` (the snapshot right after the winning step). `winner` is 0 for a draw.
    /// The record ID is the match session ID (`currentGameSessionIdV104 || currentGameRecordIdV100`), as the Web engine uses it.
    public static func build(snapshot s: [String: J], winner: Double, endedAt: String, language: String, catalog: PolysciasCatalog) -> J? {
        let recordId: J? = truthy(s["currentGameSessionIdV104"]) ? s["currentGameSessionIdV104"] : truthy(s["currentGameRecordIdV100"]) ? s["currentGameRecordIdV100"] : nil
        guard let recordId else { return nil }   // a falsy session ID is outside the ported domain (the engines refuse it on entry)
        func t(_ key: String, _ params: [String: String]) -> String { catalog.t(key, language, params) }
        let type = discipline(s)
        let stats = Self.stats(s)
        let progress = scoreProgress(s)
        let rackState = type == "eightBall" ? s["eightBallState"] : type == "tenBall" ? s["tenBallStateV1"] : s["nineBallStateV1"]
        let rackSettings = type == "tenBall" ? s["tenBallSettingsV1"] : s["nineBallSettingsV1"]
        var record: [String: J] = [
            "id": recordId, "gameType": s["activeGameTypeV1"] ?? .string("rotation"), "recordSchemaVersion": .number(recordSchemaVersion),
            "createdByAppVersion": .string(appVersion), "playedAt": .string(endedAt),
            "startedAt": truthy(s["currentGameStartedAt"]) ? s["currentGameStartedAt"]! : .string(endedAt), "endedAt": .string(endedAt),
            "winner": .number(winner), "result": .string(winner == 0 ? "draw" : "win")
        ]
        put(&record, "inning", s["inning"])
        put(&record, "rack", s["rack"])
        if type == "jpa9Ball" {
            record["jpa9"] = .object(["skillLevels": spread(s["jpa9SkillLevelsV1"]), "targetPoints": spread(s["goals"]),
                                      "deadBalls": .array(array(s["deadBallsV1"])), "deadBallEvents": s["jpaDeadEventsV1"] ?? .null])
        } else { record["jpa9"] = .null }
        if type == "nineBall" {
            var o: [String: J] = [:]
            put(&o, "settings", s["nineBallSettingsV1"]); put(&o, "consecutiveFouls", rackState?["consecutiveFouls"])
            put(&o, "ballInHandFor", rackState?["ballInHandFor"]); put(&o, "initialBreaker", rackState?["initialBreaker"]); put(&o, "rackResults", rackState?["rackResults"])
            record["nineBall"] = .object(o)
        } else { record["nineBall"] = .null }
        if type == "tenBall" {
            var o: [String: J] = [:]
            put(&o, "settings", s["tenBallSettingsV1"]); put(&o, "consecutiveFouls", rackState?["consecutiveFouls"])
            put(&o, "ballInHandFor", rackState?["ballInHandFor"]); put(&o, "initialBreaker", rackState?["initialBreaker"]); put(&o, "rackResults", rackState?["rackResults"])
            put(&o, "spotEvents", rackState?["spotEvents"])
            record["tenBall"] = .object(o)
        } else { record["tenBall"] = .null }
        if type == "straightPool" {
            let st = s["straightPoolStateV1"]
            var o: [String: J] = [:]
            put(&o, "settings", s["straightPoolSettingsV1"]); put(&o, "consecutiveFouls", st?["consecutiveFouls"]); put(&o, "openingBreaker", st?["openingBreaker"])
            put(&o, "rackCycle", st?["rackCycle"]); put(&o, "spotEvents", st?["spotEvents"]); put(&o, "rerackEvents", st?["rerackEvents"])
            put(&o, "openingBreakEvents", st?["openingBreakEvents"])
            record["straightPool"] = .object(o)
        } else { record["straightPool"] = .null }
        if type == "threeCushion" {
            let settings = s["threeCushionSettingsV1"], st = s["threeCushionStateV1"]
            var o: [String: J] = ["settings": spread(settings), "drawAt25": .bool(truthy(settings?["drawAt25"])), "draw": .bool(winner == 0),
                                  "targetPoints": spread(s["goals"]), "currentInning": .number(PolysciasThreeCushion.orValue(n(st?["currentInning"]), 1)),
                                  "completedTurns": spread(st?["completedTurns"]), "highRun": spread(st?["highRun"]),
                                  "averages": pair(.number(PolysciasThreeCushion.orZero(n(stats.average["1"]))), .number(PolysciasThreeCushion.orZero(n(stats.average["2"])))),
                                  "innings": truthy(st?["innings"]) ? st!["innings"]! : .array([])]
            put(&o, "ruleVariant", settings?["variant"])
            record["threeCushion"] = .object(o)
        } else { record["threeCushion"] = .null }
        if isRackGame(type) { record["breakRule"] = rackSettings?["breakRule"] ?? nil } else { record["breakRule"] = .null }
        if isRackGame(type) { put(&record, "initialBreaker", rackState?["initialBreaker"]) } else { put(&record, "initialBreaker", s["startingPlayer"]) }
        if type == "eightBall" {
            record["breakRule"] = .string("alternate")
            record["initialBreaker"] = s["startingPlayer"]
            record["eightBall"] = rackState
            record["eightBallRows"] = s["rows"]
        }
        record["rackResults"] = isRackGame(type) ? .array(array(rackState?["rackResults"])) : .array([])
        put(&record, "category", s["currentMatchCategoryV38"])
        put(&record, "season", s["currentMatchSeasonV38"])
        put(&record, "playerReflections", s["currentPlayerReflectionsV841"])
        put(&record, "reflection", s["currentGameReflectionV840"])
        let rule: J = type == "eightBall" ? .object(["id": .string("eightBall"), "displayName": .string("8-Ball"), "ballCount": .number(15)]) : billiardRules[type] ?? billiardRules["rotation"] ?? .null
        record["rulesEngine"] = .object(["schemaVersion": .number(2), "gameplayEventVersion": .string("7.2.0"), "ruleId": rule["id"] ?? .null, "ruleSnapshot": rule])
        var eventLog: [String: J] = ["schemaVersion": .number(commonEventSchemaVersion), "undoModel": .string("snapshot_rebuild_with_event_invalidation_v7.2")]
        put(&eventLog, "events", s["commonEventsV7"]); put(&eventLog, "journal", s["commonEventJournalV72"]); put(&eventLog, "undoCount", s["undoOperationSequenceV72"])
        record["eventLog"] = .object(eventLog)
        let analysisEvents = array(s["analysisEventsV60"])
        let summary = analysisSummary(analysisEvents, generatedAt: endedAt)
        record["progress"] = .object(["p1": .array(progress.p1.map(num)), "p2": .array(progress.p2.map(num))])
        let scores = [0, n(s["scores"]?["1"]), n(s["scores"]?["2"])]
        let pocketFromEvents = pocketStats(s, type: type).pocket
        let missesFromEvents = manualMisses(s)
        record["consistencyAudit"] = .object([
            "schemaVersion": .number(1), "source": .string("active_common_event_log"), "checkedAt": .string(endedAt),
            "scoreMatchesProgress": .bool(PolysciasThreeCushion.orZero(progress.p1.last ?? .nan) == PolysciasThreeCushion.orZero(scores[1])
                                          && PolysciasThreeCushion.orZero(progress.p2.last ?? .nan) == PolysciasThreeCushion.orZero(scores[2])),
            "activeEventCount": .number(Double(array(s["commonEventsV7"]).count)),
            "pocketCountsMatchEvents": .bool(PolysciasThreeCushion.orZero(n(stats.pocketCount["1"])) == pocketFromEvents[1] && PolysciasThreeCushion.orZero(n(stats.pocketCount["2"])) == pocketFromEvents[2]),
            "manualMissesMatchEvents": .bool(PolysciasThreeCushion.orZero(n(stats.manualMisses["1"])) == missesFromEvents[1] && PolysciasThreeCushion.orZero(n(stats.manualMisses["2"])) == missesFromEvents[2])
        ])
        func playerName(_ p: Int) -> J { if case .string(let name)? = s["playerNames"]?[String(p)] { return .string(name) }; return .string("Player \(p)") }
        func playerRecord(_ p: Int) -> J {
            let k = String(p)
            var o: [String: J] = ["name": playerName(p),
                                  "registeredPlayerId": truthy(s["selectedRegisteredPlayer"]?[k]) ? s["selectedRegisteredPlayer"]![k]! : .null,
                                  "skillLevel": type == "jpa9Ball" ? (s["jpa9SkillLevelsV1"]?[k] ?? .null) : .null,
                                  "completedTurns": num(n(nullish(stats.completedTurns[k], nullish(stats.turnCount[k], .number(0))))),
                                  "average": num(PolysciasThreeCushion.orZero(n(stats.average[k])))]
            put(&o, "goal", s["goals"]?[k]); put(&o, "score", s["scores"]?[k]); put(&o, "safety", s["safety"]?[k]); put(&o, "fouls", s["fouls"]?[k])
            put(&o, "breaks", s["breakCount"]?[k]); put(&o, "maxRun", stats.maxRun[k]); put(&o, "share", stats.share[k]); put(&o, "misses", stats.manualMisses[k])
            put(&o, "pocketCount", stats.pocketCount[k]); put(&o, "shotRate", stats.shotRate[k])
            return .object(o)
        }
        let players = pair(playerRecord(1), playerRecord(2))
        record["players"] = players
        var analysis: [String: J] = ["schemaVersion": .number(analysisSchemaVersion), "events": .array(analysisEvents), "summary": summary]
        analysis["report"] = matchAnalysis(winner: winner, players: players, summary: summary, recordingMode: s["recordingModeV611"], events: analysisEvents,
                                           generatedAt: endedAt, t: t)
        record["analysis"] = .object(analysis)
        return .object(record)
    }

    // MARK: history (readMatchRecords / normalizeMatchRecordV680 / persistMatchRecordsOnlyV161)

    public enum HistoryError: Error, Equatable { case notAnArray }

    /// `readMatchRecords()`: the stored list with entries lacking an id or players dropped and each record normalized.
    /// A stored value that is not a JSON array is reported (the Web engine would move it aside as corrupted and start an empty list;
    /// the native session stops instead, so nothing is overwritten).
    public static func readHistory(_ raw: String?) throws -> [J] {
        guard let raw, !raw.isEmpty else { return [] }
        guard let value = try? PolysciasJSONText.decode(raw), case .array(let items) = value else { throw HistoryError.notAnArray }
        return items.filter { truthy($0) && truthy($0["id"]) && truthy($0["players"]) }.map(normalize)
    }

    static func normalize(_ record: J) -> J {
        guard case .object(var o) = record else { return record }
        o["gameType"] = truthy(o["gameType"]) ? o["gameType"]! : .string("rotation")
        o["recordSchemaVersion"] = .number(PolysciasThreeCushion.orValue(n(o["recordSchemaVersion"]), 1))
        o["createdByAppVersion"] = truthy(o["createdByAppVersion"]) ? o["createdByAppVersion"]! : .string("legacy")
        return .object(o)
    }

    /// `deleteHistoricalRecordV35(recordId)` (after its confirm): a destructive backup of that record only
    /// (`rotationScoreboard.beforeDelete.<ms>`, reason "delete-match-record"), then the list without it. Returns the backup key, nil if absent.
    public static func deleteRecord(id: String, store: PolysciasNativeStore, nowMillis: Double, nowISO: String) throws -> String? {
        let records = try readHistory(try store.value(forKey: historyKey))
        guard let record = records.first(where: { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id }) else { return nil }
        let categories = PolysciasPlayerLibrary.jsonArray(try store.value(forKey: "rotationScoreboard.matchCategories.v1"))
        let seasons = PolysciasPlayerLibrary.jsonArray(try store.value(forKey: "rotationScoreboard.matchSeasons.v1"))
        let snapshot: J = .object([
            "schemaVersion": .string("1.0-RC59"), "reason": .string("delete-match-record"), "createdAt": .string(nowISO),
            "players": .array([]), "matchRecords": .array([record]), "matchCategories": .array(categories), "matchSeasons": .array(seasons),
            "deletedRecordId": .string(id), "backupScope": .string("deleted-match-only")
        ])
        let key = "\(try store.beforeDeletePrefix()).\(PolysciasInProgressSnapshot.jsNumberToString(nowMillis))"
        try store.setValue(String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self), forKey: key)
        try store.setValue(encodeHistory(records.filter { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) != id }), forKey: historyKey)
        return key
    }

    public static func encodeHistory(_ records: [J]) throws -> String {
        let data = try JSONEncoder().encode(J.array(records))
        return String(decoding: data, as: UTF8.self)
    }
}
