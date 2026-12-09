import Foundation

/// Read-only Swift port of the acceptance rule that the shipped CueScore v1.4 Build 99 Web engine applies to its single
/// in-progress save (`cueScore.inProgressMatch.v1`): `readInProgressMatchV1()` / `peekInProgressMatchV1()` in index.html.
///
/// - One in-progress save only: the key holds at most one match; this type classifies that one value.
/// - Pure and side-effect free. The Web reader *removes* a value it rejects; this port never removes, writes or migrates
///   anything (the Web engine stays the only owner of the save). The fixture records the Web removal for transparency.
/// - Parity with the shipped JavaScript is proven by `PolysciasInProgressSnapshotParityTests`, whose fixture is generated
///   from the real functions by `scripts/generate-polyscias-inprogress-parity.mjs`.
public enum PolysciasInProgressSnapshot {
    public enum Verdict: String, Codable, Equatable {
        /// `!raw`: no value (nil or the empty string). The Web reader returns null without removing anything.
        case empty
        /// The Web reader would return the payload (a resumable suspended match).
        case accepted
        /// The Web reader would return null (and, unlike this port, remove the value).
        case rejected
    }

    public struct Result: Equatable {
        public let verdict: Verdict
        /// `state.activeGameTypeV1` of an accepted value.
        public let discipline: String?
        /// `String(state.currentGameSessionIdV104)` of an accepted value when it is a string or a number.
        public let sessionId: String?
        /// `payload.savedAt` when it is a string (shown by the Home resume card; never replaced by the current time).
        public let savedAt: String?
    }

    /// `IN_PROGRESS_MATCH_SCHEMA_V1`.
    public static let schemaVersion: Double = 1
    /// ROTATION / NINE_BALL / TEN_BALL / STRAIGHT_POOL / JPA9 / THREE_CUSHION game types of index.html.
    public static let disciplines: [String] = ["rotation", "eightBall", "nineBall", "tenBall", "straightPool", "jpa9Ball", "threeCushion"]

    public static func classify(raw: String?) -> Result {
        guard let raw, !raw.isEmpty else { return Result(verdict: .empty, discipline: nil, sessionId: nil, savedAt: nil) }
        let rejected = Result(verdict: .rejected, discipline: nil, sessionId: nil, savedAt: nil)
        guard let data = PolysciasJSONText.sanitizedLoneSurrogates(raw).data(using: .utf8),
              let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return rejected }
        // `payload?.state` / `payload?.schemaVersion`: only an object has these properties.
        guard let payload = parsed as? [String: Any] else { return rejected }
        guard jsNumber(payload["schemaVersion"]) == schemaVersion else { return rejected }
        // `!state || typeof state !== "object"`: a non-null object or array; an array has no named properties.
        guard let state = payload["state"] as? [String: Any] else { return rejected }
        guard jsTruthy(state["currentGameSessionIdV104"]) else { return rejected }
        if jsTruthy(state["gameEnded"]) || jsTruthy(state["currentGameRecordSaved"]) { return rejected }
        // `[...].includes(state.activeGameTypeV1)`: strict equality with one of the six strings.
        guard let discipline = state["activeGameTypeV1"] as? String, disciplines.contains(discipline),
              !(state["activeGameTypeV1"] is NSNumber) else { return rejected }
        return Result(verdict: .accepted, discipline: discipline, sessionId: jsStringOfScalar(state["currentGameSessionIdV104"]),
                      savedAt: payload["savedAt"] as? String)
    }

    // MARK: JavaScript value rules for JSON values (JSONSerialization: NSNumber, NSString, NSArray, NSDictionary, NSNull)

    static func isBool(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }

    /// ECMAScript `ToBoolean` of a parsed JSON value (missing = undefined).
    static func jsTruthy(_ value: Any?) -> Bool {
        guard let value, !(value is NSNull) else { return false }
        if let number = value as? NSNumber {
            if isBool(number) { return number.boolValue }
            let double = number.doubleValue
            return !(double == 0 || double.isNaN)
        }
        if let string = value as? String { return !string.isEmpty }
        return true // objects and arrays (also empty ones)
    }

    /// ECMAScript `Number(value)` of a parsed JSON value (missing = undefined = NaN).
    static func jsNumber(_ value: Any?) -> Double {
        guard let value else { return .nan }
        if value is NSNull { return 0 }
        if let number = value as? NSNumber { return isBool(number) ? (number.boolValue ? 1 : 0) : number.doubleValue }
        if let string = value as? String { return stringToNumber(string) }
        if let array = value as? [Any] {
            // Number([x]) = Number(String([x])); String of an array joins its elements with "," (null / undefined -> "").
            if array.isEmpty { return 0 }
            if array.count == 1 {
                let element = array[0]
                if element is NSNull { return 0 }
                if let number = element as? NSNumber, !isBool(number) { return number.doubleValue }
                if let number = element as? NSNumber, isBool(number) { return .nan } // "true" / "false"
                if let string = element as? String { return stringToNumber(string) }
                if let nested = element as? [Any] { return jsNumber(nested) }
                return .nan
            }
            return .nan // "a,b" is never a number
        }
        return .nan // "[object Object]"
    }

    /// ECMAScript `StringToNumber`: trimmed; empty -> 0; decimal, Infinity, 0x / 0o / 0b integers; otherwise NaN.
    static func stringToNumber(_ string: String) -> Double {
        let trimmed = string.trimmingCharacters(in: CharacterSet(charactersIn: " \t\n\r\u{0B}\u{0C}\u{A0}\u{FEFF}\u{2028}\u{2029}").union(.whitespaces))
        if trimmed.isEmpty { return 0 }
        let lower = trimmed.lowercased()
        for (prefix, radix) in [("0x", 16), ("0o", 8), ("0b", 2)] where lower.hasPrefix(prefix) {
            let digits = String(trimmed.dropFirst(2))
            guard !digits.isEmpty, let value = UInt64(digits, radix: radix) else { return .nan }
            return Double(value)
        }
        if trimmed == "Infinity" || trimmed == "+Infinity" { return .infinity }
        if trimmed == "-Infinity" { return -.infinity }
        // Decimal literal: digits with optional sign, point and exponent (no "inf"/"nan" words, no hex floats).
        let allowed = CharacterSet(charactersIn: "0123456789+-.eE")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }), trimmed.contains(where: { $0.isNumber }) else { return .nan }
        guard let value = Double(trimmed) else { return .nan }
        return value
    }

    /// `String(value)` for the scalar session IDs CueScore writes (strings; numbers from older data). Others -> nil.
    static func jsStringOfScalar(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let number = value as? NSNumber, !isBool(number) { return jsNumberToString(number.doubleValue) }
        return nil
    }

    /// ECMAScript `Number::toString(10)` for every finite or non-finite double, without integer conversion (no trap for
    /// values beyond Int64, such as 1e20). The shortest round-trip digits come from Swift's `description` (shortest
    /// representation); they are laid out with the ECMAScript rules: up to 21 integer digits without an exponent,
    /// "0.000001"-style down to 1e-6, exponent form ("1e+21", "1.5e-7") otherwise.
    static func jsNumberToString(_ value: Double) -> String {
        if value.isNaN { return "NaN" }
        if value.isInfinite { return value > 0 ? "Infinity" : "-Infinity" }
        if value == 0 { return "0" } // also -0
        let sign = value < 0 ? "-" : ""
        var mantissa = abs(value).description // e.g. "7.0", "0.1", "1e+20", "1.2345678901234568e+22", "5e-324"
        var exponent = 0
        if let e = mantissa.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            exponent = Int(mantissa[mantissa.index(after: e)...]) ?? 0
            mantissa = String(mantissa[..<e])
        }
        let parts = mantissa.split(separator: ".", omittingEmptySubsequences: false)
        let integerPart = String(parts[0])
        let fractionPart = parts.count > 1 ? String(parts[1]) : ""
        var digits = integerPart + fractionPart
        var point = integerPart.count + exponent // value = 0.digits x 10^point
        while digits.hasPrefix("0") && digits.count > 1 { digits.removeFirst(); point -= 1 }
        while digits.hasSuffix("0") && digits.count > 1 { digits.removeLast() }
        let k = digits.count, n = point
        if k <= n && n <= 21 { return sign + digits + String(repeating: "0", count: n - k) }
        if 0 < n && n <= 21 { return sign + String(digits.prefix(n)) + "." + String(digits.dropFirst(n)) }
        if -6 < n && n <= 0 { return sign + "0." + String(repeating: "0", count: -n) + digits }
        let e = n - 1
        let exponentText = (e < 0 ? "-" : "+") + String(abs(e))
        if k == 1 { return sign + digits + "e" + exponentText }
        return sign + String(digits.prefix(1)) + "." + String(digits.dropFirst(1)) + "e" + exponentText
    }
}
