import XCTest
@testable import PolysciasCore

// Gate3 G3A (2026-11-26): the native player library / editor / delete and the record list date labels against the public Build99 e755
// functions run in an isolated headless browser (tests/fixtures/polyscias-swiftui/player-library-oracle.json).

final class PolysciasPlayerLibraryParityTests: XCTestCase {
    typealias J = PolysciasJSONValue
    struct Fixture: Decodable {
        struct Step: Decodable {
            struct Input: Decodable { let name: String; let memo: String; let primary: Bool; let avatar: J }
            let label: String; let id: String?; let input: Input; let confirm: Bool; let confirmShown: Bool; let toasts: [[String]]
            let nameFieldAfter: String; let before: [J]; let after: [J]
        }
        struct Delete: Decodable {
            struct Backup: Decodable { let key: String; let value: J }
            let label: String; let id: String; let ok: Bool; let before: [J]; let after: [J]; let backups: [Backup]
        }
        struct DateCase: Decodable { let value: J; let label: String }
        struct Run: Decodable { let lang: String; let dates: [DateCase]; let normalize: [[J]]?; let steps: [Step]?; let deletes: [Delete]? }
        struct Meta: Decodable { let indexSha256: String; let timezone: String; let frozenNowMillis: Double }
        let oracle: Meta; let runs: [Run]
    }
    var root: URL!
    override func setUpWithError() throws { root = FileManager.default.temporaryDirectory.appendingPathComponent("polyscias-players-\(UUID().uuidString)", isDirectory: true) }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    static func fixture() throws -> Fixture {
        let text = try String(contentsOf: PolysciasPoolResumeParityTests.url("player-library-oracle.json"), encoding: .utf8)
        return try JSONDecoder().decode(Fixture.self, from: Data(PolysciasJSONText.sanitizedLoneSurrogates(text).utf8))
    }
    func diff(_ label: String, _ web: J, _ native: J, into out: inout [String]) {
        var d: [String] = []
        PolysciasScorePayloadParityTests.diff(web, native, into: &d)
        out += d.map { "\(label) \($0)" }
    }

    func testNormalizationEditorAndDeleteMatchThePublicPlayerLibrary() throws {
        let fixture = try Self.fixture()
        XCTAssertEqual(fixture.oracle.indexSha256, "8a54d44330635879fa9adb3914d3c812b415bb92fe9dbcc4ddb1158883a7a88c")
        let catalog = try PolysciasScorePayloadParityTests.catalog()
        let ja = try XCTUnwrap(fixture.runs.first { $0.lang == "ja" })
        var mismatches: [String] = []
        var compared = 0
        // normalize
        let inputs: [[J]] = try {
            let photo = "data:image/png;base64,iVBORw0KGgo="
            let emojiMemo = String(repeating: "a", count: 99) + "😀" + "tail"
            let text = """
            [[{"id":"a","name":"A","race":120,"avatarId":"x","avatarPath":"y","avatarType":"z","avatarImage":"w","photoUrl":"v","memo":\(try String(decoding: JSONEncoder().encode(emojiMemo), as: UTF8.self)),"isPrimary":true,"skillLevel":3},
              {"id":"b","name":"B","isPrimary":true,"avatar":{"type":"preset","id":"animal_03"}},{"id":"","name":"noid"},{"id":"c"},null,
              {"id":"d","name":"D","isPrimary":"yes","avatar":{"type":"photo","dataUrl":"\(photo)"}},{"id":"e","name":"E","avatar":{"type":"photo","dataUrl":"http://x/y.png"}},
              {"id":"f","name":"F","avatar":{"type":"preset","id":"ball_cue"},"memo":12345},{"id":"g","name":"G","avatar":{"id":"nope"},"memo":null}],
             [{"id":7,"name":"seven","isPrimary":false},{"id":"x","name":0},{"id":"y","name":"  "}]]
            """
            return try JSONDecoder().decode([[J]].self, from: Data(text.utf8))
        }()
        for (index, expected) in try XCTUnwrap(ja.normalize).enumerated() {
            compared += 1
            diff("normalize[\(index)]", .array(expected), .array(PolysciasPlayerLibrary.normalize(inputs[index])), into: &mismatches)
        }
        // editor steps (each starts from the public library before that step)
        var counter = 0
        for step in try XCTUnwrap(ja.steps) {
            compared += 1
            let players = PolysciasPlayerLibrary.normalize(step.before)
            let check = PolysciasPlayerLibrary.check(rawName: step.input.name, memo: step.input.memo, avatar: step.input.avatar, isPrimary: step.input.primary,
                                                     players: players, editingId: step.id)
            switch check {
            case .refused(let titleKey, let messageKey, let trimmed):
                XCTAssertEqual(step.toasts, [[catalog.t(titleKey, "ja"), catalog.t(messageKey, "ja")]], step.label)
                if let trimmed { XCTAssertEqual(trimmed, step.nameFieldAfter, "\(step.label): the name field shows the cut name") }
                diff(step.label, .array(PolysciasPlayerLibrary.normalize(step.before)), .array(PolysciasPlayerLibrary.normalize(step.after)), into: &mismatches)
            case .ok(let draft):
                XCTAssertTrue(step.toasts.isEmpty, step.label)
                XCTAssertEqual(step.confirmShown, step.id == nil, "\(step.label): only a new player is confirmed first")
                var expectedPlayers = players
                if step.id != nil || step.confirm {
                    expectedPlayers = PolysciasPlayerLibrary.apply(draft, to: players, editingId: step.id, nowMillis: fixture.oracle.frozenNowMillis, newId: {
                        counter += 1; return "70000000-0000-4000-8000-" + String(format: "%012d", counter)
                    }).players
                }
                diff(step.label, .array(step.after), .array(PolysciasPlayerLibrary.normalize(expectedPlayers)), into: &mismatches)
            }
        }
        // delete
        for item in try XCTUnwrap(ja.deletes) {
            compared += 1
            try? FileManager.default.removeItem(at: root)
            let store = PolysciasNativeStore(root: root)
            try store.setValue(String(decoding: try JSONEncoder().encode(J.array(item.before)), as: UTF8.self), forKey: PolysciasPlayerLibrary.key)
            // The page's stored categories / seasons at delete time (the backup copies them).
            if let backup = item.backups.first {
                for (field, key) in [("matchCategories", "rotationScoreboard.matchCategories.v1"), ("matchSeasons", "rotationScoreboard.matchSeasons.v1")] {
                    if let value = backup.value[field] { try store.setValue(String(decoding: try JSONEncoder().encode(value), as: UTF8.self), forKey: key) }
                }
            }
            let inProgress: [String: J]? = item.label.contains("in-progress") ? ["selectedRegisteredPlayer": .object(["1": .null, "2": .string(item.id)])] : nil
            let outcome = try PolysciasPlayerLibrary.delete(id: item.id, store: store, inProgressState: inProgress, nowMillis: fixture.oracle.frozenNowMillis, nowISO: "2027-01-15T08:00:00.000Z")
            XCTAssertEqual(outcome == .blockedInProgress, !item.ok, item.label)
            diff("\(item.label) library", .array(item.after), .array(try PolysciasPlayerLibrary.read(store)), into: &mismatches)
            for backup in item.backups {
                let stored = try XCTUnwrap(try store.value(forKey: backup.key), "\(item.label): backup \(backup.key)")
                diff("\(item.label) backup", backup.value, try JSONDecoder().decode(J.self, from: Data(stored.utf8)), into: &mismatches)
            }
            if item.backups.isEmpty, case .deleted(let key) = outcome { XCTFail("\(item.label): unexpected backup \(key)") }
        }
        print("PLAYER-LIBRARY TOTAL comparisons=\(compared) mismatches=\(mismatches.count)")
        XCTAssertEqual(mismatches.count, 0, mismatches.prefix(20).joined(separator: "\n"))
    }

    /// Web-written JSON with an unpaired surrogate escape (a memo cut inside an emoji by String.slice(0, 100)) stays readable natively.
    func testWebJSONWithAnUnpairedSurrogateEscapeIsReadable() throws {
        let lone = #"[{"id":"p1","name":"A","memo":"aa\ud83d","avatar":{"type":"default","id":"default_silhouette"}},{"id":"p2","name":"B","memo":"ok \ud83d\ude00 \udc00 \n \"q\""}]"#
        XCTAssertThrowsError(try JSONDecoder().decode(J.self, from: Data(lone.utf8)), "Foundation refuses it")
        let store = PolysciasNativeStore(root: root)
        try store.setValue(lone, forKey: PolysciasPlayerLibrary.key)
        let players = try PolysciasPlayerLibrary.read(store)
        XCTAssertEqual(players.map { $0["memo"] }, [.string("aa\u{FFFD}"), .string("ok 😀 \u{FFFD} \n \"q\"")])
        let history = #"[{"id":"r1","players":{"1":{"name":"x"}},"reflection":{"freeMemo":"z\udbff"}}]"#
        XCTAssertEqual(try PolysciasMatchRecord.readHistory(history).count, 1)
        XCTAssertEqual(PolysciasJSONText.sanitizedLoneSurrogates(#"{"a":"\\ud83d"}"#), #"{"a":"\\ud83d"}"#, "an escaped backslash before u is not an escape")
    }

    /// seedInitialPlayersV1 (index.html 10294-10323): only a completely new store gets "Score 1" (main) and "Score 2".
    func testInitialPlayersAreAddedOnlyToACompletelyNewStore() throws {
        var n = 0
        func newId() -> String { n += 1; return "id-\(n)" }
        func fresh() -> PolysciasNativeStore { try? FileManager.default.removeItem(at: root); return PolysciasNativeStore(root: root) }
        var store = fresh()
        try store.setValue("ja", forKey: "cueScore.language.v1")
        try store.setValue("[]", forKey: "rotationScoreboard.matchCategories.v1")
        try store.setValue("x", forKey: "polyscias.native.inProgressMatch.v2")          // native keys are not CueScore keys here
        XCTAssertEqual(try PolysciasPlayerLibrary.seedInitialPlayersIfNew(store, nowMillis: 5, newId: newId), "id-2")
        let players = try PolysciasPlayerLibrary.read(store)
        XCTAssertEqual(players.map { $0["name"] }, [.string("Score 1"), .string("Score 2")])
        XCTAssertEqual(players.map { $0["isPrimary"] ?? .null }, [.bool(true), .null])
        XCTAssertNil(try PolysciasPlayerLibrary.seedInitialPlayersIfNew(store, nowMillis: 6, newId: newId), "a second launch finds the key")
        for (key, value) in [("rotationScoreboard.players.v1", "[]"), ("rotationScoreboard.matchRecords.v1", "[]"), ("cueScore.selectedDiscipline.v1", "rotation"),
                             ("rotationScoreboard.matchSeasons.v1", "[\"2026\"]")] {
            store = fresh()
            try store.setValue(value, forKey: key)
            XCTAssertNil(try PolysciasPlayerLibrary.seedInitialPlayersIfNew(store, nowMillis: 7, newId: newId), key)
        }
    }

    /// Codex G3 Review02 item 1: an unreadable library is reported, never treated as empty and overwritten.
    func testAnUnreadableLibraryIsNotOverwritten() throws {
        let store = PolysciasNativeStore(root: root)
        let broken = "{not json"
        try store.setValue(broken, forKey: PolysciasPlayerLibrary.key)
        XCTAssertThrowsError(try PolysciasPlayerLibrary.read(store))
        XCTAssertThrowsError(try PolysciasPlayerLibrary.delete(id: "x", store: store, inProgressState: nil, nowMillis: 1, nowISO: "2027-01-15T08:00:00.000Z"))
        XCTAssertEqual(try store.value(forKey: PolysciasPlayerLibrary.key), broken)
    }

    func testRecordListDatesMatchThePublicFormatInThreeLanguages() throws {
        let fixture = try Self.fixture()
        let zone = try XCTUnwrap(TimeZone(identifier: fixture.oracle.timezone))
        var count = 0
        for run in fixture.runs {
            for item in run.dates {
                let value: J? = item.value == .string("__undefined__") ? nil : item.value
                XCTAssertEqual(PolysciasDateFormat.recordListDate(value, language: run.lang, timeZone: zone), item.label, "\(run.lang) \(item.value)")
                count += 1
            }
        }
        print("RECORD-LIST-DATE TOTAL values=\(count)")
        XCTAssertEqual(count, 33)
    }
}
