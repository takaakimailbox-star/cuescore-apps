import XCTest
@testable import PolysciasCore

final class PolysciasEightBallTests: XCTestCase {
    typealias J = PolysciasJSONValue
    typealias Session = PolysciasNativeMatchSession
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }
    func start(_ goal: String = "1") throws -> Session {
        let s = Session(store: .init(root: root))
        s.catalog = try PolysciasScorePayloadParityTests.catalog()
        XCTAssertEqual(s.start(.init(gameType: "eightBall", names: ["佐藤", "田中"], registeredIds: [nil,nil], raceValues: [goal,goal])), .started)
        return s
    }
    func engine(_ s: Session) throws -> PolysciasPool.Engine {
        guard case .pool(let e)? = s.engine else { throw NSError(domain: "Missing engine", code: 1) }
        return e
    }
    func testOpenTableGroupAssignmentResumeAndUndo() throws {
        let s = try start()
        XCTAssertEqual(s.perform(.breakShot(.init(balls: [3,12]))), .saved)
        XCTAssertNil(try engine(s).lowPlayer)
        XCTAssertEqual(s.perform(.incidentalEightBall(5)), .saved)
        XCTAssertNil(try engine(s).lowPlayer)
        XCTAssertEqual(s.perform(.pocket(2)), .saved)
        XCTAssertEqual(try engine(s).eightRemaining(for: 1), 4)
        XCTAssertEqual(try engine(s).eightRemaining(for: 2), 6)
        let resumed = Session(store: s.store)
        guard case .resumed = resumed.load() else { return XCTFail("resume") }
        XCTAssertEqual(try engine(resumed).lowPlayer, 1)
        XCTAssertEqual(resumed.perform(.undo), .saved)
        XCTAssertNil(try engine(resumed).lowPlayer)
    }
    func testEarlyEightAwardsOpponentAndNextRackResetsGroups() throws {
        let s = try start("2")
        XCTAssertEqual(s.perform(.breakShot(.init(balls:[9]))), .saved)
        XCTAssertEqual(s.perform(.pocket(10)), .saved)
        XCTAssertEqual(s.perform(.finishEight(.called)), .notApplied)
        XCTAssertEqual(s.perform(.finishEight(.early)), .saved)
        XCTAssertEqual(s.snapshot?["scores"]?["2"], .number(1))
        XCTAssertEqual(s.perform(.breakSave), .saved)
        XCTAssertEqual(s.snapshot?["rack"], .number(2))
        XCTAssertNil(try engine(s).lowPlayer)
    }
    func testIllegalBreakOffersBothBreakersOrAcceptingTheTable() throws {
        for operation: Session.Operation in [.breakSave, .eightRerack, .eightOriginalRerack] {
            let s = try start("2")
            XCTAssertEqual(s.perform(.breakPlayer(2)), .saved)
            XCTAssertEqual(s.perform(.breakSpecial("illegal")), .saved)
            XCTAssertEqual(s.perform(operation), .saved)
            switch operation {
            case .breakSave:
                XCTAssertEqual(s.snapshot?["current"], .number(1))
                XCTAssertEqual(s.snapshot?["eightBallState"]?["ballInHandFor"], .null)
                XCTAssertEqual(s.perform(.finishEight(.early)), .saved)
                XCTAssertEqual(s.snapshot?["nextBreakPlayer"], .number(1))
            case .eightRerack: XCTAssertEqual(s.snapshot?["pendingBreakPlayerV61"], .number(1))
            default: XCTAssertEqual(s.snapshot?["pendingBreakPlayerV61"], .number(2))
            }
            XCTAssertEqual(s.snapshot?["rack"], .number(1))
        }
    }

    func testEightOnBreakSpotAndRerack() throws {
        let s = try start()
        for b in [8,9,12] { XCTAssertEqual(s.perform(.breakBall(b)), .saved) }
        XCTAssertEqual(s.perform(.breakSpecial("scratch")), .saved)
        XCTAssertEqual(s.perform(.breakSave), .saved)
        XCTAssertEqual(s.snapshot?["current"], .number(2))
        XCTAssertEqual(s.snapshot?["usedBalls"], .array([.number(9),.number(12)]))
        XCTAssertEqual(s.perform(.undo), .saved)
        XCTAssertEqual(s.perform(.eightRerack), .saved)
        XCTAssertEqual(s.snapshot?["pendingBreakPlayerV61"], .number(2))
        XCTAssertEqual(s.snapshot?["usedBalls"], .array([]))
        XCTAssertEqual(s.snapshot?["rack"], .number(1))
    }
    func testEightFinishReasonsHistoryAndScores() throws {
        for finish in [PolysciasPool.Engine.EightFinish.called, .sameShot, .wrongPocket, .foul, .offTable] {
            let s = try start()
            XCTAssertEqual(s.perform(.breakShot(.init(balls:[2]))), .saved)
            for b in [1,3,4,5,6,7] { XCTAssertEqual(s.perform(.pocket(b)), .saved) }
            XCTAssertTrue(try engine(s).lastOwnBallJustEntered)
            XCTAssertTrue(try engine(s).canCallEight)
            guard case .completed(let id) = s.perform(.finishEight(finish)) else { return XCTFail("completion") }
            let record = try XCTUnwrap(PolysciasMatchRecord.readHistory(try s.store.value(forKey: Session.historyKey)).first { $0["id"] == .string(id) })
            XCTAssertEqual(record["gameType"], .string("eightBall"))
            XCTAssertEqual(PolysciasMatchDetail.discipline(record), "8ball")
            XCTAssertFalse(PolysciasMatchSharing.canShow(record, resultMode: false, demoMode: false))
            let items = PolysciasMatchDetail.historyRows(record).flatMap { $0.p1 + $0.p2 }
            XCTAssertTrue(items.contains(.symbol(finish.label)))
            XCTAssertTrue(items.contains(.symbol(finish == .called ? "佐藤 獲得" : "田中 獲得")))
            guard case .array(let racks)? = record["rackResults"] else { return XCTFail("rack result") }
            XCTAssertEqual(racks.first?["reason"], .string(finish.rawValue))
            XCTAssertEqual(racks.first?["winner"], .number(finish == .called ? 1 : 2))
        }
    }
}
