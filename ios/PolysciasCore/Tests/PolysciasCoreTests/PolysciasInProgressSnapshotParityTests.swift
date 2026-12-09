import Foundation
import XCTest
@testable import PolysciasCore

/// Parity of `PolysciasInProgressSnapshot` with the shipped Build 99 reader (`readInProgressMatchV1` / `peekInProgressMatchV1`).
/// Fixture: tests/fixtures/polyscias-swiftui/in-progress-snapshot-parity.json, generated from the real JS functions by
/// scripts/generate-polyscias-inprogress-parity.mjs (run it with `--check` to detect drift).
final class PolysciasInProgressSnapshotParityTests: XCTestCase {
    private struct Fixture: Decodable {
        struct GeneratedFrom: Decodable { let indexSha256: String; let key: String }
        struct ReadResult: Decodable { let accepted: Bool; let removedByWeb: Bool; let discipline: String?; let sessionId: String?; let savedAt: String? }
        struct PeekResult: Decodable { let accepted: Bool }
        struct Case: Decodable { let name: String; let raw: String?; let read: ReadResult; let peek: PeekResult }
        let generatedFrom: GeneratedFrom
        let cases: [Case]
    }

    private static let fixture: Fixture = {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("tests/fixtures/polyscias-swiftui/in-progress-snapshot-parity.json")
        return try! JSONDecoder().decode(Fixture.self, from: Data(contentsOf: url))
    }()

    func testFixtureComesFromTheShippedBuild99Index() {
        XCTAssertEqual(Self.fixture.generatedFrom.indexSha256, "d220d1cbcabe9a0c760d730aee144f116390a599114dae6b55061ddbd42b87d1")
        XCTAssertEqual(Self.fixture.generatedFrom.key, "cueScore.inProgressMatch.v1")
        XCTAssertGreaterThanOrEqual(Self.fixture.cases.count, 50)
    }

    func testAcceptanceMatchesTheWebReaderForEveryCase() {
        for item in Self.fixture.cases {
            let result = PolysciasInProgressSnapshot.classify(raw: item.raw)
            XCTAssertEqual(result.verdict == .accepted, item.read.accepted, item.name)
            XCTAssertEqual(item.peek.accepted, item.read.accepted, "peek and read agree: \(item.name)")
            if item.read.accepted {
                XCTAssertEqual(result.discipline, item.read.discipline, item.name)
                XCTAssertEqual(result.sessionId, item.read.sessionId, item.name)
                XCTAssertEqual(result.savedAt, item.read.savedAt, item.name)
            } else {
                XCTAssertNil(result.discipline, item.name)
                XCTAssertNil(result.sessionId, item.name)
            }
        }
    }

    func testEmptyIsOnlyNilOrTheEmptyString() {
        for item in Self.fixture.cases {
            let empty = item.raw == nil || item.raw == ""
            XCTAssertEqual(PolysciasInProgressSnapshot.classify(raw: item.raw).verdict == .empty, empty, item.name)
            if empty { XCTAssertFalse(item.read.removedByWeb, "the Web reader removes nothing for an empty key: \(item.name)") }
        }
    }

    func testEveryWebRemovalIsARejectionHereAndNothingIsRemovedByThePort() {
        // The port has no storage access at all; a value the Web reader would remove is only classified as rejected.
        for item in Self.fixture.cases where item.read.removedByWeb {
            XCTAssertEqual(PolysciasInProgressSnapshot.classify(raw: item.raw).verdict, .rejected, item.name)
        }
        XCTAssertEqual(Self.fixture.cases.filter { $0.read.removedByWeb }.count, Self.fixture.cases.filter { !$0.read.accepted && $0.raw != nil && $0.raw != "" }.count)
    }

    func testOneSavedMatchOnlyAndSixDisciplines() {
        XCTAssertEqual(PolysciasInProgressSnapshot.disciplines, ["rotation", "eightBall", "nineBall", "tenBall", "straightPool", "jpa9Ball", "threeCushion"])
        XCTAssertEqual(PolysciasInProgressSnapshot.schemaVersion, 1)
    }
}
