import Foundation

// Polyscias full-native Gate3 G3C (2026-11-26): the language rules of the public i18n-v1.js (resolve / resolveDeviceLanguage / classifyTag /
// readPreference / evaluateGuard / requestLanguageChange) and index.html languageSwitchStateV1 (S-A live recording, S-B saved interrupted match,
// S-C none; LANGUAGE_SWITCH_ALLOWS_SAVED_INTERRUPTED_V1 = false). Only "cueScore.language.v1" is written.

public enum PolysciasLanguage {
    public static let storageKey = "cueScore.language.v1", fallback = "ja"
    public static let supported = ["ja", "en", "zh-Hans"], preferences = ["auto", "ja", "en", "zh-Hans"]
    public static let names = ["ja": "日本語", "en": "English", "zh-Hans": "简体中文"]

    static func normalizeTag(_ tag: String) -> String { PolysciasJS.trim(tag).replacingOccurrences(of: "_", with: "-").lowercased() }
    enum Kind { case ja, en, hans, hant, other }
    static func classify(_ tag: String) -> Kind {
        let normalized = normalizeTag(tag)
        guard !normalized.isEmpty else { return .other }
        let parts = normalized.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        switch parts[0] {
        case "ja": return .ja
        case "en": return .en
        case "zh": break
        default: return .other
        }
        let rest = parts.dropFirst()
        if let script = rest.first(where: { $0 == "hans" || $0 == "hant" }) { return script == "hans" ? .hans : .hant }
        let region = rest.first { $0.range(of: "^[a-z]{2}$", options: .regularExpression) != nil || $0.range(of: "^[0-9]{3}$", options: .regularExpression) != nil }
        if region == "tw" || region == "hk" || region == "mo" { return .hant }
        return .hans
    }

    /// `resolveDeviceLanguage(languages)`.
    public static func deviceLanguage(_ languages: [String]) -> String {
        let list = languages.map(normalizeTag).filter { !$0.isEmpty }
        guard let first = list.first else { return fallback }
        if classify(first) == .hant { return fallback }
        var traditionalSeen = false
        for tag in list {
            switch classify(tag) {
            case .ja: return "ja"
            case .en: return "en"
            case .hans: if !traditionalSeen { return "zh-Hans" }
            case .hant: traditionalSeen = true
            case .other: break
            }
        }
        return fallback
    }

    /// `readPreference(storage)`: a stored value that is not one of the four preferences is "auto".
    public static func preference(_ stored: String?) -> String { stored.map { preferences.contains($0) ? $0 : "auto" } ?? "auto" }

    /// `resolve({storage, languages})`.
    public static func resolve(stored: String?, deviceLanguages: [String]) -> String {
        let pref = preference(stored)
        return pref != "auto" ? pref : deviceLanguage(deviceLanguages)
    }

    public enum GuardState: Equatable { case activeMatch, savedInterruptedMatch, none }
    public enum Verdict: Equatable { case allowed, blockedActiveMatch, blockedSavedInterruptedMatch }
    /// `evaluateGuard(CueScoreLanguageGuardV1)` with LANGUAGE_SWITCH_ALLOWS_SAVED_INTERRUPTED_V1 = false.
    public static func evaluate(_ state: GuardState) -> Verdict {
        switch state {
        case .activeMatch: return .blockedActiveMatch
        case .savedInterruptedMatch: return .blockedSavedInterruptedMatch
        case .none: return .allowed
        }
    }
    public static func messageKey(_ verdict: Verdict) -> String? {
        switch verdict {
        case .allowed: return nil
        case .blockedActiveMatch: return "settings.language.blocked.recording"
        case .blockedSavedInterruptedMatch: return "settings.language.blocked.interrupted"
        }
    }

    public enum ChangeResult: Equatable { case changed, unchanged, blocked(Verdict), writeFailed, invalidPreference }
    /// `requestLanguageChange(preference, {guard, storage, reload})`: guard before and after the write; the key is rolled back if the second check
    /// blocks or the write cannot be read back.
    public static func requestChange(_ preferenceValue: String, store: PolysciasNativeStore, guardState: () -> GuardState) -> ChangeResult {
        guard preferences.contains(preferenceValue) else { return .invalidPreference }
        let first = evaluate(guardState())
        guard first == .allowed else { return .blocked(first) }
        let raw: String?
        do { raw = try store.value(forKey: storageKey) } catch { return .writeFailed }
        let previous = preference(raw), hadValue = raw != nil
        if previous == preferenceValue && (preferenceValue == "auto" || hadValue) { return .unchanged }
        func restore() { if hadValue { try? store.setValue(previous, forKey: storageKey) } else { try? store.removeValue(forKey: storageKey) } }   // JS writes readPreference (normalized)
        do { try store.setValue(preferenceValue, forKey: storageKey) } catch { return .writeFailed }
        guard ((try? store.value(forKey: storageKey)) ?? nil) == preferenceValue else { restore(); return .writeFailed }
        let second = evaluate(guardState())
        guard second == .allowed else { restore(); return .blocked(second) }
        return .changed
    }
}
