import Foundation

// Polyscias full-native Gate3 (G3A, 2026-11-26): the player library, ported from the public Build99 e755 (index.html):
// normalizePlayerAvatarV2 10184, playerAvatarSourceV2 10192, normalizePlayerRecordAvatarV4 / cueScoreNormalizePlayersToDefaultAvatarV4
// (readPlayerLibrary 10247 / writePlayerLibrary 10265), primaryPlayerV1 10276, setExclusivePrimaryPlayerV1 10280, makePlayerId 10328,
// savePlayerEditor 11626 (validation, duplicate name, add / edit, exclusive main player), deletePlayerByIdV1 11734 (in-progress participant
// refusal, createDestructiveBackupV132 9671, history kept), PLAYER_AVATAR_PRESETS_V5 10168-10179.
// Store reads / writes go through PolysciasNativeStore (verified write; a failed write keeps the previous bytes).

/// JSON text written by the Web engine can hold unpaired UTF-16 surrogate escapes (`"\ud83d"`): `String.slice(0, 100)` on a memo can cut an emoji
/// in half and `JSON.stringify` then escapes the lone half. Swift strings cannot hold an unpaired surrogate and JSONDecoder / JSONSerialization
/// refuse the whole text, so every reader of Web-written JSON decodes through here: an unpaired surrogate escape becomes U+FFFD, everything
/// else is unchanged (Gate3 G3A finding, public player library oracle).
public enum PolysciasJSONText {
    public static func sanitizedLoneSurrogates(_ text: String) -> String {
        guard text.contains("\\u") else { return text }
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var i = 0
        func hexAt(_ j: Int) -> UInt32? {
            guard j + 5 < scalars.count + 0, scalars[j] == "\\", scalars[j + 1] == "u" else { return nil }
            var v: UInt32 = 0
            for k in 2...5 { guard let d = Int(String(scalars[j + k]), radix: 16) else { return nil }; v = v * 16 + UInt32(d) }
            return v
        }
        while i < scalars.count {
            if scalars[i] == "\\" && i + 1 < scalars.count {
                if scalars[i + 1] == "u", let v = hexAt(i) {
                    if (0xD800...0xDBFF).contains(v), let low = hexAt(i + 6), (0xDC00...0xDFFF).contains(low) {
                        out.append(contentsOf: scalars[i..<(i + 12)]); i += 12; continue
                    }
                    if (0xD800...0xDFFF).contains(v) { out.append(contentsOf: "\\ufffd".unicodeScalars); i += 6; continue }
                    out.append(contentsOf: scalars[i..<(i + 6)]); i += 6; continue
                }
                out.append(scalars[i]); out.append(scalars[i + 1]); i += 2; continue   // any other escape, kept as is
            }
            out.append(scalars[i]); i += 1
        }
        return String(out)
    }

    public static func decode(_ text: String) throws -> PolysciasJSONValue {
        try JSONDecoder().decode(PolysciasJSONValue.self, from: Data(sanitizedLoneSurrogates(text).utf8))
    }
}

public enum PolysciasPlayerLibrary {
    public typealias J = PolysciasJSONValue
    public static let key = "rotationScoreboard.players.v1"
    public static let nameMaxLength = 20          // PLAYER_NAME_MAX_LENGTH (code points)
    public static let memoMaxUnits = 100          // String.slice(0, 100): UTF-16 code units
    public static let defaultAvatarId = "default_silhouette"
    public static let defaultAvatarSource = "assets/icons/avatar/default/avatar_default_silhouette.png"

    /// PLAYER_AVATAR_PRESETS_V5 ids in order (category, ids). SCORE-PO-REVIEW-20261130-2358 item 8: male_11...14 and female_11...14 follow
    /// the unchanged 01...10 (cut from the adopted 8-avatar sample; no existing image or id is replaced).
    public static let presetCategories: [(category: String, ids: [String])] = [
        ("male", (1...14).map { "male_" + String(format: "%02d", $0) }),
        ("female", (1...14).map { "female_" + String(format: "%02d", $0) }),
        ("animal", (1...10).map { "animal_" + String(format: "%02d", $0) }),
        ("flower", (1...10).map { "flower_" + String(format: "%02d", $0) }),
        ("ball", ["ball_cue"] + (1...15).map { "ball_" + String(format: "%02d", $0) })
    ]
    public static let presetSources: [String: String] = {
        var out: [String: String] = [:]
        for (category, ids) in presetCategories { for id in ids { out[id] = "assets/icons/avatar/\(category)/avatar_\(id).png" } }
        return out
    }()

    /// PLAYER_AVATAR_CATEGORY_V5 label keys per preset (index.html 10168-10173; ball_01...ball_15 use p3.658e9eaa with {p}).
    public static let presetLabelKeys: [String: String] = {
        let groups: [(String, [String])] = [
            ("male", ["p3.58dd9da2", "p3.aca8d7af", "p3.2aac1182", "p3.9ec6316a", "p3.d9ef310a", "p3.038b3c68", "p3.d5720765", "p3.a1d6c71e", "p3.ba0b8e1e", "p3.4fa24684"]),
            ("female", ["p3.58dd9da2", "p3.48211786", "p3.dd687592", "p3.9ec6316a", "p3.29b9fd4c", "p3.a868fec0", "p3.d5720765", "p3.ae464cbd", "p3.5c24235f", "p3.f415bfd9"]),
            ("animal", ["p3.e10bd9f0", "p3.cbc14c98", "p3.400fafd1", "p3.6fb774f6", "p3.672d8437", "p3.3e1ce95e", "p3.5f913719", "p3.d53f6c6b", "p3.d848a29c", "p3.c44109bd"]),
            ("flower", ["p3.49a64713", "p3.74a86de5", "p3.e6576a6c", "p3.2d28a6e2", "p3.07d0850a", "p3.a2e7e97e", "p3.6a8f9615", "p3.57fd4835", "p3.d49062f9", "p3.be9072f7"])
        ]
        var out: [String: String] = ["ball_cue": "p3.b69e5436"]
        for (category, keys) in groups { for (i, key) in keys.enumerated() { out["\(category)_" + String(format: "%02d", i + 1)] = key } }
        out["female_11"] = "p3.9ec6316a"   // SCORE-PO-REVIEW-20261130-2358 item 8: ベリーショート (the catalog's existing text, as female_04)
        return out
    }()

    /// SCORE-PO-REVIEW-20261130-2358 item 8: labels of the added presets that have no text in the shipped catalogs (PolysciasCatalog.json
    /// stays an unchanged copy). ja / en / zh-Hans; any other language uses ja, as the catalog fallback does.
    public static let addedPresetLabels: [String: [String: String]] = [
        "male_11": ["ja": "スキンヘッド", "en": "Shaved head", "zh-Hans": "光头"],
        "male_12": ["ja": "ひとつ結び", "en": "Ponytail", "zh-Hans": "扎发"],
        "male_13": ["ja": "カーリー", "en": "Curly", "zh-Hans": "卷发"],
        "male_14": ["ja": "白髪丸眼鏡", "en": "White hair, glasses", "zh-Hans": "白发圆眼镜"],
        "female_12": ["ja": "おだんご", "en": "Bun", "zh-Hans": "丸子头"],
        "female_13": ["ja": "サイド三つ編み", "en": "Side braid", "zh-Hans": "侧麻花辫"],
        "female_14": ["ja": "銀髪ボブ眼鏡", "en": "Silver bob, glasses", "zh-Hans": "银发波波头眼镜"]
    ]

    /// The preset's label in the given language (`PLAYER_AVATAR_BY_ID_V5.get(id).label`). `language` selects the added presets' texts
    /// (without it they read in ja); every other preset reads its catalog key through `t` as before.
    public static func presetLabel(_ id: String, language: String? = nil, t: (String, [String: String]) -> String) -> String {
        if id.hasPrefix("ball_"), let n = Int(id.dropFirst(5)) { return t("p3.658e9eaa", ["p": String(n)]) }
        if let texts = addedPresetLabels[id] { return texts[language ?? "ja"] ?? texts["ja"] ?? "" }
        return presetLabelKeys[id].map { t($0, [:]) } ?? ""
    }

    /// `seedInitialPlayersV1()`: a completely new install starts with "Score 1" (main) and "Score 2" - only when the player key was never
    /// written and no other CueScore key exists besides the boot defaults (categories / seasons must be "[]"). Returns the second player's id
    /// (applyInitialSecondPlayerV1 puts it in setup slot 2 once), nil when nothing was added.
    public static let initialBootKeys: Set<String> = ["cueScore.language.v1", "cueScore.breakRuleDefault.v3", "cueScore.nineBall.settings.v1", "cueScore.tenBall.settings.v1",
                                                      "cueScore.straightPool.settings.v1", "cueScore.threeCushion.settings.v1", "rotationScoreboard.matchCategories.v1", "rotationScoreboard.matchSeasons.v1"]
    public static func seedInitialPlayersIfNew(_ store: PolysciasNativeStore, nowMillis: Double, newId: () -> String) throws -> String? {
        if try store.value(forKey: key) != nil { return nil }
        for k in try store.allKeys() where k.hasPrefix("rotationScoreboard.") || k.hasPrefix("cueScore.") {
            if !initialBootKeys.contains(k) { return nil }
            if k == "rotationScoreboard.matchCategories.v1" || k == "rotationScoreboard.matchSeasons.v1" { if try store.value(forKey: k) != "[]" { return nil } }
        }
        let players: [J] = ["Score 1", "Score 2"].enumerated().map { index, name in
            var o: [String: J] = ["id": .string(newId()), "name": .string(name), "memo": .string(""), "avatar": .object(["type": .string("default"), "id": .string(defaultAvatarId)]),
                                  "createdAt": .number(nowMillis), "updatedAt": .number(nowMillis), "lastUsed": .null]
            if index == 0 { o["isPrimary"] = .bool(true) }
            return .object(o)
        }
        try write(players, to: store)
        return str(players[1]["id"])
    }

    static func truthy(_ v: J?) -> Bool { PolysciasThreeCushion.jsTruthy(v) }
    static func str(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsString($0) } ?? "" }

    /// `normalizePlayerAvatarV2(avatar)`.
    public static func normalizeAvatar(_ avatar: J?) -> J {
        if avatar?["type"] == .string("photo"), case .string(let url)? = avatar?["dataUrl"],
           url.range(of: "^data:image/(jpeg|png|webp);base64,", options: .regularExpression) != nil {
            return .object(["type": .string("photo"), "dataUrl": .string(url)])
        }
        if case .string(let id)? = avatar?["id"], presetSources[id] != nil { return .object(["type": .string("preset"), "id": .string(id)]) }
        return .object(["type": .string("default"), "id": .string(defaultAvatarId)])
    }

    /// `playerAvatarSourceV2(playerOrAvatar)`.
    public static func avatarSource(_ playerOrAvatar: J?) -> String {
        let avatar = normalizeAvatar(truthy(playerOrAvatar?["avatar"]) ? playerOrAvatar?["avatar"] : playerOrAvatar)
        if avatar["type"] == .string("photo"), case .string(let url)? = avatar["dataUrl"] { return url }
        if case .string(let id)? = avatar["id"], let src = presetSources[id] { return src }
        return defaultAvatarSource
    }

    /// `String(value).slice(0, n)` on UTF-16 code units (a split surrogate pair is kept as JS does: a lone unit becomes U+FFFD here).
    static func sliceUTF16(_ s: String, _ n: Int) -> String {
        let units = Array(s.utf16.prefix(n))
        return String(decoding: units, as: UTF16.self)
    }

    /// `normalizePlayerRecordAvatarV4(player)`: drops race / avatarId / avatarPath / avatarType / avatarImage / photoUrl, memo to 100 units,
    /// normalized avatar, isPrimary only when exactly true.
    static func normalizeRecord(_ player: J) -> J {
        var o: [String: J] = [:]
        if case .object(let source) = player { o = source }
        for key in ["race", "avatarId", "avatarPath", "avatarType", "avatarImage", "photoUrl"] { o[key] = nil }
        o["memo"] = .string(sliceUTF16(truthy(player["memo"]) ? str(player["memo"]) : "", memoMaxUnits))
        o["avatar"] = normalizeAvatar(player["avatar"])
        if player["isPrimary"] == .bool(true) { o["isPrimary"] = .bool(true) } else { o["isPrimary"] = nil }
        return .object(o)
    }

    /// `cueScoreNormalizePlayersToDefaultAvatarV4(players)`: entries without id / name dropped, only the first main player stays main.
    public static func normalize(_ players: [J]) -> [J] {
        var primarySeen = false
        return players.filter { truthy($0) && truthy($0["id"]) && truthy($0["name"]) }.map { player in
            guard case .object(var o) = normalizeRecord(player) else { return player }
            if o["isPrimary"] == .bool(true) && !primarySeen { primarySeen = true } else { o["isPrimary"] = nil }
            return .object(o)
        }
    }

    public enum LibraryError: Error, Equatable { case notAnArray }

    /// `readPlayerLibrary()` (without the Web reader's write-back of the normalized list; the native write path always writes normalized).
    public static func read(_ store: PolysciasNativeStore) throws -> [J] {
        guard let raw = try store.value(forKey: key), !raw.isEmpty else { return [] }
        guard case .array(let items)? = try? PolysciasJSONText.decode(raw) else { throw LibraryError.notAnArray }
        return normalize(items)
    }

    public static func write(_ players: [J], to store: PolysciasNativeStore) throws {
        let data = try JSONEncoder().encode(J.array(normalize(players)))
        try store.setValue(String(decoding: data, as: UTF8.self), forKey: key)
    }

    public static func primary(_ players: [J]) -> J? { players.first { $0["isPrimary"] == .bool(true) } }

    /// `playerAvatarSourceV2(historicalPlayerProfileV1(side, players).avatar)`: the registered player by id, else by name (identity case
    /// folding), else the default avatar.
    public static func historicalAvatarSource(_ side: J?, players: [J]) -> String {
        let registeredId = (truthy(side?["registeredPlayerId"]) ? str(side?["registeredPlayerId"]) : "").trimmingCharacters(in: .whitespaces)
        let name = PolysciasJS.identityLower((truthy(side?["name"]) ? str(side?["name"]) : "").trimmingCharacters(in: .whitespaces))
        let registered: J? = !registeredId.isEmpty
            ? players.first { str($0["id"]).trimmingCharacters(in: .whitespaces) == registeredId }
            : players.first { PolysciasJS.identityLower(str($0["name"]).trimmingCharacters(in: .whitespaces)) == name }
        return registered.map { avatarSource($0["avatar"]) } ?? defaultAvatarSource
    }

    /// `setExclusivePrimaryPlayerV1(players, playerId, enabled)`.
    public static func setExclusivePrimary(_ players: [J], id: String, enabled: Bool) -> [J] {
        players.map { player in
            guard case .object(var o) = player else { return player }
            if enabled {
                if player["id"] == .string(id) { o["isPrimary"] = .bool(true) } else { o["isPrimary"] = nil }
            } else if player["id"] == .string(id) {
                o["isPrimary"] = nil
            }
            return .object(o)
        }
    }

    // MARK: Editor

    public struct Draft: Equatable {
        public var name: String
        public var memo: String
        public var avatar: J
        public var isPrimary: Bool
        public init(name: String, memo: String, avatar: J, isPrimary: Bool) { self.name = name; self.memo = memo; self.avatar = avatar; self.isPrimary = isPrimary }
    }

    public enum EditorCheck: Equatable {
        case ok(Draft)
        /// showToast(title, message) keys: p3.90bcbaef + p3.a5210d6d (too long), p3.90bcbaef + p3.858b56ec (empty), p3.9dd0237a + p3.b0707a0e (duplicate).
        case refused(titleKey: String, messageKey: String, trimmedName: String?)
    }

    /// The checks of `savePlayerEditor()` before anything is written.
    public static func check(rawName: String, memo: String, avatar: J, isPrimary: Bool, players: [J], editingId: String?) -> EditorCheck {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = String(String.UnicodeScalarView(trimmed.unicodeScalars.prefix(nameMaxLength)))   // limitPlayerName: Array.from(...).slice(0, 20)
        if trimmed.unicodeScalars.count > nameMaxLength { return .refused(titleKey: "p3.90bcbaef", messageKey: "p3.a5210d6d", trimmedName: name) }
        if name.isEmpty { return .refused(titleKey: "p3.90bcbaef", messageKey: "p3.858b56ec", trimmedName: nil) }
        let lower = PolysciasJS.identityLower(name)
        if players.contains(where: { PolysciasJS.identityLower(str($0["name"])) == lower && $0["id"] != editingId.map { J.string($0) } }) {
            return .refused(titleKey: "p3.9dd0237a", messageKey: "p3.b0707a0e", trimmedName: nil)
        }
        let memoText = sliceUTF16(memo.trimmingCharacters(in: .whitespacesAndNewlines), memoMaxUnits)
        return .ok(Draft(name: name, memo: memoText, avatar: normalizeAvatar(avatar), isPrimary: isPrimary))
    }

    /// The write part of `savePlayerEditor()` (after the add confirmation): returns the new list and the saved id.
    public static func apply(_ draft: Draft, to players: [J], editingId: String?, nowMillis: Double, newId: () -> String) -> (players: [J], savedId: String) {
        var list = players
        var savedId = editingId ?? ""
        if let editingId, let index = list.firstIndex(where: { $0["id"] == .string(editingId) }), case .object(var o) = list[index] {
            o["race"] = nil
            o["name"] = .string(draft.name); o["memo"] = .string(draft.memo); o["avatar"] = draft.avatar; o["updatedAt"] = .number(nowMillis)
            list[index] = .object(o)
        } else if editingId == nil {
            let id = newId()
            list.append(.object(["id": .string(id), "name": .string(draft.name), "memo": .string(draft.memo), "avatar": draft.avatar,
                                 "createdAt": .number(nowMillis), "updatedAt": .number(nowMillis), "lastUsed": .null]))
            savedId = id
        }
        return (setExclusivePrimary(list, id: savedId, enabled: draft.isPrimary), savedId)
    }

    // MARK: Delete

    public enum DeleteOutcome: Equatable {
        case deleted(backupKey: String)
        /// The player is in the saved in-progress match (p3.f9cddea0 / p3.c45de2f4).
        case blockedInProgress
        case notFound
    }

    /// `deletePlayerByIdV1(id, {confirmed:true})`: refused for a participant of the in-progress match (live or saved); otherwise a destructive
    /// backup of that player only is written first (`rotationScoreboard.beforeDelete.<ms>`), then the library without the player. Match records
    /// are not touched.
    public static func delete(id: String, store: PolysciasNativeStore, inProgressState: [String: J]?, nowMillis: Double, nowISO: String) throws -> DeleteOutcome {
        let players = try read(store)
        guard let player = players.first(where: { str($0["id"]) == id }) else { return .notFound }
        if let state = inProgressState, [1, 2].contains(where: { str(state["selectedRegisteredPlayer"]?[String($0)]) == id && !str(state["selectedRegisteredPlayer"]?[String($0)]).isEmpty }) {
            return .blockedInProgress
        }
        let categories = jsonArray(try store.value(forKey: "rotationScoreboard.matchCategories.v1"))
        let seasons = jsonArray(try store.value(forKey: "rotationScoreboard.matchSeasons.v1"))
        let snapshot: J = .object([
            "schemaVersion": .string("1.0-RC59"), "reason": .string("delete-player"), "createdAt": .string(nowISO),
            "players": .array([player]), "matchRecords": .array([]), "matchCategories": .array(categories), "matchSeasons": .array(seasons),
            "deletedPlayerId": .string(id), "deletedPlayerName": player["name"] ?? .null, "backupScope": .string("deleted-player-only")
        ])
        let backupKey = "\(try store.beforeDeletePrefix()).\(PolysciasInProgressSnapshot.jsNumberToString(nowMillis))"
        try store.setValue(String(decoding: try JSONEncoder().encode(snapshot), as: UTF8.self), forKey: backupKey)
        try write(players.filter { str($0["id"]) != id }, to: store)
        return .deleted(backupKey: backupKey)
    }

    static func jsonArray(_ raw: String?) -> [J] {
        guard let raw, case .array(let a)? = try? PolysciasJSONText.decode(raw.isEmpty ? "[]" : raw) else { return [] }
        return a
    }
}

/// `window.cueDate(date, pattern)` (i18n-v1.js formatDatePattern): local-time components, ja / en / zh-Hans tables.
public enum PolysciasDateFormat {
    static let patterns: [String: [String: String]] = [
        "ja": ["md": "M/D", "mmdd": "MM/DD", "ymd": "YYYY/MM/DD", "ymd-short": "YYYY/M/D", "ymd-hm": "YYYY/MM/DD HH:mm", "ymd-w": "YYYY/MM/DD（W）",
               "ymd-w-hm": "YYYY/MM/DD（W）HH:mm", "ymd-w-sp-hm": "YYYY/MM/DD（W） HH:mm", "md-w-sp-hm": "M/D（W） HH:mm", "hm": "HH:mm", "h-mm": "H:mm"],
        "en": ["md": "M/D", "mmdd": "MM/DD", "ymd": "MMM D, YYYY", "ymd-short": "MMM D, YYYY", "ymd-hm": "MMM D, YYYY HH:mm", "ymd-w": "W, MMM D, YYYY",
               "ymd-w-hm": "W, MMM D, YYYY HH:mm", "ymd-w-sp-hm": "W, MMM D, YYYY HH:mm", "md-w-sp-hm": "W, MMM D HH:mm", "hm": "HH:mm", "h-mm": "H:mm"],
        "zh-Hans": ["md": "M月D日", "mmdd": "MM/DD", "ymd": "YYYY年M月D日", "ymd-short": "YYYY年M月D日", "ymd-hm": "YYYY年M月D日 HH:mm", "ymd-w": "YYYY年M月D日 周W",
                    "ymd-w-hm": "YYYY年M月D日 周W HH:mm", "ymd-w-sp-hm": "YYYY年M月D日 周W HH:mm", "md-w-sp-hm": "M月D日 周W HH:mm", "hm": "HH:mm", "h-mm": "H:mm"]
    ]
    static let weekdays: [String: [String]] = ["ja": ["日", "月", "火", "水", "木", "金", "土"], "en": ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"],
                                               "zh-Hans": ["日", "一", "二", "三", "四", "五", "六"]]
    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    public static func format(_ date: Date, _ pattern: String, language: String, timeZone: TimeZone = .current) -> String {
        let table = patterns[language] ?? patterns["ja"]!
        guard let template = table[pattern] else { return "" }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .weekday], from: date)
        let wd = (weekdays[language] ?? weekdays["ja"]!)[(c.weekday ?? 1) - 1]
        func two(_ n: Int) -> String { String(format: "%02d", n) }
        var out = "", i = template.startIndex
        let tokens = ["YYYY", "MMM", "MM", "DD", "HH", "mm", "M", "D", "H", "W"]
        while i < template.endIndex {
            if let token = tokens.first(where: { template[i...].hasPrefix($0) }) {
                switch token {
                case "YYYY": out += String(c.year ?? 0)
                case "MMM": out += months[(c.month ?? 1) - 1]
                case "MM": out += two(c.month ?? 1)
                case "DD": out += two(c.day ?? 1)
                case "HH": out += two(c.hour ?? 0)
                case "mm": out += two(c.minute ?? 0)
                case "M": out += String(c.month ?? 1)
                case "D": out += String(c.day ?? 1)
                case "H": out += String(c.hour ?? 0)
                default: out += wd
                }
                i = template.index(i, offsetBy: token.count)
            } else { out.append(template[i]); i = template.index(after: i) }
        }
        return out
    }

    /// `formatRecordListDate(value)`: "--/--/--" for an invalid date (`new Date(undefined)`); `new Date(null)` is the epoch.
    public static func recordListDate(_ value: PolysciasJSONValue?, language: String, timeZone: TimeZone = .current) -> String {
        guard let value else { return "--/--/--" }
        let scalar: PolysciasJSScalar
        switch value {
        case .null: scalar = .null
        case .bool(let b): scalar = .bool(b)
        case .number(let n): scalar = .number(n)
        case .string(let t): scalar = .string(t)
        case .array, .object: return "--/--/--"
        }
        guard let ms = PolysciasJS.dateTime(scalar) else { return "--/--/--" }
        return format(Date(timeIntervalSince1970: ms / 1000), "ymd-w-hm", language: language, timeZone: timeZone)
    }
}

/// The History / Players list rows the screens read (CueScoreBridgeViewController `summary(record, withDate)`), built from the stored records.
public enum PolysciasRecordSummaries {
    /// `scalar(value)`: undefined and objects / arrays become null.
    public static func scalar(_ value: PolysciasJSONValue?) -> PolysciasJSScalar? {
        switch value {
        case nil: return .null
        case .null?: return .null
        case .bool(let b)?: return .bool(b)
        case .number(let n)?: return .number(n)
        case .string(let t)?: return .string(t)
        case .array?, .object?: return .null
        }
    }

    public static func summary(_ record: PolysciasJSONValue, withDate: Bool, language: String, timeZone: TimeZone = .current) -> PolysciasRecordSummary {
        func side(_ data: PolysciasJSONValue?) -> PolysciasRecordSide {
            PolysciasRecordSide(name: scalar(data?["name"]), score: scalar(data?["score"]), goal: scalar(data?["goal"]), registeredPlayerId: scalar(data?["registeredPlayerId"]))
        }
        var summary = PolysciasRecordSummary(id: scalar(record["id"]), matchId: scalar(record["matchId"]), gameType: scalar(record["gameType"]),
                                             disciplineId: scalar(record["disciplineId"]), ruleId: scalar(record["rulesEngine"]?["ruleId"]),
                                             endedAt: scalar(record["endedAt"]), playedAt: scalar(record["playedAt"]), startedAt: scalar(record["startedAt"]),
                                             createdAt: scalar(record["createdAt"]), winner: scalar(record["winner"]), inProgress: scalar(record["inProgress"]),
                                             status: scalar(record["status"]), completed: scalar(record["completed"]))
        summary.players = ["1": side(record["players"]?["1"]), "2": side(record["players"]?["2"])]
        if withDate {
            let value: PolysciasJSONValue? = PolysciasThreeCushion.jsTruthy(record["endedAt"]) ? record["endedAt"] : record["playedAt"]
            summary.dateLabel = PolysciasDateFormat.recordListDate(value, language: language, timeZone: timeZone)
        }
        return summary
    }
}
