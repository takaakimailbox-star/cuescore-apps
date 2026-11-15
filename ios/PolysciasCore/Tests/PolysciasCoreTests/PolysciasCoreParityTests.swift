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
}

/// Behaviour that the fixture does not express directly (pure Swift unit tests).
final class PolysciasCoreUnitTests: XCTestCase {
    func testRaceOptionsPerDiscipline() {
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 5).map(\.value), (1...10).map(String.init) + ["other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .rotation, currentValue: 120).map(\.value), ["61", "90", "120", "150", "180", "240", "300", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .straightPool, currentValue: 50).map(\.value), ["25", "50", "75", "100", "125", "150", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .threeCushion, currentValue: 25).count, 35)
        let jpa = PolysciasRaceOptions.options(for: .jpa9, currentValue: 38)
        XCTAssertEqual(jpa.map(\.label), (1...9).map { "SL \($0)" })
        XCTAssertEqual(jpa.map(\.target), [14, 19, 25, 31, 38, 46, 55, 65, 75])
    }

    func testRaceOptionsInjectCustomValueInOrder() {
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 13).map(\.value), (1...10).map(String.init) + ["13", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .rotation, currentValue: 100).map(\.value), ["61", "90", "100", "120", "150", "180", "240", "300", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .straightPool, currentValue: 10).map(\.value), ["10", "25", "50", "75", "100", "125", "150", "other"])
        XCTAssertEqual(PolysciasRaceOptions.options(for: .nineBall, currentValue: 0).map(\.value), (1...10).map(String.init) + ["other"])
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
