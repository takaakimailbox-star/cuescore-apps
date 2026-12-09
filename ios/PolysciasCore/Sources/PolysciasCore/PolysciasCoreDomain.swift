import Foundation

// MARK: - JavaScript-compatible scalar values
//
// Stored CueScore data comes from the existing Web engine (localStorage JSON). Some fields are
// usually strings but may be numbers in legacy data. `PolysciasJSScalar` keeps the raw JSON
// scalar and reproduces the JavaScript `String(value)` and truthiness rules that the Web code
// relies on (`a || b || c`).

public enum PolysciasJSScalar: Codable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Double.self) { self = .number(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        self = .null
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    /// JavaScript truthiness (`""`, `0`, `NaN`, `false`, `null` are falsy).
    public var isTruthy: Bool {
        switch self {
        case .string(let value): return !value.isEmpty
        case .number(let value): return value != 0 && !value.isNaN
        case .bool(let value): return value
        case .null: return false
        }
    }

    /// JavaScript `String(value)` for the scalar kinds stored by CueScore.
    public var jsString: String {
        switch self {
        case .string(let value): return value
        case .number(let value): return PolysciasJS.numberToString(value)
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        }
    }

    /// JavaScript `Number(value) || 0` for numeric fields such as scores and goals.
    public var jsNumberOrZero: Double {
        switch self {
        case .number(let value): return value.isNaN ? 0 : value
        case .bool(let value): return value ? 1 : 0
        case .string(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return 0 }
            return Double(trimmed).flatMap { $0.isNaN ? nil : $0 } ?? 0
        case .null: return 0
        }
    }
}

public enum PolysciasJS {
    /// `a || b || c` over optional scalars: the first truthy value, otherwise nil.
    public static func firstTruthy(_ values: PolysciasJSScalar?...) -> PolysciasJSScalar? {
        values.first { $0?.isTruthy == true } ?? nil
    }

    public static func numberToString(_ value: Double) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
        if value == value.rounded(), abs(value) < 1e21 { return String(Int64(value)) }
        return String(value)
    }

    /// `new Date(value).getTime()` for the value kinds CueScore stores, returning nil for NaN.
    ///
    /// Supported: epoch milliseconds (numbers), the ECMAScript Date Time String Format
    /// (`YYYY-MM-DD`, `YYYY-MM-DDTHH:mm`, `…:ss`, `…:ss.sss`, with `Z` or `±HH:mm`; date-only is UTC
    /// and date-time without an offset is local time) and the `YYYY/MM/DD[ HH:mm[:ss]]` local form.
    /// Other implementation-specific strings are treated as invalid (NaN). Every record written by
    /// the app uses `Date.prototype.toISOString()`, which is inside the supported set.
    public static func dateTime(_ scalar: PolysciasJSScalar?) -> Double? {
        guard let scalar else { return 0 }
        switch scalar {
        case .null: return 0
        case .bool(let value): return value ? 1 : 0
        case .number(let value): return value.isFinite ? value.rounded(.towardZero) : nil
        case .string(let value): return parseDateString(value)
        }
    }

    /// `Number.isFinite(t) ? t : 0` for `new Date(value).getTime()`.
    public static func dateTimeOrZero(_ scalar: PolysciasJSScalar?) -> Double {
        dateTime(scalar) ?? 0
    }

    static func parseDateString(_ raw: String) -> Double? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        let isoPattern = #"^([+-]\d{6}|\d{4})(?:-(\d{2})(?:-(\d{2}))?)?(?:T(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,9}))?)?(Z|[+-]\d{2}:\d{2})?)?$"#
        if let match = firstMatch(isoPattern, in: text) {
            let year = Int(match[1]!)!
            let month = Int(match[2] ?? "1")!
            let day = Int(match[3] ?? "1")!
            let hasTime = match[4] != nil
            let hour = Int(match[4] ?? "0")!
            let minute = Int(match[5] ?? "0")!
            let second = Int(match[6] ?? "0")!
            let fraction = match[7].map { Int(($0 + "000").prefix(3))! } ?? 0
            guard (1...12).contains(month), (1...31).contains(day), hour <= 24, minute <= 59, second <= 59 else { return nil }
            if hour == 24 && (minute != 0 || second != 0 || fraction != 0) { return nil }
            let zone = match[8]
            var offsetSeconds: Int?
            if let zone {
                if zone == "Z" { offsetSeconds = 0 } else {
                    let sign = zone.hasPrefix("-") ? -1 : 1
                    let parts = zone.dropFirst().split(separator: ":")
                    offsetSeconds = sign * (Int(parts[0])! * 3600 + Int(parts[1])! * 60)
                }
            } else if !hasTime {
                offsetSeconds = 0
            }
            return compose(year: year, month: month, day: day, hour: hour, minute: minute, second: second,
                           millisecond: fraction, offsetSeconds: offsetSeconds)
        }
        let slashPattern = #"^(\d{4})/(\d{1,2})/(\d{1,2})(?:[ T](\d{1,2}):(\d{2})(?::(\d{2}))?)?$"#
        if let match = firstMatch(slashPattern, in: text) {
            let month = Int(match[2]!)!, day = Int(match[3]!)!
            let hour = Int(match[4] ?? "0")!, minute = Int(match[5] ?? "0")!, second = Int(match[6] ?? "0")!
            guard (1...12).contains(month), (1...31).contains(day), hour <= 23, minute <= 59, second <= 59 else { return nil }
            return compose(year: Int(match[1]!)!, month: month, day: day, hour: hour, minute: minute, second: second,
                           millisecond: 0, offsetSeconds: nil)
        }
        return nil
    }

    private static func compose(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int,
                                millisecond: Int, offsetSeconds: Int?) -> Double? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = offsetSeconds.flatMap { TimeZone(secondsFromGMT: $0) } ?? TimeZone.current
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour == 24 ? 0 : hour
        components.minute = minute
        components.second = second
        guard let date = calendar.date(from: components) else { return nil }
        // Reject overflowing days such as 2026-02-31 (JavaScript returns NaN for them in ISO form).
        let check = calendar.dateComponents([.year, .month, .day], from: date)
        guard check.year == year, check.month == month, check.day == day else { return nil }
        let base = (date.timeIntervalSince1970 * 1000).rounded() + Double(millisecond)
        return hour == 24 ? base + 86_400_000 : base
    }

    private static func firstMatch(_ pattern: String, in text: String) -> [String?]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let result = regex.firstMatch(in: text, range: range) else { return nil }
        return (0..<result.numberOfRanges).map { index in
            let nsRange = result.range(at: index)
            guard nsRange.location != NSNotFound, let swiftRange = Range(nsRange, in: text) else { return nil }
            return String(text[swiftRange])
        }
    }

    /// `String.prototype.trim()`.
    public static func trim(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// `toLocaleLowerCase("ja")` — CueScoreDomainV1.IDENTITY_LOCALE.
    public static func identityLower(_ value: String) -> String {
        value.lowercased(with: Locale(identifier: "ja"))
    }

    /// `a.localeCompare(b, "ja", options)` — CueScoreDomainV1.SORT_LOCALE.
    public static func localeCompare(_ lhs: String, _ rhs: String, numeric: Bool) -> Int {
        let options: String.CompareOptions = numeric ? [.numeric] : []
        switch lhs.compare(rhs, options: options, range: nil, locale: Locale(identifier: "ja")) {
        case .orderedAscending: return -1
        case .orderedDescending: return 1
        case .orderedSame: return 0
        }
    }
}

// MARK: - Disciplines

public enum PolysciasDisciplineID: String, CaseIterable, Codable {
    case eightBall = "8ball"
    case nineBall = "9ball"
    case tenBall = "10ball"
    case jpa9 = "jpa9"
    case rotation = "rotation"
    case straightPool = "straightPool"
    case threeCushion = "threeCushion"

    /// Adopted Home order (Official 132/133): 2 columns × 3 rows.
    public static let homeOrder: [PolysciasDisciplineID] = [.nineBall, .eightBall, .tenBall, .jpa9, .rotation, .straightPool, .threeCushion]
    /// History filter chip order (`recordsDisciplineDefsV2`).
    public static let historyOrder: [PolysciasDisciplineID] = [.nineBall, .eightBall, .tenBall, .rotation, .straightPool, .jpa9, .threeCushion]

    public var displayName: String {
        switch self {
        case .eightBall: return "8-Ball"
        case .nineBall: return "9-Ball"
        case .tenBall: return "10-Ball"
        case .jpa9: return "JPA 9-Ball"
        case .rotation: return "Rotation"
        case .straightPool: return "14-1"
        case .threeCushion: return "3 Cushion"
        }
    }

    /// `recordDisciplineV2(record)`.
    public static func fromRecord(gameType: PolysciasJSScalar?, disciplineId: PolysciasJSScalar?, ruleId: PolysciasJSScalar?) -> PolysciasDisciplineID {
        let source = PolysciasJS.firstTruthy(gameType, disciplineId, ruleId)?.jsString ?? "rotation"
        let folded = source.precomposedStringWithCompatibilityMapping.lowercased()
        let raw = String(folded.unicodeScalars.filter { scalar in
            !(CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar == "_" || scalar == "." || scalar == "-")
        }.map(Character.init))
        if ["8ball", "eightball", "8"].contains(raw) { return .eightBall }
        if ["9ball", "nineball", "nine", "9"].contains(raw) { return .nineBall }
        if ["10ball", "tenball", "ten", "10"].contains(raw) { return .tenBall }
        if ["jpa9", "jpa9ball", "jpanineball"].contains(raw) { return .jpa9 }
        if ["straightpool", "141", "14", "fourteenone"].contains(raw) { return .straightPool }
        if ["threecushion", "3cushion", "3c", "carom"].contains(raw) { return .threeCushion }
        return .rotation
    }
}

// MARK: - Stored data (read-side subset)

public struct PolysciasAvatar: Codable, Equatable {
    public var type: String?
    public var id: String?
    public var dataUrl: String?

    public init(type: String? = nil, id: String? = nil, dataUrl: String? = nil) {
        self.type = type
        self.id = id
        self.dataUrl = dataUrl
    }

    public static let defaultSource = "assets/icons/avatar/default/avatar_default_silhouette.png"

    /// `playerAvatarSourceV2(normalizePlayerAvatarV2(avatar))` for an avatar that the Web engine has
    /// already normalized (`cueScoreNormalizePlayersToDefaultAvatarV4`).
    public var source: String {
        if type == "photo", let dataUrl, dataUrl.range(of: #"^data:image/(jpeg|png|webp);base64,"#, options: .regularExpression) != nil {
            return dataUrl
        }
        if type == "preset", let id, let source = Self.presetSource(id) { return source }
        return Self.defaultSource
    }

    /// Preset ids follow `PLAYER_AVATAR_PRESETS_V5`: `<category>_<number>`.
    public static func presetSource(_ id: String) -> String? {
        let categories: [String: Set<String>] = [
            "male": Set((1...14).map { String(format: "%02d", $0) }),      // SCORE-PO-REVIEW-20261130-2358 item 8: + 11...14
            "female": Set((1...14).map { String(format: "%02d", $0) }),    // SCORE-PO-REVIEW-20261130-2358 item 8: + 11...14
            "animal": Set((1...10).map { String(format: "%02d", $0) }),
            "flower": Set((1...10).map { String(format: "%02d", $0) }),
            "ball": Set(["cue"] + (1...15).map { String(format: "%02d", $0) })
        ]
        guard let separator = id.firstIndex(of: "_") else { return nil }
        let category = String(id[..<separator])
        let number = String(id[id.index(after: separator)...])
        guard categories[category]?.contains(number) == true else { return nil }
        return "assets/icons/avatar/\(category)/avatar_\(id).png"
    }
}

public struct PolysciasPlayer: Codable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var isPrimary: Bool?
    public var memo: String?
    public var avatar: PolysciasAvatar?

    public init(id: String, name: String, isPrimary: Bool? = nil, memo: String? = nil, avatar: PolysciasAvatar? = nil) {
        self.id = id
        self.name = name
        self.isPrimary = isPrimary
        self.memo = memo
        self.avatar = avatar
    }

    public var isMainPlayer: Bool { isPrimary == true }
    public var avatarSource: String { (avatar ?? PolysciasAvatar()).source }
}

public struct PolysciasRecordSide: Codable, Equatable {
    public var name: PolysciasJSScalar?
    public var score: PolysciasJSScalar?
    public var goal: PolysciasJSScalar?
    public var registeredPlayerId: PolysciasJSScalar?

    public init(name: PolysciasJSScalar? = nil, score: PolysciasJSScalar? = nil, goal: PolysciasJSScalar? = nil, registeredPlayerId: PolysciasJSScalar? = nil) {
        self.name = name
        self.score = score
        self.goal = goal
        self.registeredPlayerId = registeredPlayerId
    }

    /// `String(side?.name || "")`.
    var nameString: String { name.map { $0.isTruthy ? $0.jsString : "" } ?? "" }
    /// `String(side?.registeredPlayerId || "")`.
    var registeredIdString: String { registeredPlayerId.map { $0.isTruthy ? $0.jsString : "" } ?? "" }
}

/// The read-side subset of a stored match record (`rotationScoreboard.matchRecords.v1` entries
/// after `normalizeMatchRecordV680`). Only fields used by list, order and eligibility rules.
public struct PolysciasRecordSummary: Codable, Equatable {
    public var id: PolysciasJSScalar?
    public var matchId: PolysciasJSScalar?
    public var gameType: PolysciasJSScalar?
    public var disciplineId: PolysciasJSScalar?
    public var ruleId: PolysciasJSScalar?
    public var endedAt: PolysciasJSScalar?
    public var playedAt: PolysciasJSScalar?
    public var startedAt: PolysciasJSScalar?
    public var createdAt: PolysciasJSScalar?
    public var winner: PolysciasJSScalar?
    public var inProgress: PolysciasJSScalar?
    public var status: PolysciasJSScalar?
    public var completed: PolysciasJSScalar?
    public var players: [String: PolysciasRecordSide]?
    /// Display-only date text produced by the Web engine (`formatRecordListDate`, localized).
    public var dateLabel: String?

    public init(id: PolysciasJSScalar? = nil, matchId: PolysciasJSScalar? = nil, gameType: PolysciasJSScalar? = nil,
                disciplineId: PolysciasJSScalar? = nil, ruleId: PolysciasJSScalar? = nil, endedAt: PolysciasJSScalar? = nil,
                playedAt: PolysciasJSScalar? = nil, startedAt: PolysciasJSScalar? = nil, createdAt: PolysciasJSScalar? = nil,
                winner: PolysciasJSScalar? = nil, inProgress: PolysciasJSScalar? = nil, status: PolysciasJSScalar? = nil,
                completed: PolysciasJSScalar? = nil, players: [String: PolysciasRecordSide]? = nil, dateLabel: String? = nil) {
        self.id = id
        self.matchId = matchId
        self.gameType = gameType
        self.disciplineId = disciplineId
        self.ruleId = ruleId
        self.endedAt = endedAt
        self.playedAt = playedAt
        self.startedAt = startedAt
        self.createdAt = createdAt
        self.winner = winner
        self.inProgress = inProgress
        self.status = status
        self.completed = completed
        self.players = players
        self.dateLabel = dateLabel
    }

    public var stableID: String { (PolysciasJS.firstTruthy(id, matchId)?.jsString) ?? "" }
    public var recordIDString: String { id.map { $0.isTruthy ? $0.jsString : "" } ?? "" }
    public var side1: PolysciasRecordSide { players?["1"] ?? PolysciasRecordSide() }
    public var side2: PolysciasRecordSide { players?["2"] ?? PolysciasRecordSide() }
    public var discipline: PolysciasDisciplineID {
        PolysciasDisciplineID.fromRecord(gameType: gameType, disciplineId: disciplineId, ruleId: ruleId)
    }
    public var winnerNumber: Int {
        guard let winner else { return 0 }
        let value = winner.jsNumberOrZero
        return value == 1 ? 1 : value == 2 ? 2 : Int(value)
    }
}

// MARK: - Free / Pro record eligibility (record-access-v1.js)

public enum PolysciasRecordPolicy {
    public static let freeLimit = 20

    /// `time(record)` in record-access-v1.js.
    public static func time(_ record: PolysciasRecordSummary) -> Double {
        let value = PolysciasJS.firstTruthy(record.endedAt, record.playedAt, record.startedAt, record.createdAt)
        return PolysciasJS.dateTimeOrZero(value)
    }

    /// `stableNewest(a, b) < 0` — true when `a` sorts before `b`.
    public static func stableNewestComparator(_ lhs: PolysciasRecordSummary, _ rhs: PolysciasRecordSummary) -> Int {
        let timeOrder = time(rhs) - time(lhs)
        if timeOrder != 0 { return timeOrder < 0 ? -1 : 1 }
        return PolysciasJS.localeCompare(rhs.stableID, lhs.stableID, numeric: true)
    }

    /// `getEligibleRecords(records)` — Pro: every record in stored order; Free: newest 20.
    public static func eligibleRecords(_ records: [PolysciasRecordSummary], isPro: Bool) -> [PolysciasRecordSummary] {
        if isPro { return records }
        return Array(stableSort(records, by: stableNewestComparator).prefix(freeLimit))
    }

    /// `hasHiddenRecords(records)`.
    public static func hasHiddenRecords(_ records: [PolysciasRecordSummary], isPro: Bool) -> Bool {
        !isPro && records.count > freeLimit
    }
}

/// JavaScript `Array.prototype.sort` is stable; Swift's `sort` is not guaranteed to be.
public func stableSort<T>(_ values: [T], by comparator: (T, T) -> Int) -> [T] {
    values.enumerated().sorted { lhs, rhs in
        let order = comparator(lhs.element, rhs.element)
        return order != 0 ? order < 0 : lhs.offset < rhs.offset
    }.map(\.element)
}

// MARK: - History list (filteredMatchRecordsV31, discipline + order part used by the History tab)

public enum PolysciasHistoryList {
    static func listTime(_ record: PolysciasRecordSummary) -> Double {
        PolysciasJS.dateTimeOrZero(PolysciasJS.firstTruthy(record.endedAt, record.playedAt))
    }

    /// Records of the selected discipline (`"all"` keeps every record), newest first, then id.
    public static func filtered(_ records: [PolysciasRecordSummary], discipline: String) -> [PolysciasRecordSummary] {
        let selected = discipline == "all" ? nil : PolysciasDisciplineID(rawValue: discipline)
        let matching = records.filter { record in
            discipline == "all" || record.discipline == selected
        }
        return stableSort(matching) { lhs, rhs in
            let order = listTime(rhs) - listTime(lhs)
            if order != 0 { return order < 0 ? -1 : 1 }
            return PolysciasJS.localeCompare(lhs.recordIDString, rhs.recordIDString, numeric: false)
        }
    }

    /// `Race to N` or `Race a/b` (renderMatchRecords).
    public static func raceLabel(_ record: PolysciasRecordSummary) -> String {
        let goal1 = record.side1.goal?.jsNumberOrZero ?? 0
        let goal2 = record.side2.goal?.jsNumberOrZero ?? 0
        let first = PolysciasJS.numberToString(goal1)
        let second = PolysciasJS.numberToString(goal2)
        return goal1 == goal2 ? "Race to \(first)" : "Race \(first)/\(second)"
    }

    public static func score(_ side: PolysciasRecordSide) -> String {
        PolysciasJS.numberToString(side.score?.jsNumberOrZero ?? 0)
    }

    /// `p.name || "Player1"` / `"Player2"` as shown on the history card.
    public static func displayName(_ side: PolysciasRecordSide, fallback: String) -> String {
        guard let name = side.name, name.isTruthy else { return fallback }
        return name.jsString
    }
}

// MARK: - Player identity and order

public enum PolysciasPlayerIdentity {
    /// `recordsForRegisteredPlayer(player)` over already-eligible records (unsorted membership).
    public static func records(for player: PolysciasPlayer, in eligible: [PolysciasRecordSummary]) -> [PolysciasRecordSummary] {
        let normalizedName = PolysciasJS.identityLower(PolysciasJS.trim(player.name))
        let playerID = PolysciasJS.trim(player.id)
        func matches(_ side: PolysciasRecordSide) -> Bool {
            let registered = PolysciasJS.trim(side.registeredIdString)
            if !registered.isEmpty { return registered == playerID }
            return PolysciasJS.identityLower(PolysciasJS.trim(side.nameString)) == normalizedName
        }
        return eligible.filter { matches($0.side1) || matches($0.side2) }
    }

    /// `historicalPlayerProfileV1(data, players)` — the registered player shown for a record side.
    public static func registeredProfile(for side: PolysciasRecordSide, players: [PolysciasPlayer]) -> PolysciasPlayer? {
        let registeredID = PolysciasJS.trim(side.registeredIdString)
        let normalizedName = PolysciasJS.identityLower(PolysciasJS.trim(side.nameString))
        if !registeredID.isEmpty {
            return players.first { PolysciasJS.trim($0.id) == registeredID }
        }
        return players.first { PolysciasJS.identityLower(PolysciasJS.trim($0.name)) == normalizedName }
    }
}

public enum PolysciasPlayerLibraryOrder {
    /// `recordTime(record)` in player-library-order-v1.js.
    public static func recordTime(_ record: PolysciasRecordSummary) -> Double {
        if record.inProgress == .bool(true) || record.status == .string("in-progress") || record.completed == .bool(false) {
            return 0
        }
        return PolysciasJS.dateTimeOrZero(PolysciasJS.firstTruthy(record.endedAt, record.playedAt, record.startedAt))
    }

    public static func latestCompletedMatchTime(_ records: [PolysciasRecordSummary]) -> Double {
        max(0, records.map(recordTime).max() ?? 0)
    }

    /// `orderPlayers(players, recordsForPlayer)`: main player, newest completed match, registration order.
    public static func orderPlayers(_ players: [PolysciasPlayer], recordsForPlayer: (PolysciasPlayer) -> [PolysciasRecordSummary]) -> [PolysciasPlayer] {
        let entries = players.enumerated().map { index, player in
            (player: player, index: index, latest: latestCompletedMatchTime(recordsForPlayer(player)))
        }
        return entries.sorted { lhs, rhs in
            let lhsMain = lhs.player.isMainPlayer ? 1 : 0
            let rhsMain = rhs.player.isMainPlayer ? 1 : 0
            if lhsMain != rhsMain { return lhsMain > rhsMain }
            if lhs.latest != rhs.latest { return lhs.latest > rhs.latest }
            return lhs.index < rhs.index
        }.map(\.player)
    }

    /// Player tab order: `orderPlayers` over Free/Pro-eligible records (renderPlayerLibrary, management mode).
    public static func managementOrder(players: [PolysciasPlayer], records: [PolysciasRecordSummary], isPro: Bool) -> [PolysciasPlayer] {
        let eligible = PolysciasRecordPolicy.eligibleRecords(records, isPro: isPro)
        return orderPlayers(players) { PolysciasPlayerIdentity.records(for: $0, in: eligible) }
    }

    /// Player search (`toLocaleLowerCase(IDENTITY_LOCALE)` + `includes`).
    public static func matchesSearch(_ player: PolysciasPlayer, query: String) -> Bool {
        let normalizedQuery = PolysciasJS.identityLower(PolysciasJS.trim(query))
        if normalizedQuery.isEmpty { return true }
        return PolysciasJS.identityLower(player.name).contains(normalizedQuery)
    }
}

// MARK: - Race to / Skill Level options (openRacePickerV1)

public struct PolysciasRaceOption: Equatable, Codable {
    public var value: String
    public var label: String
    /// JPA target points (`SL n` rows only).
    public var target: Int?
    public var isOther: Bool { value == "other" }

    public init(value: String, label: String, target: Int? = nil) {
        self.value = value
        self.label = label
        self.target = target
    }
}

public enum PolysciasRaceOptions {
    /// `JPA9_SL_TARGETS`.
    public static let jpaTargets: [Int: Int] = [1: 14, 2: 19, 3: 25, 4: 31, 5: 38, 6: 46, 7: 55, 8: 65, 9: 75]

    public static func presetValues(for discipline: PolysciasDisciplineID) -> [Int] {
        switch discipline {
        case .eightBall, .nineBall, .tenBall: return Array(1...10)
        case .straightPool: return [30, 60, 90]                 // SCORE-PO-REVIEW-20261130-2358 item 3 (was 25...150 by 25)
        case .threeCushion: return Array(7...40)
        case .rotation: return [61, 120, 180, 300]              // SCORE-PO-REVIEW-20261130-2358 item 2 (was 61/90/120/150/180/240/300)
        case .jpa9: return Array(1...9)
        }
    }

    /// The rows shown by the Race-to sheet. A current value outside the presets is injected in
    /// ascending position (not for JPA). `other` is always last (not for JPA).
    public static func options(for discipline: PolysciasDisciplineID, currentValue: Int?) -> [PolysciasRaceOption] {
        if discipline == .jpa9 {
            return presetValues(for: .jpa9).map { level in
                PolysciasRaceOption(value: String(level), label: "SL \(level)", target: jpaTargets[level])
            }
        }
        var values = presetValues(for: discipline)
        if let currentValue, currentValue > 0, !values.contains(currentValue) {
            if let insertAfter = values.lastIndex(where: { $0 < currentValue }) {
                values.insert(currentValue, at: insertAfter + 1)
            } else {
                values.insert(currentValue, at: 0)
            }
        }
        return values.map { PolysciasRaceOption(value: String($0), label: String($0)) }
            + [PolysciasRaceOption(value: "other", label: "other")]
    }
}

/// SCORE-PO-REVIEW-20261130-2358 item 1: the setup's Race to per discipline and slot, kept across launches under its own native-only
/// setting key (like "cueScore.shotClock.v1": not part of the Build99 demo namespace, Backup or match data). A discipline without a kept
/// value starts at its smallest preset. JPA keeps its existing Skill Level key ("cueScore.jpa9.skillLevels.v1") and starts at SL 1 when
/// nothing is stored there. Only values the player applied (a preset or a valid "other") are written; a stored value that is not a whole
/// number in the discipline's range is ignored (never repaired), so an invalid entry falls back to the first value.
public enum PolysciasRaceMemory {
    public static let key = "cueScore.raceValues.v1"
    /// Setup discipline ids (cueScore.selectedDiscipline.v1) whose Race to is kept here.
    public static let disciplines = ["rotation", "8ball", "9ball", "10ball", "straightPool", "threeCushion"]

    /// The first value of a discipline (also JPA: SL 1): its smallest preset.
    public static func initialValue(_ discipline: String) -> Int? {
        guard let id = PolysciasDisciplineID(rawValue: discipline) else { return nil }
        return PolysciasRaceOptions.presetValues(for: id).min()
    }

    /// `applyRaceValueV1`'s accepted range for a value of the discipline (9-Ball / 10-Ball / 3 Cushion 1...100, others 1...1000).
    public static func limits(_ discipline: String) -> ClosedRange<Double> {
        ["8ball", "9ball", "10ball", "threeCushion"].contains(discipline) ? 1...100 : 1...1000
    }

    public static func isValid(_ value: Double, _ discipline: String) -> Bool {
        value.isFinite && value.rounded(.towardZero) == value && limits(discipline).contains(value)
    }

    /// The stored map: discipline -> slot ("1" / "2") -> value. Unknown disciplines / slots and invalid values are dropped.
    public static func decode(_ text: String?) -> [String: [String: Int]] {
        guard let text, let data = text.data(using: .utf8), case .object(let root)? = try? JSONDecoder().decode(PolysciasJSONValue.self, from: data) else { return [:] }
        var out: [String: [String: Int]] = [:]
        for discipline in disciplines {
            guard case .object(let slots)? = root[discipline] else { continue }
            for slot in ["1", "2"] {
                guard case .number(let value)? = slots[slot], isValid(value, discipline) else { continue }
                out[discipline, default: [:]][slot] = Int(value)
            }
        }
        return out
    }

    public static func encode(_ values: [String: [String: Int]]) -> String {
        var root: [String: PolysciasJSONValue] = [:]
        for (discipline, slots) in values where disciplines.contains(discipline) {
            var o: [String: PolysciasJSONValue] = [:]
            for (slot, value) in slots where ["1", "2"].contains(slot) && isValid(Double(value), discipline) { o[slot] = .number(Double(value)) }
            if !o.isEmpty { root[discipline] = .object(o) }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return (try? encoder.encode(PolysciasJSONValue.object(root))).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
