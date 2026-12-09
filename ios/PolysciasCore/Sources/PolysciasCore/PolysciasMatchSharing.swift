import Foundation
import CryptoKit
import zlib

// Polyscias full-native Gate3 (2026-11-26 resume): CueScore Match Sharing v1, ported from the public e755 modules
// match-sharing-validation-v1.js, -adapters-v1.js, -format-v1.js, -persistence-v1.js, -player-drafts-v1.js, -transaction-v1.js,
// -sender-v1.js and -receiver-v1.js, plus the QR symbol rules of vendor/qrcodegen-1.8.0.js (alphanumeric segment, ECC M, versions 1-30,
// automatic mask, no ECC boost). Payload: "CSM1:" + Base45(header 10 B | SHA-256 32 B | raw DEFLATE of the canonical compact JSON).
// The public sender compresses with fflate level 9; this port uses zlib raw DEFLATE level 9, so payload bytes (and the QR picture)
// can differ while both sides decode each other (the envelope, digest and JSON are the same contract).

public enum PolysciasMatchSharing {
    public typealias J = PolysciasJSONValue

    public struct Failure: Error, Equatable, CustomStringConvertible {
        public let code: String
        public let message: String
        public var description: String { "\(code): \(message)" }
    }
    static func fail(_ code: String, _ message: String? = nil) -> Failure { Failure(code: code, message: message ?? code) }

    // MARK: JS helpers

    static func isObject(_ v: J?) -> Bool { if case .object? = v { return true }; return false }
    static func isArray(_ v: J?) -> Bool { if case .array? = v { return true }; return false }
    static func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    static func obj(_ v: J?) -> [String: J] { if case .object(let o)? = v { return o }; return [:] }
    static func finite(_ v: J?) -> Bool { if case .number(let d)? = v { return d.isFinite }; return false }
    static func nullish(_ v: J?) -> Bool { v == nil || v == .null }
    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    /// `Number(value)`.
    static func number(_ v: J?) -> Double { PolysciasThreeCushion.jsNumber(v) }
    /// `String(value)` (undefined -> "undefined").
    static func string(_ v: J?) -> String { guard let v else { return "undefined" }; return PolysciasThreeCushion.jsString(v) }
    /// `String(value || "")`.
    static func stringOr(_ v: J?) -> String { PolysciasThreeCushion.jsStringOrEmpty(v) }
    /// `Number.isFinite(Number(value)) ? Number(value) : fallback`.
    static func numberOr(_ v: J?, _ fallback: Double = 0) -> Double { let n = number(v); return n.isFinite ? n : fallback }
    static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func utf16Count(_ s: String) -> Int { s.utf16.count }
    /// `value?.[index] ?? value?.[String(index)]`.
    static func side(_ v: J?, _ i: Int) -> J? {
        switch v {
        case .array(let a)?: return i < a.count ? a[i] : nil
        case .object(let o)?: return o[String(i)]
        case .string(let s)?: let u = Array(s.utf16); return i < u.count ? .string(String(decoding: [u[i]], as: UTF16.self)) : nil
        default: return nil
        }
    }
    static func nn(_ v: J?) -> J? { nullish(v) ? nil : v }
    /// `Date.parse(value)`.
    static func dateParse(_ v: J?) -> Double {
        guard let v, v != .null else { return .nan }
        return PolysciasJS.parseDateString(PolysciasThreeCushion.jsString(v)) ?? .nan
    }
    /// `new Date(ms).toISOString()` (nil for an invalid date).
    static func isoString(_ ms: Double) -> String? {
        guard ms.isFinite, abs(ms) <= 8.64e15 else { return nil }
        let t = ms < 0 ? -(-ms).rounded(.down) : ms.rounded(.down)
        let days = (t / 86_400_000).rounded(.down)
        var rem = Int64(t - days * 86_400_000)
        let msPart = rem % 1000; rem /= 1000
        let sec = rem % 60; rem /= 60
        let minute = rem % 60; let hour = rem / 60
        // civil from days (Howard Hinnant)
        var z = Int64(days) + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365
        var y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        if m <= 2 { y += 1 }
        z = 0; _ = z
        let year = (0...9999).contains(y) ? String(format: "%04lld", y) : (y < 0 ? "-" : "+") + String(format: "%06lld", abs(y))
        return "\(year)-\(String(format: "%02lld", m))-\(String(format: "%02lld", d))T\(String(format: "%02lld", hour)):\(String(format: "%02lld", minute)):\(String(format: "%02lld", sec)).\(String(format: "%03lld", msPart))Z"
    }

    // MARK: Validation (match-sharing-validation-v1.js)

    public static let format = "cuescore.match-share"
    public static let formatVersion = 1.0
    public static let gameTypes = ["rotation", "nineBall", "tenBall", "jpa9Ball", "straightPool", "threeCushion"]
    static let results: Set<String> = ["win", "draw"]
    public enum Limits {
        public static let maxEncodedChars = 5000, maxEnvelopeBytes = 3330, maxCompressedBytes = 3288, maxInflatedBytes = 256 * 1024
        public static let maxTextChars = 256 * 1024, maxObjectDepth = 20, maxObjectNodes = 50_000, maxArrayItems = 20_000, maxEvents = 10_000
        public static let maxPlayerNameChars = 100
    }
    static let forbiddenKeys: Set<String> = ["memo", "reflection", "playerreflections", "avatar", "photo", "registeredplayerid", "category", "season", "pro",
                                             "ispro", "iap", "entitlement", "deviceid", "deviceidentifier", "backup", "journal", "undocount", "demomode", "demometadata"]
    static func isUuidV4(_ v: J?) -> Bool { PolysciasBackup.isUuidV4(v) }
    static func isUuidV4String(_ s: String) -> Bool { PolysciasBackup.isUuidV4(.string(s)) }

    static func assertBoundedStructure(_ value: J) throws {
        var nodes = 0, arrayItems = 0
        func visit(_ item: J, _ depth: Int) throws {
            nodes += 1
            if nodes > Limits.maxObjectNodes { throw fail("OVERSIZE", "Object node limit exceeded") }
            if depth > Limits.maxObjectDepth { throw fail("OVERSIZE", "Object depth limit exceeded") }
            switch item {
            case .string(let s): if utf16Count(s) > Limits.maxTextChars { throw fail("OVERSIZE", "String limit exceeded") }
            case .array(let a):
                arrayItems += a.count
                if arrayItems > Limits.maxArrayItems { throw fail("OVERSIZE", "Array item limit exceeded") }
                for child in a { try visit(child, depth + 1) }
            case .object(let o): for key in orderedKeys(o) { try visit(o[key]!, depth + 1) }
            default: break
            }
        }
        try visit(value, 0)
    }
    static func assertPrivacySafe(_ value: J) throws {
        func visit(_ item: J) throws {
            switch item {
            case .array(let a): for child in a { try visit(child) }
            case .object(let o):
                for key in orderedKeys(o) {
                    if forbiddenKeys.contains(key.lowercased(with: Locale(identifier: "en_US"))) { throw fail("PRIVACY_FIELD", "Forbidden field: \(key)") }
                    try visit(o[key]!)
                }
            default: break
            }
        }
        try visit(value)
    }
    static func validatePlayer(_ player: J?, _ label: String) throws {
        guard isObject(player) else { throw fail("MISSING_PLAYER_\(label)", "Missing Player \(label)") }
        let name = trim(stringOr(player?["name"]))
        if name.isEmpty { throw fail("MISSING_PLAYER_\(label)", "Missing Player \(label)") }
        if utf16Count(name) > Limits.maxPlayerNameChars { throw fail("INVALID_PLAYER", "Player \(label) name is too long") }
        for key in ["goal", "skillLevel", "score", "safety", "fouls", "breaks", "maxRun", "completedTurns", "average", "share", "misses", "pocketCount", "shotRate"] {
            let value = player?[key]
            if !nullish(value) && (!finite(value) || number(value) < 0) { throw fail("INVALID_PLAYER", "Invalid Player \(label) \(key)") }
        }
    }
    static func validateEventArray(_ events: J?, _ label: String) throws {
        guard case .array(let list)? = events, list.count <= Limits.maxEvents else { throw fail("INVALID_SCHEMA", "Invalid \(label)") }
        for event in list {
            if !isObject(event) || trim(stringOr(event["type"])).isEmpty { throw fail("INVALID_SCHEMA", "Invalid \(label) event") }
            if !nullish(event["player"]) && ![1.0, 2.0].contains(number(event["player"])) { throw fail("INVALID_SCHEMA", "Invalid \(label) player") }
        }
    }
    static func validateDiscipline(_ value: J) throws {
        let data = value["discipline"], game = value["gameType"].map { string($0) } ?? "undefined"
        guard isObject(data) else { throw fail("MISSING_GAME_DATA", "Missing \(game) data") }
        switch game {
        case "nineBall": if !isObject(data?["settings"]) || !isObject(data?["consecutiveFouls"]) { throw fail("MISSING_GAME_DATA", "Missing 9-Ball data") }
        case "tenBall":
            if !isObject(data?["settings"]) || !isObject(data?["consecutiveFouls"]) || !isArray(data?["spotEvents"]) { throw fail("MISSING_GAME_DATA", "Missing 10-Ball data") }
        case "jpa9Ball":
            if !isObject(data?["skillLevels"]) || !isObject(data?["targetPoints"]) || !isArray(data?["deadBalls"]) || !isArray(data?["deadBallEvents"]) {
                throw fail("MISSING_GAME_DATA", "Missing JPA 9-Ball data")
            }
        case "straightPool":
            if !isObject(data?["settings"]) || !isObject(data?["consecutiveFouls"]) || !isArray(data?["spotEvents"]) || !isArray(data?["rerackEvents"]) || !isArray(data?["openingBreakEvents"]) {
                throw fail("MISSING_GAME_DATA", "Missing 14-1 data")
            }
        case "threeCushion":
            if !isObject(data?["settings"]) || !isObject(data?["targetPoints"]) || !isObject(data?["completedTurns"]) || !isObject(data?["highRun"]) || !isObject(data?["averages"]) || !isArray(data?["innings"]) {
                throw fail("MISSING_GAME_DATA", "Missing 3C data")
            }
        default: break
        }
    }
    @discardableResult public static func validateSharedMatchV1(_ value: J) throws -> J {
        try assertBoundedStructure(value)
        try assertPrivacySafe(value)
        guard isObject(value), value["format"] == .string(format) else { throw fail("INVALID_SCHEMA", "Invalid logical format") }
        guard value["formatVersion"] == .number(formatVersion) else { throw fail("UNSUPPORTED_VERSION", "Unsupported format version") }
        guard isUuidV4String(stringOr(value["sharedMatchId"])) else { throw fail("INVALID_UUID", "Invalid sharedMatchId") }
        guard case .string(let game)? = value["gameType"], gameTypes.contains(game) else { throw fail("UNSUPPORTED_GAME_TYPE", "Unsupported game type") }
        let started = dateParse(value["startedAt"]), ended = dateParse(value["endedAt"])
        if !started.isFinite || !ended.isFinite || ended < started { throw fail("INVALID_SCHEMA", "Invalid match dates") }
        let winner = number(value["winner"])
        guard [0.0, 1.0, 2.0].contains(winner), case .string(let result)? = value["result"], results.contains(result) else { throw fail("INVALID_RESULT", "Invalid result") }
        if result == "draw" && winner != 0 { throw fail("INVALID_RESULT", "Draw winner must be 0") }
        if result == "win" && ![1.0, 2.0].contains(winner) { throw fail("INVALID_RESULT", "Win requires a winner") }
        try validatePlayer(side(value["players"], 1), "A")
        try validatePlayer(side(value["players"], 2), "B")
        let match = value["match"]
        if !isObject(match) || !finite(match?["inning"]) || number(match?["inning"]) < 0 || !finite(match?["rack"]) || number(match?["rack"]) < 0 {
            throw fail("INVALID_SCHEMA", "Invalid match condition")
        }
        if !isArray(match?["rackResults"]) { throw fail("INVALID_SCHEMA", "Invalid rack results") }
        try validateEventArray(value["events"], "events")
        if !nullish(value["analysisEvents"]) { try validateEventArray(value["analysisEvents"], "analysisEvents") }
        guard case .string(let mode)? = value["eventMode"], ["common", "analysis"].contains(mode) else { throw fail("INVALID_SCHEMA", "Invalid event mode") }
        let progress = value["progress"]
        if !isObject(progress) || !isArray(progress?["p1"]) || !isArray(progress?["p2"]) { throw fail("INVALID_SCHEMA", "Invalid progress") }
        if !nullish(value["analysisSummary"]) && !isObject(value["analysisSummary"]) { throw fail("INVALID_SCHEMA", "Invalid analysis summary") }
        guard case .string(let rm)? = value["recordingMode"], ["detail", "simple"].contains(rm) else { throw fail("INVALID_SCHEMA", "Invalid recording mode") }
        try validateDiscipline(value)
        return value
    }
    public static func isExportEligible(_ record: J?, demoMode: Bool = false) -> Bool {
        if demoMode || record?["gameType"] == .string("eightBall") { return false } // QR v1 has no eight-ball discipline code.
        guard isObject(record), truthy(record?["id"]), truthy(record?["players"]) else { return false }
        guard truthy(record?["endedAt"]), case .string(let r)? = record?["result"], results.contains(r) else { return false }
        return [0.0, 1.0, 2.0].contains(number(record?["winner"]))
    }
    static func assertExportEligible(_ record: J?, demoMode: Bool) throws {
        if demoMode { throw fail("DEMO_EXPORT_REJECTED", "Demo matches cannot be shared") }
        if !isExportEligible(record) { throw fail("INELIGIBLE_MATCH", "Only completed matches can be shared") }
    }

    // MARK: Adapters (match-sharing-adapters-v1.js)

    public static let playerFields = ["name", "goal", "skillLevel", "score", "safety", "fouls", "breaks", "maxRun", "completedTurns", "average", "share", "misses", "pocketCount", "shotRate"]
    static let eventSpecs: [String: (code: Int, fields: [String])] = [
        "break_result": (1, ["breakPlayer", "resultLabel", "pocketCount", "pocketedBalls", "legalBreak", "scratch", "breakFoul", "illegalBreak", "preBreakFoul", "breakFailed"]),
        "player_switch": (2, ["fromPlayer", "toPlayer", "reason"]),
        "safety": (3, ["phase"]),
        "ball_pocketed": (4, ["ball", "points", "pocketCount"]),
        "foul": (5, ["foulType", "phase", "source"]),
        "foul_result": (6, ["outcome"]),
        "safety_result": (7, ["opponent", "outcome", "causedBy"]),
        "rack_end": (8, ["winner", "loser", "rackEndReason"]),
        "carom_point": (9, ["ball", "points", "pocketCount"]),
    ]
    static let eventCodes: [String: String] = Dictionary(uniqueKeysWithValues: eventSpecs.map { (String($0.value.code), $0.key) })
    static let gameCodes: [String: Double] = ["rotation": 0, "nineBall": 1, "tenBall": 2, "jpa9Ball": 3, "straightPool": 4, "threeCushion": 5]
    static let codeGames: [String: String] = ["0": "rotation", "1": "nineBall", "2": "tenBall", "3": "jpa9Ball", "4": "straightPool", "5": "threeCushion"]

    static func sharedEvent(_ event: J) -> J? {
        let type = stringOr(event["type"])
        guard let spec = eventSpecs[type] else { return nil }
        var value: [String: J] = ["sequence": .number(numberOr(event["sequence"])), "type": .string(type), "rack": .number(numberOr(event["rack"])),
                                  "inning": .number(numberOr(event["inning"])), "player": nullish(event["player"]) ? .null : .number(numberOr(event["player"]))]
        for key in spec.fields { if let v = event[key] { value[key] = v } }
        return .object(value)
    }
    static func sharedEvents(_ events: J?) -> [J] { arr(events).compactMap(sharedEvent) }
    static func sharedAnalysisSummary(_ summary: J?) -> J {
        guard isObject(summary) else { return .null }
        func metrics(_ source: J?, _ keys: [String]) -> J {
            let o = obj(source)
            var out: [String: J] = [:]
            for key in keys where o[key] != nil { out[key] = nullish(o[key]) ? .null : .number(numberOr(o[key])) }
            return .object(out)
        }
        func player(_ v: J?) -> J {
            .object(["safety": metrics(v?["safety"], ["total", "success", "failed", "successRate"]),
                     "foul": metrics(v?["foul"], ["total", "opening", "middle", "late", "punished", "noScore", "punishedRate"])])
        }
        return .object(["schemaVersion": .number(numberOr(summary?["schemaVersion"], 2)), "eventCount": .number(numberOr(summary?["eventCount"])),
                        "players": .object(["1": player(side(summary?["players"], 1)), "2": player(side(summary?["players"], 2))])])
    }
    static func sharedProgress(_ progress: J?) -> J {
        .object(["p1": .array(arr(progress?["p1"]).map { .number(numberOr($0)) }), "p2": .array(arr(progress?["p2"]).map { .number(numberOr($0)) })])
    }
    static func sharedPlayer(_ input: J?) throws -> J {
        if input == .null { throw fail("INVALID", "Cannot read properties of null") }   // JS TypeError (sharedPlayer(null))
        let p = input
        func opt(_ key: String) -> J { nullish(p?[key]) ? .null : .number(numberOr(p?[key])) }
        var out: [String: J] = ["name": .string(trim(stringOr(p?["name"]))), "goal": opt("goal"), "skillLevel": opt("skillLevel")]
        for key in ["score", "safety", "fouls", "breaks", "maxRun", "completedTurns", "average", "share", "misses", "pocketCount", "shotRate"] { out[key] = .number(numberOr(p?[key])) }
        return .object(out)
    }
    static func orDefault(_ v: J?, _ fallback: J) -> J { truthy(v) ? v! : fallback }
    static func rackData(_ record: J, _ key: String) -> J {
        let source = truthy(record[key]) ? record[key]! : .object([:])
        var out: [String: J] = ["settings": orDefault(source["settings"], .object([:])),
                                "consecutiveFouls": orDefault(source["consecutiveFouls"], .object(["1": .number(0), "2": .number(0)])),
                                "ballInHandFor": nn(source["ballInHandFor"]) ?? .null,
                                "initialBreaker": .number(numberOr(nn(source["initialBreaker"]) ?? record["initialBreaker"], 1))]
        if key == "tenBall" { out["spotEvents"] = orDefault(source["spotEvents"], .array([])) }
        return .object(out)
    }
    static func disciplineData(_ record: J, _ gameType: String) -> J {
        let players = record["players"]
        func pair(_ field: String) -> J { .object(["1": .number(numberOr(side(players, 1)?[field])), "2": .number(numberOr(side(players, 2)?[field]))]) }
        switch gameType {
        case "nineBall", "tenBall": return rackData(record, gameType)
        case "jpa9Ball":
            let s = truthy(record["jpa9"]) ? record["jpa9"]! : .object([:])
            return .object(["skillLevels": orDefault(s["skillLevels"], pair("skillLevel")), "targetPoints": orDefault(s["targetPoints"], pair("goal")),
                            "deadBalls": orDefault(s["deadBalls"], .array([])), "deadBallEvents": orDefault(s["deadBallEvents"], .array([]))])
        case "straightPool":
            let s = truthy(record["straightPool"]) ? record["straightPool"]! : .object([:])
            return .object(["settings": orDefault(s["settings"], .object([:])), "consecutiveFouls": orDefault(s["consecutiveFouls"], .object(["1": .number(0), "2": .number(0)])),
                            "openingBreaker": nn(s["openingBreaker"]) ?? .null, "rackCycle": .number(numberOr(nn(s["rackCycle"]) ?? record["rack"], 1)),
                            "spotEvents": orDefault(s["spotEvents"], .array([])), "rerackEvents": orDefault(s["rerackEvents"], .array([])),
                            "openingBreakEvents": orDefault(s["openingBreakEvents"], .array([]))])
        case "threeCushion":
            let s = truthy(record["threeCushion"]) ? record["threeCushion"]! : .object([:])
            let drawAt25 = s["drawAt25"] != .bool(false)
            let variantDefault: J = truthy(s["ruleVariant"]) ? s["ruleVariant"]! : .string("threeCushion")
            let ruleVariant: String = truthy(s["ruleVariant"]) ? string(s["ruleVariant"]) : truthy(s["settings"]?["variant"]) ? string(s["settings"]?["variant"]) : "threeCushion"
            let draw: Bool = nn(s["draw"]).map { truthy($0) } ?? (number(record["winner"]) == 0)
            return .object(["settings": orDefault(s["settings"], .object(["variant": variantDefault, "drawAt25": .bool(drawAt25)])),
                            "ruleVariant": .string(ruleVariant), "drawAt25": .bool(drawAt25), "draw": .bool(draw),
                            "targetPoints": orDefault(s["targetPoints"], pair("goal")), "currentInning": .number(numberOr(nn(s["currentInning"]) ?? record["inning"], 1)),
                            "completedTurns": orDefault(s["completedTurns"], pair("completedTurns")), "highRun": orDefault(s["highRun"], pair("maxRun")),
                            "averages": orDefault(s["averages"], pair("average")), "innings": orDefault(s["innings"], .array([]))])
        default: return .object([:])
        }
    }
    static func normalizeProductionGameType(_ v: J?) -> String { let s = stringOr(v); return s == "jpa9" ? "jpa9Ball" : s }

    /// `buildSharedMatchV1(record, {sharedMatchId, demoMode})`.
    public static func buildSharedMatchV1(_ record: J, sharedMatchId: String?, demoMode: Bool = false) throws -> J {
        try assertExportEligible(record, demoMode: demoMode)
        let gameType = normalizeProductionGameType(record["gameType"])
        let common = arr(record["eventLog"]?["events"]), analysis = arr(record["analysis"]?["events"])
        let eventMode = common.isEmpty ? "analysis" : "common"
        let players = record["players"]
        func firstTruthy(_ values: J?...) -> String { for v in values where truthy(v) { return string(v) }; return "" }
        let sharedId: String = (sharedMatchId?.isEmpty == false) ? sharedMatchId! : stringOr(record["sharedMatchId"])
        let ruleId: String = truthy(record["rulesEngine"]?["ruleId"]) ? string(record["rulesEngine"]?["ruleId"]) : gameType
        let recording: String = truthy(record["analysis"]?["report"]?["recordingMode"]) ? string(record["analysis"]?["report"]?["recordingMode"]) : (analysis.isEmpty ? "simple" : "detail")
        let progressSource: J = truthy(record["progress"]) ? record["progress"]! : .object(["p1": .array([.number(0), .number(numberOr(side(players, 1)?["score"]))]),
                                                                                         "p2": .array([.number(0), .number(numberOr(side(players, 2)?["score"]))])])
        let value: J = .object([
            "format": .string(format), "formatVersion": .number(formatVersion), "sharedMatchId": .string(sharedId), "gameType": .string(gameType),
            "startedAt": .string(firstTruthy(record["startedAt"], record["playedAt"], record["endedAt"])),
            "endedAt": .string(firstTruthy(record["endedAt"], record["playedAt"])),
            "winner": .number(number(record["winner"])), "result": .string(stringOr(record["result"])),
            "match": .object(["inning": .number(numberOr(record["inning"])), "rack": .number(numberOr(record["rack"])), "breakRule": nn(record["breakRule"]) ?? .null,
                              "initialBreaker": nullish(record["initialBreaker"]) ? .null : .number(numberOr(record["initialBreaker"])),
                              "rackResults": orDefault(record["rackResults"], .array([])), "ruleId": .string(ruleId)]),
            "players": .object(["1": try sharedPlayer(side(players, 1)), "2": try sharedPlayer(side(players, 2))]),
            "discipline": disciplineData(record, gameType), "eventMode": .string(eventMode),
            "events": .array(sharedEvents(.array(eventMode == "common" ? common : analysis))),
            "analysisEvents": eventMode == "common" ? .array(sharedEvents(.array(analysis))) : .null,
            "analysisSummary": sharedAnalysisSummary(record["analysis"]?["summary"]), "recordingMode": .string(recording),
            "progress": sharedProgress(progressSource),
        ])
        return try validateSharedMatchV1(value)
    }

    static func compactEvent(_ event: J) -> J {
        let o = obj(event)
        var details = o; for k in ["sequence", "type", "rack", "inning", "player"] { details[k] = nil }
        func or0(_ k: String) -> J { nn(o[k]) ?? .number(0) }
        let typeValue = o["type"]
        guard case .string(let type)? = typeValue, let spec = eventSpecs[type], details.keys.allSatisfy({ spec.fields.contains($0) }) else {
            return .array([or0("sequence"), .string(stringOr(typeValue)), or0("rack"), or0("inning"), or0("player"), .object(details)])
        }
        return .array([or0("sequence"), .number(Double(spec.code)), or0("rack"), or0("inning"), or0("player"), .array(spec.fields.map { nn(details[$0]) ?? .null })])
    }
    static func expandEvent(_ value: J) throws -> J {
        guard case .array(let a) = value, a.count == 6 else { throw fail("INVALID_SCHEMA", "Invalid compact event") }
        var type: J?
        if case .number(let n) = a[1] { type = eventCodes[PolysciasInProgressSnapshot.jsNumberToString(n)].map { .string($0) } } else { type = a[1] }
        guard let type, truthy(type) else { throw fail("INVALID_SCHEMA", "Unknown compact event type") }
        var out: [String: J] = ["sequence": a[0], "type": type, "rack": a[2], "inning": a[3], "player": a[4]]
        if case .string(let t) = type, let spec = eventSpecs[t], case .array(let d) = a[5] {
            for (i, key) in spec.fields.enumerated() where i < d.count && d[i] != .null { out[key] = d[i] }
        } else {
            switch a[5] {     // `{...details}` of value[5] || {}
            case .object(let o): for (k, v) in o { out[k] = v }
            case .array(let d): for (i, v) in d.enumerated() { out[String(i)] = v }
            case .string(let s): for (i, u) in s.utf16.enumerated() { out[String(i)] = .string(String(decoding: [u], as: UTF16.self)) }
            default: break
            }
        }
        return .object(out)
    }
    static func compactSharedMatchV1(_ value: J) throws -> J {
        try validateSharedMatchV1(value)
        let m = value["match"], p = value["players"]
        func playerArray(_ player: J?) -> J { .array(playerFields.map { nn(player?[$0]) ?? .null }) }
        let ae: J = isArray(value["analysisEvents"]) ? .array(arr(value["analysisEvents"]).map(compactEvent)) : .null
        return .object([
            "m": .string("CSM"), "v": value["formatVersion"]!, "i": value["sharedMatchId"]!, "g": .number(gameCodes[string(value["gameType"])]!),
            "s": .number(dateParse(value["startedAt"])), "e": .number(dateParse(value["endedAt"])), "w": value["winner"] ?? .null,
            "r": .number(value["result"] == .string("draw") ? 0 : 1),
            "c": .array([m?["inning"] ?? .null, m?["rack"] ?? .null, m?["breakRule"] ?? .null, m?["initialBreaker"] ?? .null, m?["rackResults"] ?? .null, m?["ruleId"] ?? .null]),
            "p": .array([playerArray(side(p, 1)), playerArray(side(p, 2))]),
            "d": value["discipline"] ?? .null, "em": .number(value["eventMode"] == .string("common") ? 1 : 0),
            "ev": .array(arr(value["events"]).map(compactEvent)), "ae": ae, "as": value["analysisSummary"] ?? .null,
            "rm": .number(value["recordingMode"] == .string("detail") ? 1 : 0), "pg": value["progress"] ?? .null,
        ])
    }
    static func expandSharedMatchV1(_ value: J) throws -> J {
        guard value["m"] == .string("CSM"), isArray(value["c"]), isArray(value["p"]) else { throw fail("INVALID_SCHEMA", "Invalid compact match") }
        let gameKey: String? = { switch value["g"] { case .number(let n)?: return PolysciasInProgressSnapshot.jsNumberToString(n); case .string(let s)?: return s; default: return nil } }()
        let gameType = gameKey.flatMap { codeGames[$0] }
        guard finite(value["s"]), finite(value["e"]), let startedAt = isoString(number(value["s"])), let endedAt = isoString(number(value["e"])) else {
            throw fail("INVALID_SCHEMA", "Invalid compact dates")
        }
        let c = arr(value["c"]), p = arr(value["p"])
        func at(_ list: [J], _ i: Int) -> J? { i < list.count ? list[i] : nil }
        func player(_ v: J?) throws -> J {
            guard case .array(let a)? = v, a.count == playerFields.count else { throw fail("INVALID_SCHEMA", "Invalid compact player") }
            return .object(Dictionary(uniqueKeysWithValues: zip(playerFields, a).map { ($0, $1) }))
        }
        var match: [String: J] = [:]
        for (i, key) in ["inning", "rack", "breakRule", "initialBreaker", "rackResults", "ruleId"].enumerated() { if let v = at(c, i) { match[key] = v } }
        let players: J = .object(["1": try player(at(p, 0)), "2": try player(at(p, 1))])
        var events: [J] = []
        switch value["ev"] {
        case .array(let list)?: events = try list.map(expandEvent)
        case nil, .null?: events = []
        case .bool(false)?, .number(0)?, .string("")?: events = []
        default: throw fail("INVALID", "value.ev.map is not a function")   // JS TypeError
        }
        var analysisEvents: J = .null
        switch value["ae"] {
        case nil, .null?: analysisEvents = .null
        case .array(let list)?: analysisEvents = .array(try list.map(expandEvent))
        default: throw fail("INVALID", "value.ae.map is not a function")   // JS TypeError
        }
        var logical: [String: J] = ["format": .string(format), "startedAt": .string(startedAt), "endedAt": .string(endedAt),
                                    "result": .string(value["r"] == .number(0) ? "draw" : "win"), "match": .object(match), "players": players,
                                    "eventMode": .string(value["em"] == .number(1) ? "common" : "analysis"), "events": .array(events), "analysisEvents": analysisEvents,
                                    "analysisSummary": nn(value["as"]) ?? .null, "recordingMode": .string(value["rm"] == .number(1) ? "detail" : "simple")]
        if let v = value["v"] { logical["formatVersion"] = v }
        if let v = value["i"] { logical["sharedMatchId"] = v }
        if let gameType { logical["gameType"] = .string(gameType) }
        if let v = value["w"] { logical["winner"] = v }
        if let v = value["d"] { logical["discipline"] = v }
        if let v = value["pg"] { logical["progress"] = v }
        return try validateSharedMatchV1(.object(logical))
    }

    // MARK: Canonical JSON (`stableStringify`: sorted keys, JS property order and JSON.stringify formatting)

    static func isArrayIndexKey(_ k: String) -> Bool {
        guard !k.isEmpty, k.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), k == "0" || !k.hasPrefix("0"), k.count <= 10, let n = UInt64(k) else { return false }
        return n <= 4_294_967_294
    }
    /// The enumeration order of `Object.fromEntries(sortedKeys)`: array-index keys ascending, then the others in UTF-16 order.
    static func orderedKeys(_ o: [String: J]) -> [String] {
        let index = o.keys.filter(isArrayIndexKey).sorted { UInt64($0)! < UInt64($1)! }
        let names = o.keys.filter { !isArrayIndexKey($0) }.sorted { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) }
        return index + names
    }
    static func quote(_ s: String) -> String {
        var out = "\""
        for u in s.utf16 {
            switch u {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0..<0x20: out += String(format: "\\u%04x", u)
            default: out.unicodeScalars.append(contentsOf: String(decoding: [u], as: UTF16.self).unicodeScalars)
            }
        }
        // rebuild surrogate pairs correctly (the loop above decodes one unit at a time)
        return out + "\""
    }
    public static func stableStringify(_ v: J) -> String {
        switch v {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let d): return d.isFinite ? PolysciasInProgressSnapshot.jsNumberToString(d) : "null"
        case .string(let s): return quoteString(s)
        case .array(let a): return "[" + a.map(stableStringify).joined(separator: ",") + "]"
        case .object(let o): return "{" + orderedKeys(o).map { quoteString($0) + ":" + stableStringify(o[$0]!) }.joined(separator: ",") + "}"
        }
    }
    static func quoteString(_ s: String) -> String {
        var out = "\""
        for scalar in s.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0..<0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    // MARK: Format (match-sharing-format-v1.js)

    public static let prefix = "CSM1:"
    static let magic: [UInt8] = [0x43, 0x53, 0x4d, 0x31]
    static let headerBytes = 10, digestBytes = 32
    static let base45Alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf16)
    static let base45Index: [UInt16: Int] = Dictionary(uniqueKeysWithValues: base45Alphabet.enumerated().map { ($1, $0) })

    public static func base45Encode(_ input: [UInt8]) -> String {
        var out: [UInt16] = []
        var i = 0
        while i < input.count {
            if i + 1 < input.count {
                var current = Int(input[i]) * 256 + Int(input[i + 1])
                let first = current % 45; current /= 45
                let second = current % 45; let third = current / 45
                out += [base45Alphabet[first], base45Alphabet[second], base45Alphabet[third]]
            } else {
                out += [base45Alphabet[Int(input[i]) % 45], base45Alphabet[Int(input[i]) / 45]]
            }
            i += 2
        }
        return String(decoding: out, as: UTF16.self)
    }
    public static func base45Decode(_ text: String) throws -> [UInt8] {
        let u = Array(text.utf16)
        if u.count % 3 == 1 { throw fail("MALFORMED_BASE45", "Malformed Base45") }
        var out: [UInt8] = []
        var i = 0
        while i < u.count {
            let count = u.count - i >= 3 ? 3 : 2
            guard let first = base45Index[u[i]], let second = base45Index[u[i + 1]] else { throw fail("MALFORMED_BASE45", "Malformed Base45") }
            if count == 3 {
                guard let third = base45Index[u[i + 2]] else { throw fail("MALFORMED_BASE45", "Malformed Base45") }
                let current = first + second * 45 + third * 45 * 45
                if current > 65535 { throw fail("MALFORMED_BASE45", "Base45 overflow") }
                out += [UInt8(current / 256), UInt8(current % 256)]
            } else {
                let current = first + second * 45
                if current > 255 { throw fail("MALFORMED_BASE45", "Base45 overflow") }
                out.append(UInt8(current))
            }
            i += count
        }
        return out
    }
    static func sha256(_ bytes: [UInt8]) -> [UInt8] { Array(SHA256.hash(data: Data(bytes))) }

    /// Raw DEFLATE (zlib, level 9, window 15, no header).
    static func deflateRaw(_ input: [UInt8]) -> [UInt8]? {
        var stream = z_stream()
        guard deflateInit2_(&stream, 9, Z_DEFLATED, -15, 8, Z_DEFAULT_STRATEGY, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { return nil }
        defer { deflateEnd(&stream) }
        var output = [UInt8](repeating: 0, count: Int(deflateBound(&stream, uLong(input.count))) + 64)
        var source = input
        let status: Int32 = source.withUnsafeMutableBufferPointer { src in
            output.withUnsafeMutableBufferPointer { dst in
                stream.next_in = src.baseAddress; stream.avail_in = uInt(src.count)
                stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                return deflate(&stream, Z_FINISH)
            }
        }
        guard status == Z_STREAM_END else { return nil }
        return Array(output.prefix(Int(stream.total_out)))
    }
    /// fflate `inflateSync(input, {out: new Uint8Array(expectedLength)})`: output beyond the buffer is dropped, a short or broken stream fails.
    static func inflateRaw(_ input: [UInt8], expectedLength: Int) throws -> [UInt8] {
        if expectedLength < 1 || expectedLength > Limits.maxInflatedBytes { throw fail("OVERSIZE", "Inflated payload limit exceeded") }
        var stream = z_stream()
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else { throw fail("INFLATE_FAILURE", "zlib init") }
        defer { inflateEnd(&stream) }
        var output = [UInt8](repeating: 0, count: expectedLength)
        var scratch = [UInt8](repeating: 0, count: 65_536)
        var source = input
        var produced = 0
        let ended: Bool = source.withUnsafeMutableBufferPointer { src -> Bool in
            stream.next_in = src.baseAddress; stream.avail_in = uInt(src.count)
            var status: Int32 = output.withUnsafeMutableBufferPointer { dst in
                stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                return inflate(&stream, Z_NO_FLUSH)
            }
            produced = Int(stream.total_out)
            var extra = 0
            while status == Z_OK || (status == Z_BUF_ERROR && stream.avail_out == 0) {
                if extra > 64 * 1024 * 1024 { return true }
                let before = stream.total_out
                status = scratch.withUnsafeMutableBufferPointer { dst in
                    stream.next_out = dst.baseAddress; stream.avail_out = uInt(dst.count)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                extra += Int(stream.total_out - before)
                if stream.total_out == before && status != Z_STREAM_END { break }
            }
            return status == Z_STREAM_END
        }
        if !ended { throw fail("INFLATE_FAILURE", "Unable to inflate payload") }
        if min(produced, expectedLength) != expectedLength { throw fail("INFLATE_FAILURE", "Unable to inflate payload") }
        return output
    }

    /// `encodeSharedMatchV1(logical, codec)`.
    public static func encodeSharedMatchV1(_ logical: J) throws -> String {
        try validateSharedMatchV1(logical)
        let compact = try compactSharedMatchV1(logical)
        try assertBoundedStructure(compact)
        let plain = Array(stableStringify(compact).utf8)
        if plain.count > Limits.maxInflatedBytes { throw fail("OVERSIZE", "Inflated payload limit exceeded") }
        guard let compressed = deflateRaw(plain), !compressed.isEmpty, compressed.count <= Limits.maxCompressedBytes else {
            throw fail("DEFLATE_FAILURE", "Unable to compress payload")    // the codec's own OVERSIZE is wrapped as DEFLATE_FAILURE
        }
        let digest = sha256(compressed)
        let n = UInt32(plain.count)
        let header: [UInt8] = magic + [1, 1, UInt8((n >> 24) & 255), UInt8((n >> 16) & 255), UInt8((n >> 8) & 255), UInt8(n & 255)]
        let envelope = header + digest + compressed
        if envelope.count > Limits.maxEnvelopeBytes { throw fail("OVERSIZE", "Envelope limit exceeded") }
        let payload = prefix + base45Encode(envelope)
        if utf16Count(payload) > Limits.maxEncodedChars { throw fail("OVERSIZE", "Encoded payload limit exceeded") }
        return payload
    }
    /// `decodeSharedMatchV1(payload, codec)`.
    public static func decodeSharedMatchV1(_ payload: String) throws -> J {
        guard payload.hasPrefix(prefix) else { throw fail("NON_CUESCORE", "Not a CueScore Match Sharing payload") }
        if utf16Count(payload) > Limits.maxEncodedChars { throw fail("OVERSIZE", "Encoded payload limit exceeded") }
        let envelope = try base45Decode(String(payload.dropFirst(prefix.count)))
        if envelope.count > Limits.maxEnvelopeBytes { throw fail("OVERSIZE", "Envelope limit exceeded") }
        if envelope.count < headerBytes + digestBytes + 1 { throw fail("TRUNCATED", "Truncated payload") }
        if Array(envelope[0..<4]) != magic { throw fail("NON_CUESCORE", "Invalid envelope magic") }
        if envelope[4] != 1 { throw fail("UNSUPPORTED_VERSION", "Unsupported envelope version") }
        if envelope[5] != 1 { throw fail("UNSUPPORTED_VERSION", "Unsupported compression") }
        let expected = Int(envelope[6]) << 24 | Int(envelope[7]) << 16 | Int(envelope[8]) << 8 | Int(envelope[9])
        if expected < 2 || expected > Limits.maxInflatedBytes { throw fail("OVERSIZE", "Inflated payload limit exceeded") }
        let expectedDigest = Array(envelope[headerBytes..<(headerBytes + digestBytes)])
        let compressed = Array(envelope[(headerBytes + digestBytes)...])
        if compressed.isEmpty || compressed.count > Limits.maxCompressedBytes { throw fail("OVERSIZE", "Compressed payload limit exceeded") }
        if sha256(compressed) != expectedDigest { throw fail("DIGEST_MISMATCH", "Payload digest mismatch") }
        let plain: [UInt8]
        do { plain = try inflateRaw(compressed, expectedLength: expected) } catch { throw fail("INFLATE_FAILURE", "Unable to inflate payload") }
        if plain.count != expected { throw fail("TRUNCATED", "Inflated length mismatch") }
        var bytes = plain
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }     // TextDecoder drops a leading BOM
        guard let text = String(bytes: bytes, encoding: .utf8) else { throw fail("INVALID_SCHEMA", "Invalid UTF-8") }
        if utf16Count(text) > Limits.maxTextChars { throw fail("OVERSIZE", "Text limit exceeded") }
        guard let compact = try? PolysciasJSONText.decode(text) else { throw fail("INVALID_SCHEMA", "Invalid compact JSON") }
        try assertBoundedStructure(compact)
        return try expandSharedMatchV1(compact)
    }

    // MARK: QR (qrcodegen 1.8.0: QrSegment.makeAlphanumeric + QrCode.encodeSegments(segs, MEDIUM, 1, 30, -1, false))

    public struct QR: Equatable {
        public let version: Int
        public let size: Int
        public let modules: [[Bool]]
        public let mask: Int
        public static let ecc = "M", quietZone = 4, displaySizePt = 292, maxVersion = 30
        public func module(_ x: Int, _ y: Int) -> Bool { x >= 0 && x < size && y >= 0 && y < size && modules[y][x] }
    }
    static let eccCodewordsPerBlockM = [-1, 10, 16, 26, 18, 24, 16, 18, 22, 22, 26, 30, 22, 22, 24, 24, 28, 28, 26, 26, 26, 26, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28, 28]
    static let numBlocksM = [-1, 1, 1, 1, 2, 2, 4, 4, 4, 5, 5, 5, 8, 9, 9, 10, 10, 11, 13, 14, 16, 17, 17, 18, 20, 21, 23, 25, 26, 28, 29, 31, 33, 35, 37, 38, 40, 43, 45, 47, 49]
    static let alnumCharset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ $%*+-./:".utf16)

    static func rawDataModules(_ ver: Int) -> Int {
        var result = (16 * ver + 128) * ver + 64
        if ver >= 2 {
            let numAlign = ver / 7 + 2
            result -= (25 * numAlign - 10) * numAlign - 55
            if ver >= 7 { result -= 36 }
        }
        return result
    }
    static func dataCodewords(_ ver: Int) -> Int { rawDataModules(ver) / 8 - eccCodewordsPerBlockM[ver] * numBlocksM[ver] }
    static func rsMultiply(_ x: Int, _ y: Int) -> Int {
        var z = 0
        for i in stride(from: 7, through: 0, by: -1) { z = (z << 1) ^ ((z >> 7) * 0x11D); z ^= ((y >> i) & 1) * x }
        return z
    }
    static func rsDivisor(_ degree: Int) -> [Int] {
        var result = [Int](repeating: 0, count: degree - 1) + [1]
        var root = 1
        for _ in 0..<degree {
            for j in 0..<result.count { result[j] = rsMultiply(result[j], root); if j + 1 < result.count { result[j] ^= result[j + 1] } }
            root = rsMultiply(root, 0x02)
        }
        return result
    }
    static func rsRemainder(_ data: [Int], _ divisor: [Int]) -> [Int] {
        var result = [Int](repeating: 0, count: divisor.count)
        for b in data {
            let factor = b ^ result.removeFirst()
            result.append(0)
            for (i, coef) in divisor.enumerated() { result[i] ^= rsMultiply(coef, factor) }
        }
        return result
    }

    /// `createQr(payload)`: CSM1 alphanumeric text only; a payload that does not fit version 30 is OVERSIZE.
    public static func createQr(_ payload: String) throws -> QR {
        let text = Array(payload.utf16)
        guard payload.hasPrefix(prefix), !text.isEmpty, text.allSatisfy({ alnumCharset.contains($0) }) else { throw fail("INVALID_QR_PAYLOAD", "QR payload must be CSM1 alphanumeric text") }
        var bits: [Int] = []
        func append(_ val: Int, _ len: Int) { for i in stride(from: len - 1, through: 0, by: -1) { bits.append((val >> i) & 1) } }
        var data: [Int] = []
        func appendData(_ val: Int, _ len: Int) { for i in stride(from: len - 1, through: 0, by: -1) { data.append((val >> i) & 1) } }
        var i = 0
        while i + 2 <= text.count { appendData(alnumCharset.firstIndex(of: text[i])! * 45 + alnumCharset.firstIndex(of: text[i + 1])!, 11); i += 2 }
        if i < text.count { appendData(alnumCharset.firstIndex(of: text[i])!, 6) }
        func ccBits(_ v: Int) -> Int { v <= 9 ? 9 : v <= 26 ? 11 : 13 }
        var version = 1
        while true {
            let cc = ccBits(version)
            let used = text.count >= (1 << cc) ? Int.max : 4 + cc + data.count
            if used <= dataCodewords(version) * 8 { break }
            if version >= QR.maxVersion { throw fail("OVERSIZE", "Match sharing payload does not fit the supported Single QR") }
            version += 1
        }
        append(0x2, 4); append(text.count, ccBits(version)); bits += data
        let capacity = dataCodewords(version) * 8
        append(0, min(4, capacity - bits.count))
        append(0, (8 - bits.count % 8) % 8)
        var pad = 0xEC
        while bits.count < capacity { append(pad, 8); pad ^= 0xEC ^ 0x11 }
        var codewords = [Int](repeating: 0, count: bits.count / 8)
        for (index, bit) in bits.enumerated() { codewords[index >> 3] |= bit << (7 - (index & 7)) }
        var builder = QRBuilder(version: version, data: codewords)
        return builder.build()
    }

    struct QRBuilder {
        let version: Int, size: Int
        var modules: [[Bool]], isFunction: [[Bool]]
        let data: [Int]
        init(version: Int, data: [Int]) {
            self.version = version; self.data = data; size = version * 4 + 17
            modules = Array(repeating: Array(repeating: false, count: version * 4 + 17), count: version * 4 + 17)
            isFunction = modules
        }
        mutating func set(_ x: Int, _ y: Int, _ dark: Bool) { modules[y][x] = dark; isFunction[y][x] = true }
        mutating func build() -> QR {
            drawFunctionPatterns()
            drawCodewords(addEccAndInterleave(data))
            var best = 0, minPenalty = Int.max
            for m in 0..<8 {
                applyMask(m); drawFormatBits(m)
                let p = penalty()
                if p < minPenalty { best = m; minPenalty = p }
                applyMask(m)
            }
            applyMask(best); drawFormatBits(best)
            return QR(version: version, size: size, modules: modules, mask: best)
        }
        mutating func drawFunctionPatterns() {
            for i in 0..<size { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0) }
            drawFinder(3, 3); drawFinder(size - 4, 3); drawFinder(3, size - 4)
            let pos = alignmentPositions(), n = pos.count
            for i in 0..<n { for j in 0..<n where !(i == 0 && j == 0 || i == 0 && j == n - 1 || i == n - 1 && j == 0) { drawAlignment(pos[i], pos[j]) } }
            drawFormatBits(0)
            drawVersion()
        }
        mutating func drawFormatBits(_ mask: Int) {
            let dataBits = 0 << 3 | mask     // MEDIUM formatBits = 0
            var rem = dataBits
            for _ in 0..<10 { rem = (rem << 1) ^ ((rem >> 9) * 0x537) }
            let bits = (dataBits << 10 | rem) ^ 0x5412
            func bit(_ i: Int) -> Bool { (bits >> i) & 1 != 0 }
            for i in 0...5 { set(8, i, bit(i)) }
            set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8))
            for i in 9..<15 { set(14 - i, 8, bit(i)) }
            for i in 0..<8 { set(size - 1 - i, 8, bit(i)) }
            for i in 8..<15 { set(8, size - 15 + i, bit(i)) }
            set(8, size - 8, true)
        }
        mutating func drawVersion() {
            guard version >= 7 else { return }
            var rem = version
            for _ in 0..<12 { rem = (rem << 1) ^ ((rem >> 11) * 0x1F25) }
            let bits = version << 12 | rem
            for i in 0..<18 {
                let color = (bits >> i) & 1 != 0, a = size - 11 + i % 3, b = i / 3
                set(a, b, color); set(b, a, color)
            }
        }
        mutating func drawFinder(_ x: Int, _ y: Int) {
            for dy in -4...4 { for dx in -4...4 {
                let dist = max(abs(dx), abs(dy)), xx = x + dx, yy = y + dy
                if xx >= 0 && xx < size && yy >= 0 && yy < size { set(xx, yy, dist != 2 && dist != 4) }
            } }
        }
        mutating func drawAlignment(_ x: Int, _ y: Int) {
            for dy in -2...2 { for dx in -2...2 { set(x + dx, y + dy, max(abs(dx), abs(dy)) != 1) } }
        }
        func alignmentPositions() -> [Int] {
            if version == 1 { return [] }
            let numAlign = version / 7 + 2
            let step = version == 32 ? 26 : Int((Double(version * 4 + 4) / Double(numAlign * 2 - 2)).rounded(.up)) * 2
            var result = [6]
            var pos = size - 7
            while result.count < numAlign { result.insert(pos, at: 1); pos -= step }
            return result
        }
        func addEccAndInterleave(_ data: [Int]) -> [Int] {
            let numBlocks = PolysciasMatchSharing.numBlocksM[version], eccLen = PolysciasMatchSharing.eccCodewordsPerBlockM[version]
            let raw = PolysciasMatchSharing.rawDataModules(version) / 8
            let numShort = numBlocks - raw % numBlocks, shortLen = raw / numBlocks
            let divisor = PolysciasMatchSharing.rsDivisor(eccLen)
            var blocks: [[Int]] = []
            var k = 0
            for i in 0..<numBlocks {
                let len = shortLen - eccLen + (i < numShort ? 0 : 1)
                var dat = Array(data[k..<(k + len)]); k += len
                let ecc = PolysciasMatchSharing.rsRemainder(dat, divisor)
                if i < numShort { dat.append(0) }
                blocks.append(dat + ecc)
            }
            var result: [Int] = []
            for i in 0..<blocks[0].count { for (j, block) in blocks.enumerated() where i != shortLen - eccLen || j >= numShort { result.append(block[i]) } }
            return result
        }
        mutating func drawCodewords(_ data: [Int]) {
            var i = 0
            var right = size - 1
            while right >= 1 {
                if right == 6 { right = 5 }
                for vert in 0..<size { for j in 0..<2 {
                    let x = right - j, upward = ((right + 1) & 2) == 0, y = upward ? size - 1 - vert : vert
                    if !isFunction[y][x] && i < data.count * 8 { modules[y][x] = (data[i >> 3] >> (7 - (i & 7))) & 1 != 0; i += 1 }
                } }
                right -= 2
            }
        }
        mutating func applyMask(_ mask: Int) {
            for y in 0..<size { for x in 0..<size {
                let invert: Bool
                switch mask {
                case 0: invert = (x + y) % 2 == 0
                case 1: invert = y % 2 == 0
                case 2: invert = x % 3 == 0
                case 3: invert = (x + y) % 3 == 0
                case 4: invert = (x / 3 + y / 2) % 2 == 0
                case 5: invert = x * y % 2 + x * y % 3 == 0
                case 6: invert = (x * y % 2 + x * y % 3) % 2 == 0
                default: invert = ((x + y) % 2 + x * y % 3) % 2 == 0
                }
                if !isFunction[y][x] && invert { modules[y][x].toggle() }
            } }
        }
        func penalty() -> Int {
            var result = 0
            func addHistory(_ length: Int, _ history: inout [Int]) {
                var len = length
                if history[0] == 0 { len += size }
                history.removeLast(); history.insert(len, at: 0)
            }
            func countPatterns(_ h: [Int]) -> Int {
                let n = h[1]
                let core = n > 0 && h[2] == n && h[3] == n * 3 && h[4] == n && h[5] == n
                return (core && h[0] >= n * 4 && h[6] >= n ? 1 : 0) + (core && h[6] >= n * 4 && h[0] >= n ? 1 : 0)
            }
            func terminate(_ color: Bool, _ length: Int, _ history: inout [Int]) -> Int {
                var len = length
                if color { addHistory(len, &history); len = 0 }
                len += size
                addHistory(len, &history)
                return countPatterns(history)
            }
            for line in 0..<2 {
                for a in 0..<size {
                    var runColor = false, run = 0
                    var history = [0, 0, 0, 0, 0, 0, 0]
                    for b in 0..<size {
                        let color = line == 0 ? modules[a][b] : modules[b][a]
                        if color == runColor {
                            run += 1
                            if run == 5 { result += 3 } else if run > 5 { result += 1 }
                        } else {
                            addHistory(run, &history)
                            if !runColor { result += countPatterns(history) * 40 }
                            runColor = color; run = 1
                        }
                    }
                    result += terminate(runColor, run, &history) * 40
                }
            }
            for y in 0..<(size - 1) { for x in 0..<(size - 1) {
                let c = modules[y][x]
                if c == modules[y][x + 1] && c == modules[y + 1][x] && c == modules[y + 1][x + 1] { result += 3 }
            } }
            let dark = modules.reduce(0) { $0 + $1.filter { $0 }.count }
            let total = size * size
            let k = Int((Double(abs(dark * 20 - total * 10)) / Double(total)).rounded(.up)) - 1
            result += k * 10
            return result
        }
    }

    // MARK: Persistence (match-sharing-persistence-v1.js)

    static func localId(_ record: J?) -> String {
        let v = nn(record?["id"]) ?? nn(record?["matchId"])
        return trim(v.map { PolysciasThreeCushion.jsString($0) } ?? "")
    }
    static func optionalSharedId(_ record: J?) throws -> String? {
        let v = record?["sharedMatchId"]
        if nullish(v) { return nil }
        guard case .string(let s)? = v, isUuidV4String(s) else { throw fail("MALFORMED_SHARED_MATCH_ID", "sharedMatchId must be UUID v4 when present") }
        return s
    }
    public static func isCompletedMatch(_ record: J?) -> Bool {
        guard isObject(record), !localId(record).isEmpty, truthy(record?["players"]), truthy(record?["endedAt"]) else { return false }
        guard case .string(let r)? = record?["result"], ["win", "loss", "draw"].contains(r) else { return false }
        return [0.0, 1.0, 2.0].contains(number(record?["winner"]))
    }
    public static func findDuplicateSharedMatchId(_ records: [J], _ value: String, excludeLocalId: String = "") throws -> J? {
        guard isUuidV4String(value) else { throw fail("INVALID_UUID", "Invalid sharedMatchId") }
        let wanted = value.lowercased()
        return records.first { r in
            guard isCompletedMatch(r), localId(r) != excludeLocalId, case .string(let c)? = r["sharedMatchId"], isUuidV4String(c) else { return false }
            return c.lowercased() == wanted
        }
    }
    /// `prepareSharedMatchId`: the record's existing id, or a new UUID v4 (not stored yet).
    public static func prepareSharedMatchId(matchId: String, records: [J], demoMode: Bool, uuid: () -> String) throws -> String {
        if demoMode { throw fail("DEMO_EXPORT_REJECTED", "Demo matches cannot be shared") }
        guard let target = records.first(where: { localId($0) == matchId }) else { throw fail("MATCH_NOT_FOUND", "Match was not found") }
        if !isCompletedMatch(target) { throw fail("INELIGIBLE_MATCH", "Only completed matches can be shared") }
        if let existing = try optionalSharedId(target) { return existing }
        let generated = uuid()
        if !isUuidV4String(generated) { throw fail("INVALID_UUID_GENERATOR", "UUID factory must return UUID v4") }
        return generated
    }
    /// `persistSharedMatchId`: writes the id onto the record with read-back; on failure the original array is written back.
    public static func persistSharedMatchId(matchId: String, sharedMatchId: String, demoMode: Bool, read: () throws -> [J], replace: ([J]) throws -> Void) throws -> String {
        if demoMode { throw fail("DEMO_EXPORT_REJECTED", "Demo matches cannot be shared") }
        if !isUuidV4String(sharedMatchId) { throw fail("INVALID_UUID", "Invalid sharedMatchId") }
        let original = try read()
        guard let index = original.firstIndex(where: { localId($0) == matchId }) else { throw fail("MATCH_NOT_FOUND", "Match was not found") }
        let target = original[index]
        if !isCompletedMatch(target) { throw fail("INELIGIBLE_MATCH", "Only completed matches can be shared") }
        if let existing = try optionalSharedId(target) {
            if existing.lowercased() != sharedMatchId.lowercased() { throw fail("SHARED_MATCH_ID_CONFLICT", "Match already has a different sharedMatchId") }
            return existing
        }
        var next = original
        var updated = obj(target); updated["sharedMatchId"] = .string(sharedMatchId); next[index] = .object(updated)
        do {
            try replace(next)
            let stored = try read()
            guard stored.first(where: { localId($0) == matchId })?["sharedMatchId"] == .string(sharedMatchId) else { throw fail("PERSISTENCE_READBACK_FAILED", "sharedMatchId read-back did not match") }
            return sharedMatchId
        } catch {
            try? replace(original)
            throw error
        }
    }

    // MARK: Player drafts (match-sharing-player-drafts-v1.js)

    public static let playerNameMaxLength = 20
    static func nameKey(_ v: J?) -> String { trim(nn(v).map { PolysciasThreeCushion.jsString($0) } ?? "").lowercased(with: Locale(identifier: "ja")) }
    static func isValidLocalPlayer(_ player: J?) -> Bool {
        let name = trim(nn(player?["name"]).map { PolysciasThreeCushion.jsString($0) } ?? "")
        return isObject(player) && !trim(nn(player?["id"]).map { PolysciasThreeCushion.jsString($0) } ?? "").isEmpty && !name.isEmpty && name.unicodeScalars.count <= playerNameMaxLength
    }
    static func normalizeAvatar(_ avatar: J?) -> J {
        if avatar?["type"] == .string("photo"), case .string(let url)? = avatar?["dataUrl"],
           url.range(of: "^data:image/(jpeg|png|webp);base64,", options: .regularExpression) != nil { return .object(["type": .string("photo"), "dataUrl": .string(url)]) }
        if avatar?["type"] == .string("preset"), !trim(stringOr(avatar?["id"])).isEmpty { return .object(["type": .string("preset"), "id": .string(string(avatar?["id"]))]) }
        return .object(["type": .string("default"), "id": .string("default_silhouette")])
    }
    /// `validatePlayerDraft(input, existingPlayers, editingId)`.
    public static func validatePlayerDraft(_ input: J?, existing: [J], editingId: String? = nil) throws -> (name: String, memo: String, avatar: J) {
        let rawName = trim(nn(input?["name"]).map { PolysciasThreeCushion.jsString($0) } ?? "")
        if rawName.isEmpty { throw fail("PLAYER_NAME_REQUIRED", "Player name is required") }
        if rawName.unicodeScalars.count > playerNameMaxLength { throw fail("PLAYER_NAME_TOO_LONG", "Player name must be 20 characters or fewer") }
        let key = nameKey(.string(rawName))
        if existing.contains(where: { (nn($0["id"]).map { PolysciasThreeCushion.jsString($0) } ?? "") != (editingId ?? "") && nameKey($0["name"]) == key }) {
            throw fail("DUPLICATE_PLAYER_NAME", "A Player with the same name already exists")
        }
        let memo = trim(nn(input?["memo"]).map { PolysciasThreeCushion.jsString($0) } ?? "")
        return (rawName, String(decoding: Array(memo.utf16.prefix(100)), as: UTF16.self), normalizeAvatar(input?["avatar"]))
    }
    static func createLocalPlayerDraft(_ input: J?, existing: [J], now: Double, idFactory: () -> String) throws -> J {
        let normalized = try validatePlayerDraft(input, existing: existing)
        let id = trim(idFactory())
        if id.isEmpty { throw fail("INVALID_PLAYER_ID", "Player ID generation failed") }
        if existing.contains(where: { (nn($0["id"]).map { PolysciasThreeCushion.jsString($0) } ?? "") == id }) { throw fail("PLAYER_ID_COLLISION", "Generated Player ID already exists") }
        return .object(["id": .string(id), "name": .string(normalized.name), "memo": .string(normalized.memo), "avatar": normalized.avatar,
                        "createdAt": .number(now), "updatedAt": .number(now), "lastUsed": .null])
    }

    // MARK: Import transaction (match-sharing-transaction-v1.js)

    public enum Mapping: Equatable {
        case existing(playerId: String)
        case new(pendingKey: String, draft: J)
        var json: J {
            switch self {
            case .existing(let id): return .object(["kind": .string("existing"), "playerId": .string(id)])
            case .new(let key, let draft): return .object(["kind": .string("new"), "pendingKey": .string(key), "draft": draft])
            }
        }
    }
    static func idOf(_ v: J?) -> String { trim(nn(v?["id"]).map { PolysciasThreeCushion.jsString($0) } ?? "") }
    static func validateMappingPlan(_ plan: [Int: Mapping], _ logical: J) throws -> (Mapping, Mapping) {
        guard let first = plan[1], let second = plan[2] else { throw fail("MISSING_MAPPING", "Player 1 and Player 2 mappings are required") }
        if case .existing(let a) = first, case .existing(let b) = second, a == b { throw fail("SAME_LOCAL_PLAYER", "Player 1 and Player 2 must use different local Players") }
        if case .new(let ka, let da) = first, case .new(let kb, _) = second, (!ka.isEmpty && ka == kb) || (da == .null && false) { throw fail("SAME_PENDING_PLAYER", "Player 1 and Player 2 cannot use the same pending Player") }
        try validateSharedMatchV1(logical)
        return (first, second)
    }
    static func resolveMappings(_ logical: J, _ plan: [Int: Mapping], players: [J], now: Double, idFactory: () -> String) throws -> (bySide: [Int: J], created: [J]) {
        let (first, second) = try validateMappingPlan(plan, logical)
        var created: [J] = []
        func resolve(_ entry: Mapping, _ label: String) throws -> J {
            switch entry {
            case .existing(let id):
                guard let player = players.first(where: { idOf($0) == id }), isValidLocalPlayer(player) else { throw fail("INVALID_LOCAL_PLAYER", "\(label) local Player is missing or invalid") }
                return player
            case .new(_, let draft):
                let made = try createLocalPlayerDraft(draft, existing: players + created, now: now, idFactory: idFactory)
                created.append(made)
                return made
            }
        }
        let p1 = try resolve(first, "Player 1"), p2 = try resolve(second, "Player 2")
        if idOf(p1) == idOf(p2) { throw fail("SAME_LOCAL_PLAYER", "Player 1 and Player 2 must use different local Players") }
        return ([1: p1, 2: p2], created)
    }
    /// `buildReceiverLocalMatch(logical, mapping, options)`.
    public static func buildReceiverLocalMatch(_ logicalInput: J, bySide: [Int: J], localMatchId: String, appVersion: String, recordSchemaVersion: Double = 4,
                                               eventSchemaVersion: Double = 5, analysisSchemaVersion: Double = 2, checkedAt: String?) throws -> J {
        let logical = try validateSharedMatchV1(logicalInput)
        let id = trim(localMatchId)
        if id.isEmpty { throw fail("INVALID_LOCAL_MATCH_ID", "Receiver-local Match ID is required") }
        func playerFor(_ n: Int) throws -> J {
            guard let local = bySide[n], isValidLocalPlayer(local) else { throw fail("INVALID_LOCAL_PLAYER", "Mapped Player \(n) is invalid") }
            var p = obj(side(logical["players"], n))
            p["name"] = local["name"]; p["registeredPlayerId"] = local["id"]
            return .object(p)
        }
        let common: J = logical["eventMode"] == .string("common") ? logical["events"]! : .array([])
        let analysis: J = logical["eventMode"] == .string("common") ? (nn(logical["analysisEvents"]) ?? .array([])) : logical["events"]!
        let p1 = try playerFor(1), p2 = try playerFor(2)
        let progress = logical["progress"]!
        func last(_ v: J?) -> Double { number(truthy(arr(v).last) ? arr(v).last : .number(0)) }
        let match = logical["match"]!
        var record: [String: J] = [
            "id": .string(id), "sharedMatchId": logical["sharedMatchId"]!, "gameType": logical["gameType"]!,
            "recordSchemaVersion": .number(recordSchemaVersion == 0 || !recordSchemaVersion.isFinite ? 4 : recordSchemaVersion),
            "createdByAppVersion": .string(appVersion.isEmpty ? "1.0" : appVersion),
            "playedAt": logical["endedAt"]!, "startedAt": logical["startedAt"]!, "endedAt": logical["endedAt"]!,
            "winner": .number(number(logical["winner"])), "result": logical["result"]!,
            "inning": .number(number(match["inning"])), "rack": .number(number(match["rack"])),
            "breakRule": nn(match["breakRule"]) ?? .null, "initialBreaker": nn(match["initialBreaker"]) ?? .null, "rackResults": match["rackResults"]!,
            "category": .string(""), "season": .string(""), "playerReflections": .object([:]), "reflection": .null,
            "rulesEngine": .object(["schemaVersion": .number(2), "gameplayEventVersion": .string("7.2.0"),
                                    "ruleId": .string(truthy(match["ruleId"]) ? string(match["ruleId"]) : string(logical["gameType"]))]),
            "eventLog": .object(["schemaVersion": .number(eventSchemaVersion == 0 || !eventSchemaVersion.isFinite ? 5 : eventSchemaVersion),
                                 "undoModel": .string("snapshot_rebuild_with_event_invalidation_v7.2"), "events": common, "journal": .array([]), "undoCount": .number(0)]),
            "analysis": .object(["schemaVersion": .number(analysisSchemaVersion == 0 || !analysisSchemaVersion.isFinite ? 2 : analysisSchemaVersion), "events": analysis,
                                 "summary": logical["analysisSummary"] ?? .null, "report": .object(["recordingMode": logical["recordingMode"]!])]),
            "progress": progress,
            "consistencyAudit": .object(["schemaVersion": .number(1), "source": .string("active_common_event_log"),
                                         "checkedAt": .string(checkedAt?.isEmpty == false ? checkedAt! : string(logical["endedAt"])),
                                         "scoreMatchesProgress": .bool(last(progress["p1"]) == number(truthy(p1["score"]) ? p1["score"] : .number(0))
                                                                       && last(progress["p2"]) == number(truthy(p2["score"]) ? p2["score"] : .number(0))),
                                         "activeEventCount": .number(Double(arr(common).count))]),
            "players": .object(["1": p1, "2": p2]),
        ]
        let data = logical["discipline"] ?? .null
        switch string(logical["gameType"]) {
        case "nineBall": record["nineBall"] = data
        case "tenBall": record["tenBall"] = data
        case "jpa9Ball": record["jpa9"] = data
        case "straightPool": record["straightPool"] = data
        case "threeCushion": record["threeCushion"] = data
        default: break
        }
        return .object(record)
    }
    /// `canonical(left) === canonical(right)` as JSON text.
    static func semanticallyEqual(_ a: J, _ b: J) -> Bool { stableStringify(a) == stableStringify(b) }
    static func verifyReadBack(logical: J, bySide: [Int: J], localMatchId: String, createdPlayerIds: [String], players: [J], matches: [J]) throws -> J {
        let imported = matches.filter { idOf($0) == localMatchId }
        if imported.count != 1 { throw fail("READBACK_MISMATCH", "Imported Match was not read back exactly once") }
        let wanted = string(logical["sharedMatchId"]).lowercased()
        let shared = matches.filter { stringOr($0["sharedMatchId"]).lowercased() == wanted }
        if shared.count != 1 || idOf(shared[0]) != localMatchId { throw fail("READBACK_MISMATCH", "sharedMatchId read-back is not unique") }
        for pid in createdPlayerIds where players.filter({ idOf($0) == pid }).count != 1 { throw fail("READBACK_MISMATCH", "Created Player was not read back exactly once") }
        let record = imported[0]
        func reg(_ n: Int) -> String { let r = side(record["players"], n)?["registeredPlayerId"]; return truthy(r) ? idOf(.object(["id": r!])) : "" }
        if reg(1) != idOf(bySide[1]) || reg(2) != idOf(bySide[2]) { throw fail("READBACK_MISMATCH", "Receiver-local Player mapping did not match") }
        let rebuilt = try buildSharedMatchV1(record, sharedMatchId: string(logical["sharedMatchId"]))
        var expected = obj(logical)
        var players = obj(logical["players"])
        var e1 = obj(players["1"]); e1["name"] = bySide[1]?["name"]; players["1"] = .object(e1)
        var e2 = obj(players["2"]); e2["name"] = bySide[2]?["name"]; players["2"] = .object(e2)
        expected["players"] = .object(players)
        if !semanticallyEqual(rebuilt, .object(expected)) { throw fail("READBACK_MISMATCH", "Imported Match semantic facts did not match") }
        return record
    }
    public struct ImportResult: Equatable { public let importedLocalMatchId: String; public let sharedMatchId: String; public let createdPlayerIds: [String] }
    /// `importSharedMatch(...)`: players + matches written in one store transaction, read back, rolled back on mismatch.
    public static func importSharedMatch(logical input: J, plan: [Int: Mapping], demoMode: Bool, readPlayers: () throws -> [J], readMatches: () throws -> [J],
                                         perform: ([J], [J]) throws -> Void, restore: () throws -> Bool,
                                         playerIdFactory: () -> String, matchIdFactory: () -> String, now: Double, appVersion: String,
                                         recordSchemaVersion: Double, eventSchemaVersion: Double, analysisSchemaVersion: Double) throws -> ImportResult {
        if demoMode { throw fail("DEMO_IMPORT_REJECTED", "Demo matches cannot be imported") }
        let logical = try validateSharedMatchV1(input)
        _ = try validateMappingPlan(plan, logical)
        let sharedId = string(logical["sharedMatchId"])
        if try findDuplicateSharedMatchId(try readMatches(), sharedId) != nil { throw fail("DUPLICATE_SHARED_MATCH_ID", "This Match has already been imported") }
        let finalPlayers = try readPlayers(), finalMatches = try readMatches()
        if try findDuplicateSharedMatchId(finalMatches, sharedId) != nil { throw fail("DUPLICATE_SHARED_MATCH_ID", "This Match has already been imported") }
        let mapping = try resolveMappings(logical, plan, players: finalPlayers, now: now, idFactory: playerIdFactory)
        let localMatchId = trim(matchIdFactory())
        if localMatchId.isEmpty { throw fail("INVALID_LOCAL_MATCH_ID", "Match ID generation failed") }
        if localMatchId.lowercased() == sharedId.lowercased() { throw fail("LOCAL_MATCH_ID_COLLISION", "Local Match ID must be separate from sharedMatchId") }
        if finalMatches.contains(where: { idOf($0) == localMatchId }) { throw fail("LOCAL_MATCH_ID_COLLISION", "Generated Match ID already exists") }
        let imported = try buildReceiverLocalMatch(logical, bySide: mapping.bySide, localMatchId: localMatchId, appVersion: appVersion, recordSchemaVersion: recordSchemaVersion,
                                                   eventSchemaVersion: eventSchemaVersion, analysisSchemaVersion: analysisSchemaVersion, checkedAt: isoString(now))
        let nextPlayers = finalPlayers + mapping.created, nextMatches = finalMatches + [imported]
        var seen = Set<String>()
        for r in nextMatches { if let s = try optionalSharedId(r) { if !seen.insert(s.lowercased()).inserted { throw fail("DUPLICATE_SHARED_MATCH_ID", "sharedMatchId is duplicated") } } }
        do { try perform(nextPlayers, nextMatches) } catch {
            let text = "\(error)".lowercased()
            throw fail(text.contains("quota") || text.contains("full") ? "QUOTA_EXCEEDED" : "TRANSACTION_WRITE_FAILED", "Import transaction failed")
        }
        do {
            _ = try verifyReadBack(logical: logical, bySide: mapping.bySide, localMatchId: localMatchId, createdPlayerIds: mapping.created.map { idOf($0) },
                                   players: try readPlayers(), matches: try readMatches())
        } catch {
            let restored = (try? restore()) ?? false
            if !restored { throw fail("ROLLBACK_VERIFICATION_FAILED", "Import rollback could not be verified") }
            throw fail("READBACK_MISMATCH", "Import read-back failed and was rolled back")
        }
        return ImportResult(importedLocalMatchId: localMatchId, sharedMatchId: sharedId, createdPlayerIds: mapping.created.map { idOf($0) })
    }

    // MARK: Sender / receiver (match-sharing-sender-v1.js / -receiver-v1.js)

    /// `assertSenderEligible(record, {demoMode})`.
    public static func assertSenderEligible(_ record: J?, demoMode: Bool = false) throws {
        if demoMode { throw fail("DEMO_EXPORT_REJECTED", "Demo matches cannot be shared") }
        let status = (nn(record?["status"]) ?? nn(record?["state"])).map { PolysciasThreeCushion.jsString($0) }?.lowercased() ?? ""
        if record?["interrupted"] == .bool(true) || record?["completed"] == .bool(false) || record?["finalized"] == .bool(false)
            || ["active", "in-progress", "in_progress", "interrupted", "unfinished", "pending"].contains(status) {
            throw fail("INELIGIBLE_MATCH", "Only completed matches can be shared")
        }
        if !isCompletedMatch(record) { throw fail("INELIGIBLE_MATCH", "Only completed matches can be shared") }
        try assertExportEligible(record, demoMode: false)
    }
    public static func canShow(_ record: J?, resultMode: Bool, demoMode: Bool) -> Bool {
        if resultMode || demoMode { return false }
        return (try? assertSenderEligible(record)) != nil
    }
    public struct Prepared { public let record: J; public let logical: J; public let payload: String; public let qr: QR }
    /// `prepareShare(...)`: identity prepared, payload + QR built, then the identity is stored and read back.
    public static func prepareShare(matchId: String, demoMode: Bool, readRecords: () throws -> [J], replaceRecords: ([J]) throws -> Void, uuid: () -> String) throws -> Prepared {
        if demoMode { throw fail("DEMO_EXPORT_REJECTED", "Demo matches cannot be shared") }
        guard let before = try readRecords().first(where: { localId($0) == matchId && !matchId.isEmpty }) else { throw fail("MATCH_NOT_FOUND", "Match was not found") }
        try assertSenderEligible(before)
        let sharedId = try prepareSharedMatchId(matchId: matchId, records: try readRecords(), demoMode: false, uuid: uuid)
        if !isUuidV4String(sharedId) { throw fail("INVALID_UUID", "Shared Match identity is invalid") }
        let logical = try buildSharedMatchV1(before, sharedMatchId: sharedId)
        let payload: String
        do { payload = try encodeSharedMatchV1(logical) } catch let error as Failure { throw error } catch { throw fail("EXPORT_FAILED", "Match Sharing payload could not be created") }
        let qr = try createQr(payload)
        _ = try persistSharedMatchId(matchId: matchId, sharedMatchId: sharedId, demoMode: false, read: readRecords, replace: replaceRecords)
        guard let stored = try readRecords().first(where: { localId($0) == matchId }), stored["sharedMatchId"] == .string(sharedId) else {
            throw fail("PERSISTENCE_READBACK_FAILED", "Shared Match identity could not be verified")
        }
        try assertSenderEligible(stored)
        return Prepared(record: stored, logical: logical, payload: payload, qr: qr)
    }
    /// `matchSharingSenderErrorV1(error)` -> catalog key.
    public static func senderErrorKey(_ code: String) -> String {
        if ["DEMO_EXPORT_REJECTED", "INELIGIBLE_MATCH", "MATCH_NOT_FOUND"].contains(code) { return "p3.17e8948f" }
        if ["OVERSIZE", "QR_GENERATION_FAILED"].contains(code) { return "p3.68d55e88" }
        return "p3.330245d4"
    }
    /// `decodeScannedPayload({payload, records, demoMode})`.
    public static func decodeScannedPayload(_ payload: String?, records: [J], demoMode: Bool) throws -> J {
        if demoMode { throw fail("DEMO_RECEIVER_REJECTED", "Demo cannot start the Match Sharing receiver") }
        guard let payload, utf16Count(payload) <= Limits.maxEncodedChars else { throw fail("OVERSIZE", "Encoded payload limit exceeded") }
        let logical = try decodeSharedMatchV1(payload)
        try validateSharedMatchV1(logical)
        if try findDuplicateSharedMatchId(records, string(logical["sharedMatchId"])) != nil { throw fail("DUPLICATE", "The shared Match already exists") }
        return logical
    }
    /// `productError(error)`: code + catalog key + retryable.
    public static func productError(_ code: String) -> (code: String, key: String, retryable: Bool) {
        switch code {
        case "NON_CUESCORE": return (code, "p3.401db4a9", true)
        case "UNSUPPORTED_VERSION": return (code, "p3.652df53d", true)
        case "DUPLICATE": return (code, "p3.96c06549", true)
        case "DEMO_RECEIVER_REJECTED": return (code, "p3.3d851243", false)
        default: return (code.isEmpty ? "INVALID" : code, "p3.2568a684", true)
        }
    }
}
