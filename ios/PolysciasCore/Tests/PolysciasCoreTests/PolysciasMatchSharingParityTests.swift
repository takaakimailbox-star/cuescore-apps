import XCTest
@testable import PolysciasCore

// Gate3 resume (2026-11-27): CueScore Match Sharing v1 against the public e755 modules (tests/fixtures/polyscias-swiftui/sharing-oracle.json,
// scripts/generate-polyscias-sharing-oracle.cjs): logical match, canonical compact JSON, decoding of the public payloads, the QR matrix of the
// public payloads (qrcodegen), bad packets through the receiver, the import transaction, player drafts and the shared-id persistence.
// Native payloads (zlib) are written to $POLYSCIAS_SHARING_NATIVE_OUT (or the temporary directory) for the public decoder to read back.

final class PolysciasMatchSharingParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    typealias S = PolysciasMatchSharing
    func arr(_ v: J?) -> [J] { if case .array(let a)? = v { return a }; return [] }
    func str(_ v: J?) -> String? { if case .string(let s)? = v { return s }; return nil }
    func code(_ body: () throws -> Void) -> String? { do { try body(); return nil } catch let e as S.Failure { return e.code } catch { return "\(error)" } }

    func testMatchSharingMatchesThePublicModules() throws {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("sharing-oracle.json"), encoding: .utf8)
        let oracle = try PolysciasJSONText.decode(text)
        var mismatches: [String] = [], checks = 0
        func check(_ ok: Bool, _ what: @autoclosure () -> String) { checks += 1; if !ok { mismatches.append(what()) } }
        var nativePayloads: [J] = []

        for c in arr(oracle["recordCases"]) {
            let name = str(c["name"]) ?? "?"
            let record = c["record"]!, sharedId = str(c["sharedMatchId"])!
            var logical: J?
            let buildCode = code { logical = try S.buildSharedMatchV1(record, sharedMatchId: sharedId) }
            check(buildCode == str(c["buildError"]), "\(name) build: web=\(str(c["buildError"]) ?? "ok") swift=\(buildCode ?? "ok")")
            let senderCode = code { try S.assertSenderEligible(record) }
            let webSender: String? = c["senderEligible"] == .bool(true) ? nil : str(c["senderEligible"])
            check(senderCode == webSender, "\(name) sender eligibility: web=\(webSender ?? "ok") swift=\(senderCode ?? "ok")")
            guard let logical, let webLogical = c["logical"] else { continue }
            check(S.stableStringify(logical) == S.stableStringify(webLogical), "\(name) logical differs")
            let compact = try S.compactSharedMatchV1(logical)
            check(S.stableStringify(compact) == str(c["compact"]), "\(name) compact differs:\nweb=\(str(c["compact"])!.prefix(300))\nswift=\(S.stableStringify(compact).prefix(300))")
            if let payload = str(c["payload"]) {
                let decodeCode = code {
                    let decoded = try S.decodeSharedMatchV1(payload)
                    check(S.stableStringify(decoded) == S.stableStringify(c["decoded"]!), "\(name) decode of the public payload differs")
                }
                check(decodeCode == nil, "\(name) decode of the public payload failed: \(decodeCode ?? "")")
                if let q = c["qr"] {
                    let qrCode = code {
                        let qr = try S.createQr(payload)
                        let rows: [String] = (0..<qr.size).map { y in (0..<qr.size).map { x -> String in qr.module(x, y) ? "1" : "0" }.joined() }
                        var webVersion = -1.0
                        if case .number(let d)? = q["version"] { webVersion = d }
                        check(Double(qr.version) == webVersion, "\(name) QR version")
                        check(rows == arr(q["rows"]).compactMap(str), "\(name) QR matrix differs (mask web=\(String(describing: q["mask"])) swift=\(qr.mask))")
                    }
                    check(qrCode == nil, "\(name) QR failed: \(qrCode ?? "")")
                }
            }
            // native encode (zlib): decodes back natively; the public decoder reads it in scripts/verify-polyscias-sharing-native-payloads.cjs
            var native: String?
            let encodeCode = code { native = try S.encodeSharedMatchV1(logical) }
            if let webError = str(c["encodeError"]) { check(encodeCode == webError, "\(name) encode: web=\(webError) swift=\(encodeCode ?? "ok")") }
            else { check(encodeCode == nil, "\(name) native encode failed: \(encodeCode ?? "")") }
            if let native {
                let back = try S.decodeSharedMatchV1(native)
                check(S.stableStringify(back) == S.stableStringify(logical), "\(name) native round trip differs")
                nativePayloads.append(.object(["name": .string(name), "payload": .string(native), "logical": logical]))
            }
        }

        for c in arr(oracle["badCases"]) {
            let name = str(c["name"]) ?? "?"
            var logical: J?
            let got = code { logical = try S.decodeScannedPayload(str(c["payload"]), records: arr(c["records"]), demoMode: false) }
            if c["ok"] == .bool(true) {
                check(got == nil, "bad \(name): web=ok swift=\(got ?? "")")
                if let logical { check(S.stableStringify(logical) == S.stableStringify(c["logical"]!), "bad \(name): logical differs") }
            } else { check(got == str(c["error"]), "bad \(name): web=\(str(c["error"]) ?? "") swift=\(got ?? "ok")") }
        }
        check(code { _ = try S.decodeScannedPayload("CSM1:", records: [], demoMode: true) } == "DEMO_RECEIVER_REJECTED", "demo receiver")

        for c in arr(oracle["importCases"]) {
            let name = str(c["name"]) ?? "?"
            var players = arr(c["players"]), matches = arr(c["matches"])
            var plan: [Int: S.Mapping] = [:]
            for side in [1, 2] {
                let m = c["plan"]?["bySide"]?[String(side)]
                if m?["kind"] == .string("existing") { plan[side] = .existing(playerId: str(m?["playerId"]) ?? "") }
                else { plan[side] = .new(pendingKey: str(m?["pendingKey"]) ?? "", draft: m?["draft"] ?? .null) }
            }
            var pid = 0
            var snapshot: ([J], [J])?
            var result: S.ImportResult?
            let got = code {
                result = try S.importSharedMatch(logical: c["logical"]!, plan: plan, demoMode: false, readPlayers: { players }, readMatches: { matches },
                                                 perform: { snapshot = (players, matches); players = $0; matches = $1 },
                                                 restore: { if let s = snapshot { players = s.0; matches = s.1 }; return true },
                                                 playerIdFactory: { pid += 1; return "pnew-\(pid)" }, matchIdFactory: { "m-imported-1" }, now: 1_795_000_000_000,
                                                 appVersion: "1.4", recordSchemaVersion: 4, eventSchemaVersion: 5, analysisSchemaVersion: 2)
            }
            check(got == str(c["error"]), "import \(name): web=\(str(c["error"]) ?? "ok") swift=\(got ?? "ok")")
            if let result, let web = c["result"] {
                check(result.importedLocalMatchId == str(web["importedLocalMatchId"]) && result.sharedMatchId == str(web["sharedMatchId"])
                      && result.createdPlayerIds == arr(web["createdPlayerIds"]).compactMap(str), "import \(name): result differs")
                check(S.stableStringify(.array(players)) == S.stableStringify(c["afterPlayers"]!), "import \(name): players after import differ")
                check(S.stableStringify(.array(matches)) == S.stableStringify(c["afterMatches"]!), "import \(name): matches after import differ\nweb=\(S.stableStringify(arr(c["afterMatches"]).last!).prefix(600))\nswift=\(S.stableStringify(matches.last!).prefix(600))")
            }
            if got != nil { check(S.stableStringify(.array(matches)) == S.stableStringify(c["matches"]!), "import \(name): store changed on failure") }
        }

        for c in arr(oracle["draftCases"]) {
            let editing = str(c["editing"])
            var made: (name: String, memo: String, avatar: J)?
            let got = code { made = try S.validatePlayerDraft(c["input"], existing: arr(c["existing"]), editingId: editing) }
            check(got == str(c["error"]), "draft \(S.stableStringify(c["input"]!)): web=\(str(c["error"]) ?? "ok") swift=\(got ?? "ok")")
            if let made, let ok = c["ok"] {
                check(made.name == str(ok["name"]) && made.memo == str(ok["memo"]) && S.stableStringify(made.avatar) == S.stableStringify(ok["avatar"]!), "draft value \(made)")
            }
        }

        for c in arr(oracle["persistCases"]) {
            let name = str(c["name"]) ?? "?", matchId = str(c["matchId"])!
            var stored = arr(c["records"])
            var prepared: String?, persisted: String?
            let got = code {
                prepared = try S.prepareSharedMatchId(matchId: matchId, records: stored, demoMode: false, uuid: { str(c["prepared"]) ?? "00000000-0000-4000-8000-000000000000" })
                persisted = try S.persistSharedMatchId(matchId: matchId, sharedMatchId: prepared!, demoMode: false, read: { stored }, replace: { stored = $0 })
            }
            check(got == str(c["error"]), "persist \(name): web=\(str(c["error"]) ?? "ok") swift=\(got ?? "ok")")
            if got == nil {
                check(prepared == str(c["prepared"]) && persisted == str(c["persisted"]), "persist \(name): ids")
                check(S.stableStringify(.array(stored)) == S.stableStringify(c["after"]!), "persist \(name): records after")
            }
        }

        let out = ProcessInfo.processInfo.environment["POLYSCIAS_SHARING_NATIVE_OUT"] ?? (NSTemporaryDirectory() + "polyscias-native-sharing-payloads.json")
        try S.stableStringify(.array(nativePayloads)).write(toFile: out, atomically: true, encoding: .utf8)
        print("match sharing parity: \(checks) checks, \(mismatches.count) mismatches; native payloads -> \(out)")
        XCTAssertTrue(mismatches.isEmpty, "\(mismatches.count) mismatches / \(checks) checks:\n" + mismatches.prefix(25).joined(separator: "\n"))
    }
}
