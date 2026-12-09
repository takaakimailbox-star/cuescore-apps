import Foundation

// Polyscias full-native Gate2 (2026-11-25): the existing SwiftUI score screen's payload, built natively from the engine state.
//
// The Gate1 app read this payload from the Web screen (CueScoreBridgeViewController `scorePayload()`). Here the same fields are
// derived from the snapshot with the public Build99 rules (renderBalls, updateButtons, the score-screen labels and the break screen),
// and every text comes from the shipped catalogs (PolysciasCatalog.json, copied unchanged). Compared with the bridge payload run on
// the public Build99 screen in ja / en / zh-Hans (tests/fixtures/polyscias-swiftui/score-payload-oracle.json).

/// The shipped i18n catalogs and the lookup rules of i18n-v1.js: language -> "ja" fallback -> the key itself; {name} placeholders.
public struct PolysciasCatalog {
    public let catalogs: [String: [String: PolysciasJSONValue]]
    public let fallback: String
    public let ballColors: [String: String]

    public init(catalogs: [String: [String: PolysciasJSONValue]], fallback: String = "ja", ballColors: [String: String]) {
        self.catalogs = catalogs; self.fallback = fallback; self.ballColors = ballColors
    }

    public static func load(_ data: Data) throws -> PolysciasCatalog {
        struct Resource: Decodable { let fallback: String; let catalogs: [String: [String: PolysciasJSONValue]]; let ballColors: [String: String] }
        let resource = try JSONDecoder().decode(Resource.self, from: data)
        return PolysciasCatalog(catalogs: resource.catalogs, fallback: resource.fallback, ballColors: resource.ballColors)
    }

    public func t(_ key: String, _ language: String, _ params: [String: String] = [:]) -> String {
        guard var value = catalogs[language]?[key] ?? catalogs[fallback]?[key] else { return key }
        // Plural entries (i18n-v1.js t()): Intl.PluralRules(language).select(Number(params.count)), else "other"; en-US is "one" only for 1,
        // ja-JP / zh-CN always "other".
        if case .object(let forms) = value {
            let count = params["count"].map { PolysciasInProgressSnapshot.stringToNumber($0) } ?? .nan
            let form = count.isFinite && language == "en" && count == 1 ? "one" : "other"
            guard let chosen = forms[form] ?? forms["other"] else { return key }
            value = chosen
        }
        guard case .string(let template) = value else { return key }
        guard !params.isEmpty else { return template }
        var out = ""
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "{", let close = template[index...].firstIndex(of: "}") {
                let name = String(template[template.index(after: index)..<close])
                if !name.isEmpty, name.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }), let value = params[name] {
                    out += value; index = template.index(after: close); continue
                }
            }
            out.append(template[index]); index = template.index(after: index)
        }
        return out
    }
}

public enum PolysciasScorePayloadBuilder {
    public static let defaultAvatar = "assets/icons/avatar/default/avatar_default_silhouette.png"
    static let titles: [String: String] = ["rotation": "Rotation", "eightBall": "8-Ball", "nineBall": "9-Ball", "tenBall": "10-Ball", "straightPool": "14-1", "jpa9Ball": "JPA 9-Ball", "threeCushion": "3 Cushion"]
    static let disciplineIds: [String: String] = ["eightBall": "8ball", "nineBall": "9ball", "tenBall": "10ball", "jpa9Ball": "jpa9", "straightPool": "straightPool", "threeCushion": "threeCushion"]

    /// - Parameters:
    ///   - canMarkDead: whether the JPA dead action would apply now (`canMarkJPADeadV1()`), computed by the session on a copy of the engine.
    ///   - startedAt: `currentGameStartedAt`, shown as H:mm in `timeZone` (the Web screen formats it once on resume).
    ///   - startedThisLaunch: the match was started with startProGame() in this app process. Only startProGame() writes the JPA
    ///     "SL {p} · 目標" goal labels and updateGame() never rewrites them for JPA, so a JPA match resumed at launch keeps the
    ///     HTML default "Race to" (public e755 index.html 8197/8206, 15271-15272, 14154-14174).
    public static func payload(snapshot s: [String: PolysciasJSONValue], undoDepth: Int, language: String, catalog: PolysciasCatalog,
                               timeZone: TimeZone, canMarkDead: Bool, startedThisLaunch: Bool = false,
                               avatarSource: (Int) -> String = { _ in defaultAvatar }) -> PolysciasJSONValue {
        func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
        func str(_ value: PolysciasJSONValue?) -> String {
            switch value {
            case .number(let n)?: return PolysciasInProgressSnapshot.jsNumberToString(n)
            case .string(let text)?: return text
            case .bool(let b)?: return b ? "true" : "false"
            case nil, .null?: return ""
            default: return ""
            }
        }
        func truthy(_ key: String) -> Bool { PolysciasThreeCushion.jsTruthy(s[key]) }
        let type: String = { if case .string(let text)? = s["activeGameTypeV1"] { return text }; return "rotation" }()
        let current = PolysciasThreeCushion.jsNumber(s["current"]) == 2 ? 2 : 1
        let ballCount = type == "nineBall" || type == "jpa9Ball" ? 9 : type == "tenBall" ? 10 : 15
        var used: [Double] = []
        if case .array(let items)? = s["usedBalls"] { used = items.compactMap { if case .number(let n) = $0 { return n }; return nil } }
        let rackEnded = truthy("rackEnded"), foulLocked = truthy("foulLocked"), gameEnded = truthy("gameEnded"), review = truthy("reviewMode")

        func name(_ n: Int) -> String {
            if case .string(let text)? = s["playerNames"]?[String(n)] { return text }
            return "Player \(n)"
        }
        /// updateGame(): Rotation / 14-1 show the consecutive-foul warning in the goal label (2 -> p3.62b6556c, 3 -> p3.31e862b0).
        func foulGoalLabel(_ stateKey: String, _ n: Int) -> String {
            let fouls = PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s[stateKey]?["consecutiveFouls"]?[String(n)]), 0)
            return fouls == 2 ? t("p3.62b6556c") : fouls == 3 ? t("p3.31e862b0") : t("p3.01839d07")
        }
        func goalLabel(_ n: Int) -> String {
            switch type {
            case "rotation": return foulGoalLabel("rotationStateV1", n)
            case "straightPool": return foulGoalLabel("straightPoolStateV1", n)
            case "threeCushion": return t("p3.4746cc5f")
            case "jpa9Ball": return startedThisLaunch ? t("p3.9bf029ff", ["p": str(s["jpa9SkillLevelsV1"]?[String(n)])]) : "Race to"
            default: return "Race to"
            }
        }
        let players: [PolysciasJSONValue] = [1, 2].map { n in
            .object(["name": .string(name(n)), "avatarSource": .string(avatarSource(n)), "score": .string(str(s["scores"]?[String(n)])),
                     "goalLabel": .string(goalLabel(n)), "goal": .string(str(s["goals"]?[String(n)])), "active": .bool(current == n)])
        }
        if type == "threeCushion" {
            return threeCushionPayload(snapshot: s, undoDepth: undoDepth, players: players, current: current, name: name, t: t, str: str,
                                       review: review, gameEnded: gameEnded, catalog: catalog, startTime: t("p3.768d7954", ["cueDate": startedAt(s, timeZone)]))
        }
        let status: PolysciasJSONValue = type == "eightBall" ? .object(["rackLabel": .string(t("p3.e03b7761")), "rack": .string(str(s["rack"])), "inningLabel": .string(t("p3.36e33545")), "inning": .string(str(s["inning"]))]) : type == "jpa9Ball" ? .object([
            "rackLabel": .string(t("p3.e03b7761")), "rack": .string(str(s["rack"])), "inningLabel": .string(t("p3.36e33545")),
            "inning": .string(str(s["inning"])), "deadLabel": .string(t("p3.393999a9")), "dead": .string(String(deadCount(s)))
        ]) : .null
        let balls: [PolysciasJSONValue] = (1...ballCount).map { number in
            let isUsed = used.contains(Double(number))
            return .object(["number": .number(Double(number)), "used": .bool(isUsed), "disabled": .bool(isUsed || rackEnded || foulLocked || gameEnded || review),
                            "accessibility": .string(t("p3.8a322512", ["number": String(number), "p": isUsed ? t("p3.c421f554") : ""]))])
        }
        func action(_ id: String, _ label: String, _ disabled: Bool, _ accessibility: String? = nil) -> PolysciasJSONValue {
            .object(["id": .string(id), "label": .string(label), "disabled": .bool(disabled), "accessibility": .string(accessibility ?? label)])
        }
        let locked = rackEnded || foulLocked || gameEnded || review
        var actions: [PolysciasJSONValue] = []
        if type == "jpa9Ball" { actions.append(action("jpaDeadBtnV1", t("p3.393999a9"), !canMarkDead || locked, t("p3.7310d74f"))) }
        actions.append(action("proSafetyBtn", t("p3.b057ac3f"), locked))
        actions.append(action("proFoulBtn", t("p3.4923e874"), locked))
        actions.append(action("proSwitchBtn", t("p3.c3551739"), rackEnded || gameEnded || review))
        actions.append(action("proUndoBtn", t("p3.60a1005b"), undoDepth == 0))

        func item(_ value: PolysciasJSONValue) -> PolysciasJSONValue {
            switch value {
            case .number(let n): return .object(["kind": .string("ball"), "number": .number(n)])
            case .object(let o) where o["type"] == .string("jpa_dead"): return .object(["kind": .string("dead"), "number": .number(PolysciasThreeCushion.jsNumber(o["ball"]))])
            default: return .object(["kind": .string("symbol"), "symbol": .string(PolysciasThreeCushion.jsString(value))])
            }
        }
        var log: [PolysciasJSONValue] = []
        if case .array(let rows)? = s["rows"] {
            for (index, row) in rows.enumerated() {
                func list(_ key: String) -> [PolysciasJSONValue] { if case .array(let a)? = row[key] { return a.map(item) }; return [] }
                let rack = PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(row["rack"]), 1)
                log.append(.object(["rack": .number(rack), "label": .string(str(row["label"])), "p1": .array(list("p1")), "p2": .array(list("p2")), "active": .bool(index == rows.count - 1)]))
            }
        }
        var breakPrompt: PolysciasJSONValue = .null
        if let breaker = s["pendingBreakPlayerV61"], breaker != .null {
            let selectedBreaker = PolysciasThreeCushion.jsNumber(breaker) == 2 ? 2 : 1
            var picks: [Double] = []
            if case .array(let items)? = s["pendingBreakBallsV696"] { picks = items.compactMap { if case .number(let n) = $0 { return n }; return nil } }
            let startsNextRack = truthy("pendingBreakStartsNextRackV1")
            breakPrompt = .object([
                "lead": .string(t("p3.f4d27722")), "backAccessibility": .string(t("p3.60a1005b")), "breaker": .number(Double(selectedBreaker)),
                "players": .array([1, 2].map { n in .object(["slot": .number(Double(n)), "name": .string(name(n)), "avatarSource": .string(avatarSource(n)), "selected": .bool(selectedBreaker == n)]) }),
                "balls": .array((1...ballCount).map { number in
                    .object(["number": .number(Double(number)), "selected": .bool(picks.contains(Double(number))), "disabled": .bool(!startsNextRack && used.contains(Double(number)))])
                }),
                "scratchLabel": .string(t("p3.736d8486")), "scratchOn": .bool(truthy("pendingBreakScratchV696")),
                "pushOutVisible": .bool(false), "pushOutLabel": .string(t("p3.3e40a616")), "pushOutOn": .bool(truthy("pendingBreakPushOutV695")),
                "saveLabel": .string("OK"), "saveEnabled": .bool(true)
            ])
        }
        return .object([
            "discipline": .string(disciplineIds[type] ?? "rotation"), "title": .string(titles[type] ?? "Rotation"),
            "startTime": .string(t("p3.768d7954", ["cueDate": startedAt(s, timeZone)])), "backAccessibility": .string(t("p3.60a1005b")),
            "players": .array(players), "turnArrowToward": .number(Double(current)), "status": status, "balls": .array(balls),
            "actions": .array(actions), "log": .array(log), "breakPrompt": breakPrompt,
            "ballColors": .object(catalog.ballColors.mapValues { .string($0) })
        ])
    }

    static func startedAt(_ s: [String: PolysciasJSONValue], _ timeZone: TimeZone) -> String {
        guard case .string(let iso)? = s["currentGameStartedAt"], let date = ISO8601DateFormatter.polyscias.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "" }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return "\(parts.hour ?? 0):" + String(format: "%02d", parts.minute ?? 0)
    }

    /// The public 3 Cushion board (index.html 8229-8264 markup, renderLog() 13777-13791, updateGame() 14164-14167, updateButtons()
    /// 14035-14059): run in play, the innings table (name | INN | name, the live inning appended when missing, the current inning
    /// circled, cell: null -> "", positive -> the number, else "-"), and +1 / switch / Undo. No balls, no rack log.
    static func threeCushionPayload(snapshot s: [String: PolysciasJSONValue], undoDepth: Int, players: [PolysciasJSONValue], current: Int,
                                    name: (Int) -> String, t: (String, [String: String]) -> String, str: (PolysciasJSONValue?) -> String,
                                    review: Bool, gameEnded: Bool, catalog: PolysciasCatalog, startTime: String) -> PolysciasJSONValue {
        let state = s["threeCushionStateV1"]
        var innings: [PolysciasJSONValue] = []
        if case .array(let items)? = state?["innings"] { innings = items }
        let currentInning = max(1, PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state?["currentInning"]), 1))
        if !innings.contains(where: { PolysciasThreeCushion.jsNumber($0["inning"]) == currentInning }) {
            innings.append(.object(["inning": .number(currentInning), "p1": .null, "p2": .null, "p1Total": .number(0), "p2Total": .number(0)]))
        }
        func cell(_ points: PolysciasJSONValue?) -> String {
            switch points {
            case nil, .null?: return ""
            default:
                let n = PolysciasThreeCushion.jsNumber(points)
                return n.isFinite && n > 0 ? PolysciasInProgressSnapshot.jsNumberToString(n) : "-"
            }
        }
        let rows: [PolysciasJSONValue] = innings.map { item in
            .object(["p1": .string(cell(item["p1"])), "inning": .string(str(item["inning"])), "p2": .string(cell(item["p2"])),
                     "current": .bool(PolysciasThreeCushion.jsNumber(item["inning"]) == currentInning)])
        }
        let run = PolysciasThreeCushion.jsTruthy(state?["currentRun"]) ? str(state?["currentRun"]) : "0"
        func action(_ id: String, _ strong: String, _ label: String, _ accessibility: String, _ disabled: Bool) -> PolysciasJSONValue {
            .object(["id": .string(id), "strong": .string(strong), "label": .string(label), "disabled": .bool(disabled), "accessibility": .string(accessibility)])
        }
        return .object([
            "discipline": .string("threeCushion"), "title": .string("3 Cushion"), "startTime": .string(startTime),
            "backAccessibility": .string(t("p3.60a1005b", [:])), "players": .array(players), "turnArrowToward": .number(Double(current)),
            "status": .null, "balls": .array([]), "log": .array([]), "breakPrompt": .null,
            "actions": .array([
                action("threeCushionAddV1", "+1", t("p3.ce15fc22", [:]), t("p3.c9de2406", [:]), gameEnded || review),
                action("threeCushionSwitchV1", t("p3.b082c858", [:]), t("p3.1ff1a80d", [:]), t("p3.f775865e", [:]), gameEnded || review),
                action("threeCushionUndoV1", "", t("p3.60a1005b", [:]), t("p3.c47b2f35", [:]), undoDepth == 0)
            ]),
            "threeCushion": .object(["runLabel": .string(t("p3.c34469e9", [:])), "runValue": .string(run),
                                     "head": .array([.string(name(1)), .string("INN"), .string(name(2))]), "rows": .array(rows)]),
            "ballColors": .object(catalog.ballColors.mapValues { .string($0) })
        ])
    }

    /// The JPA dead count shown on the score screen (`jpaDeadCountV1`).
    static func deadCount(_ s: [String: PolysciasJSONValue]) -> Int {
        if case .array(let dead)? = s["deadBallsV1"] { return dead.count }
        return 0
    }
}

extension ISO8601DateFormatter {
    static let polyscias: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
}
