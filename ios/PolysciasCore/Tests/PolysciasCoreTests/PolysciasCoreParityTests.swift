import Foundation
import XCTest
@testable import PolysciasCore

/// Parity of the Swift ports with the shipped JavaScript.
/// Fixture: tests/fixtures/polyscias-swiftui/core-parity.json (generated from the real JS by
/// tests/helpers/polyscias-core-parity.mjs; drift is detected by tests/polyscias-swiftui-core-parity.test.mjs).
/// Run with the fixture's zone: `TZ=Asia/Tokyo swift test` (date-times without an offset are local time).
final class PolysciasCoreParityTests: XCTestCase {
    private struct Fixture: Decodable {
        struct GeneratedFrom: Decodable { let freeLimit: Int; let timeZone: String }
        struct Input: Decodable {
            let players: [PolysciasPlayer]
            let records: [PolysciasRecordSummary]
            let dateValues: [PolysciasJSScalar]
            let searchQueries: [String]
        }
        struct PlayerOrder: Decodable { let order: [String]; let latest: [String: Double] }
        struct Expected: Decodable {
            let dateTimes: [Double?]
            let disciplines: [String]
            let eligible: [String: [String]]
            let history: [String: [String: [String]]]
            let playerOrder: [String: PlayerOrder]
            let profiles: [[String?]]
            let raceLabels: [String]
            let search: [String: [String]]
            let avatarSources: [String: String]
            let presetAvatarSources: [String: String]
        }
        let generatedFrom: GeneratedFrom
        let input: Input
        let expected: Expected
    }

    private static let fixture: Fixture = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()           // PolysciasCoreTests
            .deletingLastPathComponent()           // Tests
            .deletingLastPathComponent()           // PolysciasCore
            .deletingLastPathComponent()           // ios
            .deletingLastPathComponent()           // repository root
            .appendingPathComponent("tests/fixtures/polyscias-swiftui/core-parity.json")
        let data = try! Data(contentsOf: url)
        return try! JSONDecoder().decode(Fixture.self, from: data)
    }()

    private var fixture: Fixture { Self.fixture }
    private func ids(_ records: [PolysciasRecordSummary]) -> [String] { records.map(\.stableID) }

    func testRunsInTheFixtureTimeZone() {
        XCTAssertEqual(TimeZone.current.identifier, fixture.generatedFrom.timeZone,
                       "run with TZ=\(fixture.generatedFrom.timeZone) swift test")
        XCTAssertEqual(PolysciasRecordPolicy.freeLimit, fixture.generatedFrom.freeLimit)
    }

    func testDateParsingMatchesJavaScriptForStoredForms() {
        for (value, expected) in zip(fixture.input.dateValues, fixture.expected.dateTimes) {
            XCTAssertEqual(PolysciasJS.dateTime(value), expected, "\(value)")
        }
    }

    func testRecordDisciplineNormalization() {
        XCTAssertEqual(fixture.input.records.map { $0.discipline.rawValue }, fixture.expected.disciplines)
    }

    func testFreeAndProEligibility() {
        let records = fixture.input.records
        XCTAssertEqual(ids(PolysciasRecordPolicy.eligibleRecords(records, isPro: false)), fixture.expected.eligible["free"])
        XCTAssertEqual(ids(PolysciasRecordPolicy.eligibleRecords(records, isPro: true)), fixture.expected.eligible["pro"])
        XCTAssertTrue(PolysciasRecordPolicy.hasHiddenRecords(records, isPro: false))
        XCTAssertFalse(PolysciasRecordPolicy.hasHiddenRecords(records, isPro: true))
    }

    func testHistoryListOrderForEveryDisciplineFilter() {
        for (plan, isPro) in [("free", false), ("pro", true)] {
            let eligible = PolysciasRecordPolicy.eligibleRecords(fixture.input.records, isPro: isPro)
            for (discipline, expected) in fixture.expected.history[plan]! {
                XCTAssertEqual(ids(PolysciasHistoryList.filtered(eligible, discipline: discipline)), expected, "\(plan) \(discipline)")
            }
        }
    }

    func testPlayerTabOrderAndLatestMatchTime() {
        for (plan, isPro) in [("free", false), ("pro", true)] {
            let expected = fixture.expected.playerOrder[plan]!
            let ordered = PolysciasPlayerLibraryOrder.managementOrder(players: fixture.input.players, records: fixture.input.records, isPro: isPro)
            XCTAssertEqual(ordered.map(\.id), expected.order, plan)
            let eligible = PolysciasRecordPolicy.eligibleRecords(fixture.input.records, isPro: isPro)
            for player in fixture.input.players {
                let latest = PolysciasPlayerLibraryOrder.latestCompletedMatchTime(PolysciasPlayerIdentity.records(for: player, in: eligible))
                XCTAssertEqual(latest, expected.latest[player.id], "\(plan) \(player.id)")
            }
        }
    }

    func testHistoricalProfileMatching() {
        for (record, expected) in zip(fixture.input.records, fixture.expected.profiles) {
            let first = PolysciasPlayerIdentity.registeredProfile(for: record.side1, players: fixture.input.players)?.id
            let second = PolysciasPlayerIdentity.registeredProfile(for: record.side2, players: fixture.input.players)?.id
            XCTAssertEqual([first, second], expected, record.stableID)
        }
    }

    func testRaceLabels() {
        XCTAssertEqual(fixture.input.records.map(PolysciasHistoryList.raceLabel), fixture.expected.raceLabels)
    }

    func testPlayerSearch() {
        for query in fixture.input.searchQueries {
            let matched = fixture.input.players.filter { PolysciasPlayerLibraryOrder.matchesSearch($0, query: query) }.map(\.id)
            XCTAssertEqual(matched, fixture.expected.search[query], "query \(query)")
        }
    }

    func testAvatarSources() {
        for player in fixture.input.players {
            XCTAssertEqual(player.avatarSource, fixture.expected.avatarSources[player.id], player.id)
        }
        for (id, expected) in fixture.expected.presetAvatarSources {
            XCTAssertEqual(PolysciasAvatar(type: "preset", id: id).source, expected, id)
        }
        XCTAssertEqual(PolysciasAvatar(type: "preset", id: "male_99").source, PolysciasAvatar.defaultSource)
    }

    /// SCORE-PO-REVIEW-20261130-2358 item 8: male_11...14 / female_11...14 are presets next to the unchanged 01...10; 15 is not.
    func testAddedAvatarPresets() {
        for category in ["male", "female"] {
            for number in 11...14 {
                let id = "\(category)_\(number)"
                XCTAssertEqual(PolysciasAvatar(type: "preset", id: id).source, "assets/icons/avatar/\(category)/avatar_\(id).png", id)
                XCTAssertEqual(PolysciasPlayerLibrary.presetSources[id], "assets/icons/avatar/\(category)/avatar_\(id).png", id)
                XCTAssertEqual(PolysciasPlayerLibrary.normalizeAvatar(.object(["type": .string("preset"), "id": .string(id)])),
                               .object(["type": .string("preset"), "id": .string(id)]), id)
            }
            XCTAssertEqual(PolysciasAvatar(type: "preset", id: "\(category)_15").source, PolysciasAvatar.defaultSource)
            XCTAssertEqual(PolysciasPlayerLibrary.presetCategories.first { $0.category == category }?.ids,
                           (1...14).map { "\(category)_" + String(format: "%02d", $0) })
        }
        // Existing ids keep their sources and labels.
        XCTAssertEqual(PolysciasPlayerLibrary.presetSources["male_01"], "assets/icons/avatar/male/avatar_male_01.png")
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabelKeys["female_04"], "p3.9ec6316a")
        // Labels: female_11 reuses the catalog's ベリーショート; the other seven come in ja / en / zh-Hans.
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabelKeys["female_11"], "p3.9ec6316a")
        let echo: (String, [String: String]) -> String = { key, _ in key }
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("male_11", language: "ja", t: echo), "スキンヘッド")
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("male_14", language: "en", t: echo), "White hair, glasses")
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("female_13", language: "zh-Hans", t: echo), "侧麻花辫")
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("female_12", language: "fr", t: echo), "おだんご")   // other languages: ja
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("male_01", language: "en", t: echo), "p3.58dd9da2")
        XCTAssertEqual(PolysciasPlayerLibrary.presetLabel("male_12", t: echo), "ひとつ結び")
    }
}

/// Behaviour that the fixture does not express directly (pure Swift unit tests).
final class PolysciasCoreUnitTests: XCTestCase {
    func testRaceOptionsPerDiscipline() {
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 5).map(\.value), (1...10).map(String.init) + ["other"])
        // SCORE-PO-REVIEW-20261130-2358 items 2 / 3: Rotation 61 / 120 / 180 / 300 / other, 14-1 30 / 60 / 90 / other.
        XCTAssertEqual(PolysciasRaceOptions.options(for: .rotation, currentValue: 61).map(\.value), ["61", "120", "180", "300", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .straightPool, currentValue: 30).map(\.value), ["30", "60", "90", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .threeCushion, currentValue: 25).count, 35)
        let jpa = PolysciasRaceOptions.options(for: .jpa9, currentValue: 38)
        XCTAssertEqual(jpa.map(\.label), (1...9).map { "SL \($0)" })
        XCTAssertEqual(jpa.map(\.target), [14, 19, 25, 31, 38, 46, 55, 65, 75])
    }

    func testRaceOptionsInjectCustomValueInOrder() {
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 13).map(\.value), (1...10).map(String.init) + ["13", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .rotation, currentValue: 100).map(\.value), ["61", "100", "120", "180", "300", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .rotation, currentValue: 90).map(\.value), ["61", "90", "120", "180", "300", "other"])   // an old preset stays selectable as the current value
        XCTAssertEqual(PolysciasRaceOptions.options(for: .straightPool, currentValue: 10).map(\.value), ["10", "30", "60", "90", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .straightPool, currentValue: 50).map(\.value), ["30", "50", "60", "90", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 0).map(\.value), (1...10).map(String.init) + ["other"])
    }

    /// SCORE-PO-REVIEW-20261130-2358 item 1: first values (smallest preset) and the kept Race to per discipline / slot.
    func testRaceMemoryFirstValuesAndStorage() {
        XCTAssertEqual(PolysciasRaceMemory.initialValue("rotation"), 61)
        XCTAssertEqual(PolysciasRaceMemory.initialValue("straightPool"), 30)
        XCTAssertEqual(PolysciasRaceMemory.initialValue("9ball"), 1)
        XCTAssertEqual(PolysciasRaceMemory.initialValue("10ball"), 1)
        XCTAssertEqual(PolysciasRaceMemory.initialValue("threeCushion"), 7)
        XCTAssertEqual(PolysciasRaceMemory.initialValue("jpa9"), 1)
        XCTAssertNil(PolysciasRaceMemory.initialValue("unknown"))
        // Round trip, including an "other" value outside the presets.
        let kept: [String: [String: Int]] = ["rotation": ["1": 120, "2": 250], "straightPool": ["1": 60], "9ball": ["2": 13], "threeCushion": ["1": 25, "2": 30]]
        let text = PolysciasRaceMemory.encode(kept)
        XCTAssertEqual(PolysciasRaceMemory.decode(text), kept)
        XCTAssertEqual(PolysciasRaceMemory.encode(["jpa9": ["1": 5], "rotation": ["3": 61]]), "{}")
        // Invalid entries are ignored, never repaired: out of range, not whole, not a number, unknown discipline / slot, JPA (own key).
        let messy = #"{"rotation":{"1":0,"2":120.5},"9ball":{"1":101,"2":"5"},"10ball":{"1":7,"3":9},"jpa9":{"1":5},"straightPool":{"1":1000},"threeCushion":{"2":100}}"#
        XCTAssertEqual(PolysciasRaceMemory.decode(messy), ["10ball": ["1": 7], "straightPool": ["1": 1000], "threeCushion": ["2": 100]])
        XCTAssertEqual(PolysciasRaceMemory.decode(nil), [:])
        XCTAssertEqual(PolysciasRaceMemory.decode("not json"), [:])
        XCTAssertEqual(PolysciasRaceMemory.decode("[]"), [:])
        XCTAssertTrue(PolysciasRaceMemory.isValid(1000, "rotation"))
        XCTAssertFalse(PolysciasRaceMemory.isValid(1001, "rotation"))
        XCTAssertFalse(PolysciasRaceMemory.isValid(101, "threeCushion"))
    }

    func testStableSortKeepsInputOrderForTies() {
        let values = [(1, "a"), (0, "b"), (1, "c"), (0, "d")]
        XCTAssertEqual(stableSort(values) { $0.0 - $1.0 }.map(\.1), ["b", "d", "a", "c"])
    }

    func testJavaScriptScalarRules() {
        XCTAssertEqual(PolysciasJSScalar.number(9).jsString, "9")
        XCTAssertEqual(PolysciasJSScalar.number(9.5).jsString, "9.5")
        XCTAssertFalse(PolysciasJSScalar.string("").isTruthy)
        XCTAssertFalse(PolysciasJSScalar.number(0).isTruthy)
        XCTAssertEqual(PolysciasJSScalar.string(" 7 ").jsNumberOrZero, 7)
        XCTAssertEqual(PolysciasJSScalar.string("x").jsNumberOrZero, 0)
    }
}
