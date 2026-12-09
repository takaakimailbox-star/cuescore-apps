import Foundation

// Polyscias full-native Gate2 resume (2026-11-25): a new match, ported from the public Build99 e755 `startProGame()` (index.html 15100-15296)
// with validateNewMatchGoalV1 / normalizeRaceGoalV109 / limitPlayerName (12487-12507, 11558) and JPA9_SL_TARGETS.
// The engines then record `match_started` (+ `rack_started` outside 3 Cushion / 14-1), apply `updateGame()` and, with detailed recording
// outside 3 Cushion / 14-1, open the match-start break screen (`showBreakResultPromptV61(startingPlayer, 1, {source:"new-match"})`).
//
// Values startProGame does not reset keep what the page had before (`recordingModeV611` for Rotation / JPA 9-Ball and the settings objects of
// the other disciplines): the caller passes them as `carry` (the last match of this app process, or the page defaults at launch).

public struct PolysciasMatchSetup: Equatable {
    /// activeGameTypeV1: rotation | nineBall | tenBall | straightPool | jpa9Ball | threeCushion
    public var gameType: String
    /// The two name fields (`#p1Name` / `#p2Name` values).
    public var names: [String]
    /// selectedRegisteredPlayer[1] / [2] (nil = not a registered player).
    public var registeredIds: [String?]
    /// The Race-to fields (`#p1Race` / `#p2Race` values); ignored for JPA 9-Ball.
    public var raceValues: [String]
    /// The JPA skill levels (`data-jpa-sl`, default 5).
    public var jpaSkillLevels: [Double]
    /// selectedStarter (1 unless changed).
    public var starter: Int
    /// `#matchSeasonV38` (empty when the field is not on the screen).
    public var season: String

    public init(gameType: String, names: [String], registeredIds: [String?], raceValues: [String], jpaSkillLevels: [Double] = [5, 5], starter: Int = 1, season: String = "") {
        self.gameType = gameType; self.names = names; self.registeredIds = registeredIds; self.raceValues = raceValues
        self.jpaSkillLevels = jpaSkillLevels; self.starter = starter; self.season = season
    }
}

public enum PolysciasMatchStart {
    public typealias J = PolysciasJSONValue
    public static let playerNameMaxLength = 20
    public static let gameTypes = ["rotation", "eightBall", "nineBall", "tenBall", "straightPool", "jpa9Ball", "threeCushion"]

    /// The page values startProGame keeps (`let` initializers of index.html 9356-9363, 12323).
    public static let pageDefaults: [String: J] = [
        "recordingModeV611": .string("detail"),
        "nineBallSettingsV1": .object(["breakRule": .string("winner"), "threeFoul": .bool(true), "pushOut": .bool(false), "illegalBreak": .bool(true),
                                       "recordMode": .string("detail"), "nineOnFoot": .bool(false), "breakBox": .bool(false)]),
        "tenBallSettingsV1": .object(["breakRule": .string("winner"), "threeFoul": .bool(true), "pushOut": .bool(false), "illegalBreak": .bool(true),
                                      "recordMode": .string("detail"), "breakBox": .bool(false)]),
        "straightPoolSettingsV1": .object(["threeFoul": .bool(true), "openingBreak": .bool(false), "recordMode": .string("detail")]),
        "threeCushionSettingsV1": .object(["variant": .string("threeCushion"), "drawAt25": .bool(true)])
    ]
    public static let carriedKeys = Array(pageDefaults.keys)

    /// `NEW_MATCH_GOAL_LIMITS_V1` keyed as startProGame looks them up: by activeGameTypeV1, so only "rotation", "straightPool" and
    /// "threeCushion" match their own entry and 9-Ball / 10-Ball fall back to the Rotation limit (1...1000).
    static func goalLimit(_ gameType: String) -> (min: Double, max: Double) {
        switch gameType {
        case "eightBall", "threeCushion": return (1, 100)
        default: return (1, 1000)
        }
    }

    public enum Failure: Error, Equatable {
        case unknownDiscipline
        /// validateNewMatchGoalV1 refused the slot's value (the Web screen shows p3.6808639c with min / max and does not start).
        case invalidGoal(slot: Int, min: Double, max: Double)
    }

    /// `limitPlayerName(value.trim()) || "Player n"`.
    public static func playerName(_ raw: String, slot: Int) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Array.from(string).slice(0, 20): the first 20 code points (Unicode scalars).
        let value = String(String.UnicodeScalarView(trimmed.unicodeScalars.prefix(playerNameMaxLength)))
        return value.isEmpty ? "Player \(slot)" : value
    }

    /// `normalizeRaceGoalV109` + `validateNewMatchGoalV1` for a non-JPA discipline.
    public static func validatedGoal(_ raw: String, gameType: String) -> Double? {
        let parsed = PolysciasInProgressSnapshot.stringToNumber(raw)
        guard parsed.isFinite, parsed.rounded(.towardZero) == parsed, parsed >= 1 else { return nil }
        let limit = goalLimit(gameType)
        return parsed >= limit.min && parsed <= limit.max ? parsed : nil
    }

    /// The 73-field state right after the assignments of startProGame (before its events and the first render).
    public static func initialState(_ setup: PolysciasMatchSetup, carry: [String: J]? = nil, now: String, sessionId: String) -> Result<[String: J], Failure> {
        let type = setup.gameType
        guard gameTypes.contains(type) else { return .failure(.unknownDiscipline) }
        func pair(_ a: Double, _ b: Double) -> J { .object(["1": .number(a), "2": .number(b)]) }
        let zero = pair(0, 0)
        var s: [String: J] = [:]
        for key in carriedKeys { s[key] = carry?[key] ?? pageDefaults[key] }
        if type == "eightBall" {
            s["recordingModeV611"] = .string("detail")
            s["eightBallState"] = .object(["lowPlayer": .null, "ballInHandFor": .null, "consecutiveFouls": zero, "rackResults": .array([])])
        }
        if type == "nineBall" { s["nineBallSettingsV1"] = pageDefaults["nineBallSettingsV1"]; s["recordingModeV611"] = .string("detail") }
        if type == "tenBall" { s["tenBallSettingsV1"] = pageDefaults["tenBallSettingsV1"]; s["recordingModeV611"] = .string("detail") }
        if type == "straightPool" { s["straightPoolSettingsV1"] = pageDefaults["straightPoolSettingsV1"]; s["recordingModeV611"] = .string("detail") }
        if type == "threeCushion" { s["threeCushionSettingsV1"] = pageDefaults["threeCushionSettingsV1"]; s["recordingModeV611"] = .string("detail") }
        let p1 = playerName(setup.names.first ?? "", slot: 1), p2 = playerName(setup.names.count > 1 ? setup.names[1] : "", slot: 2)
        func sl(_ index: Int) -> Double {
            let raw = index < setup.jpaSkillLevels.count ? setup.jpaSkillLevels[index] : 5
            let value = raw.isNaN || raw == 0 ? 5 : raw          // Number(dataset.jpaSl || 5)
            return min(9, max(1, value))
        }
        let levels = [sl(0), sl(1)]
        s["jpa9SkillLevelsV1"] = pair(levels[0], levels[1])
        var goals: [Double] = []
        if type == "jpa9Ball" {
            goals = levels.map { PolysciasThreeCushion.jsNumber(PolysciasMatchRecord.jpa9SlTargets[PolysciasInProgressSnapshot.jsNumberToString($0)]) }
        } else {
            for slot in 0...1 {
                let raw = slot < setup.raceValues.count ? setup.raceValues[slot] : ""
                guard let goal = validatedGoal(raw, gameType: type) else {
                    let limit = goalLimit(type)
                    return .failure(.invalidGoal(slot: slot + 1, min: limit.min, max: limit.max))
                }
                goals.append(goal)
            }
        }
        let starter = Double(setup.starter == 2 ? 2 : 1)
        s["activeGameTypeV1"] = .string(type)
        s["currentMatchCategoryV38"] = .string("")
        let seasonUnits = Array(setup.season.trimmingCharacters(in: .whitespacesAndNewlines).utf16.prefix(30))
        s["currentMatchSeasonV38"] = .string(String(decoding: seasonUnits, as: UTF16.self))
        s["startingPlayer"] = .number(starter); s["current"] = .number(starter)
        s["goals"] = pair(goals[0], goals[1])
        s["rack"] = .number(1); s["inning"] = .number(1)
        s["scores"] = zero; s["rackScores"] = zero
        var breaks = [0.0, 0.0]
        if type != "threeCushion" && type != "straightPool" { breaks[Int(starter) - 1] = 1 }
        s["breakCount"] = pair(breaks[0], breaks[1])
        for key in ["currentRun", "maxRun", "safety", "fouls", "misses"] { s[key] = zero }
        s["usedBalls"] = .array([]); s["deadBallsV1"] = .array([]); s["jpaLastPocketV1"] = .null; s["jpaDeadEventsV1"] = .array([])
        s["nineBallStateV1"] = .object(["consecutiveFouls": zero, "ballInHandFor": .null, "initialBreaker": .number(starter), "rackResults": .array([])])
        s["tenBallStateV1"] = .object(["consecutiveFouls": zero, "ballInHandFor": .null, "initialBreaker": .number(starter), "rackResults": .array([]), "spotEvents": .array([])])
        s["rotationStateV1"] = .object(["consecutiveFouls": zero])
        s["straightPoolStateV1"] = .object(["consecutiveFouls": zero, "openingBreaker": .null, "phase": .string("playing"), "rackCycle": .number(1),
                                            "spotEvents": .array([]), "rerackEvents": .array([]), "openingBreakEvents": .array([])])
        s["threeCushionStateV1"] = .object(["currentRun": .number(0), "currentInning": .number(1), "startingPlayer": .number(starter), "completedTurns": zero,
                                            "highRun": zero, "innings": .array([.object(["inning": .number(1), "p1": .null, "p2": .null, "p1Total": .number(0), "p2Total": .number(0)])])])
        s["rows"] = .array([])
        for key in ["rackEnded", "foulLocked", "forceNewRow", "gameEnded", "gameSetDismissed", "reviewMode"] { s[key] = .bool(false) }
        s["nextBreakPlayer"] = .number(starter)
        s["currentGameStartedAt"] = .string(now)
        s["currentGameRecordSaved"] = .bool(false); s["currentGameRecordIdV100"] = .null
        s["currentGameSessionIdV104"] = .string(sessionId)
        let reflection: J = .object(["mood": .string(""), "mental": .array([]), "technicalNote": .string(""), "nextFocus": .string(""), "freeMemo": .string("")])
        s["currentGameReflectionV840"] = reflection
        s["currentPlayerReflectionsV841"] = .object(["1": reflection, "2": reflection])
        s["analysisEventsV60"] = .array([]); s["analysisEventSequenceV60"] = .number(0)
        s["commonEventsV7"] = .array([]); s["commonEventSequenceV7"] = .number(0)
        s["commonEventJournalV72"] = .array([]); s["commonEventJournalSequenceV72"] = .number(0)
        s["commonEventIdentitySequenceV72"] = .number(0); s["undoOperationSequenceV72"] = .number(0)
        for key in ["pendingSafetyV62", "pendingFoulV63", "turnLockReasonV62", "pendingBreakPlayerV61", "pendingBreakRackV61", "pendingBreakResultV695", "breakUndoRestoreV697", "pushOutStateV730"] { s[key] = .null }
        for key in ["pendingBreakPushOutV695", "pendingBreakNoInV702", "pendingBreakPreFoulV1", "pendingBreakScratchV696", "pendingBreakIllegalV696",
                    "pendingBreakStartsNextRackV1", "rackBreakPromptQueuedV1", "pushOutInputScratchV730"] { s[key] = .bool(false) }
        s["pendingBreakBallsV696"] = .array([]); s["pushOutInputBallsV730"] = .array([])
        s["playerNames"] = .object(["1": .string(p1), "2": .string(p2)])
        func reg(_ index: Int) -> J { if index < setup.registeredIds.count, let id = setup.registeredIds[index], !id.isEmpty { return .string(id) }; return .null }
        s["selectedRegisteredPlayer"] = .object(["1": reg(0), "2": reg(1)])
        return .success(s)
    }

    /// The `match_started` details (`recordAnalysisEventV60("match_started", ...)` in startProGame).
    static func matchStartedDetails(_ s: [String: J]) -> [String: J] {
        let starter = s["startingPlayer"] ?? .number(1)
        let isJPA = s["activeGameTypeV1"] == .string("jpa9Ball")
        return ["player": starter, "startingPlayer": starter, "gameType": s["activeGameTypeV1"] ?? .null,
                "skillLevels": isJPA ? (s["jpa9SkillLevelsV1"] ?? .null) : .null, "goals": s["goals"] ?? .null,
                "category": s["currentMatchCategoryV38"] ?? .string(""), "season": s["currentMatchSeasonV38"] ?? .string(""),
                "recordingMode": s["recordingModeV611"] ?? .null]
    }
}
