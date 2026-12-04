import XCTest
@testable import PolysciasCore

// Gate3 G3C (2026-11-26): language resolution and the switch guard against the public i18n-v1.js loaded as its UMD module
// (tests/fixtures/polyscias-swiftui/language-oracle.json: 184 resolve cases, 200 change cases).

final class PolysciasLanguageParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    func testLanguageRulesMatchThePublicModule() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("language-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        func str(_ v: J?) -> String? { if case .string(let s)? = v { return s }; return nil }
        func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
        var mismatches: [String] = []
        for c in arr(oracle["resolveCases"]) {
            let langs = arr(c["languages"]).compactMap { str($0) }
            let native = PolysciasLanguage.resolve(stored: str(c["stored"]), deviceLanguages: langs)
            if native != str(c["language"]) { mismatches.append("resolve \(String(describing: str(c["stored"]))) \(langs): web=\(String(describing: str(c["language"]))) swift=\(native)") }
        }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-lang-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        for (index, c) in arr(oracle["changeCases"]).enumerated() {
            let store = PolysciasNativeStore(root: root.appendingPathComponent("\(index)"))
            if let s = str(c["stored"]) { try store.setValue(s, forKey: PolysciasLanguage.storageKey) }
            let seq = arr(c["guards"]).compactMap { str($0) }
            var i = 0
            let result = PolysciasLanguage.requestChange(str(c["preference"]) ?? "", store: store) {
                let g = seq[min(i, seq.count - 1)]; i += 1
                return g == "A" ? .activeMatch : g == "B" ? .savedInterruptedMatch : .none
            }
            let code: String
            switch result {
            case .changed: code = "ok|changed"
            case .unchanged: code = "ok|unchanged"
            case .blocked(.blockedActiveMatch): code = "BLOCKED_ACTIVE_MATCH"
            case .blocked(.blockedSavedInterruptedMatch): code = "BLOCKED_SAVED_INTERRUPTED_MATCH"
            case .blocked(.allowed): code = "?"
            case .writeFailed: code = "WRITE_FAILED"
            case .invalidPreference: code = "INVALID_PREFERENCE"
            }
            let r = c["result"] ?? .null
            let web = r["ok"] == .bool(true) ? (r["changed"] == .bool(true) ? "ok|changed" : "ok|unchanged") : (str(r["code"]) ?? "?")
            let after = (try? store.value(forKey: PolysciasLanguage.storageKey)) ?? nil
            if web != code || after != str(c["after"]) {
                mismatches.append("change \(String(describing: str(c["stored"]))) -> \(str(c["preference"]) ?? "") \(seq): web=\(web)/\(String(describing: str(c["after"]))) swift=\(code)/\(String(describing: after))")
            }
        }
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches:\n" + mismatches.prefix(30).joined(separator: "\n"))
        print("language parity: \(arr(oracle["resolveCases"]).count) resolve + \(arr(oracle["changeCases"]).count) change cases, \(mismatches.count) mismatches")
    }
}
