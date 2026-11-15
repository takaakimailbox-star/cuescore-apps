import Foundation

public struct ShadowJournalEntry: Codable, Equatable, Sendable {
    public var status: String
    public var type: String

    public init(status: String, type: String) {
        self.status = status
        self.type = type
    }
}

public struct ShadowState: Codable, Equatable, Sendable {
    public var discipline: String
    public var current: Int
    public var startingPlayer: Int
    public var goals: [Int]
    public var rack: Int
    public var inning: Int
    public var scores: [Int]
    public var rackScores: [Int]
    public var currentRun: [Int]
    public var maxRun: [Int]
    public var safety: [Int]
    public var fouls: [Int]
    public var misses: [Int]
    public var usedBalls: [Int]
    public var rackEnded: Bool
    public var foulLocked: Bool
    public var nextBreakPlayer: Int
    public var consecutiveFouls: [Int]
    public var ballInHandFor: Int?
    public var rackResultCount: Int
    public var spotEventCount: Int
    public var rackCycle: Int
    public var rerackEventCount: Int
    public var deadBalls: [Int]
    public var deadEventCount: Int
    public var threeCurrentRun: Int
    public var threeCurrentInning: Int
    public var threeCompletedTurns: [Int]
    public var threeHighRun: [Int]
    public var threeInningRowCount: Int
    public var eventTypes: [String]
    public var journal: [ShadowJournalEntry]
    public var undoDepth: Int
}

public struct ShadowOperation: Codable, Equatable, Sendable {
    public var kind: String
    public var value: Int?
}

public struct ShadowTracePoint: Codable, Equatable, Sendable {
    public var step: String
    public var state: ShadowState
}

public struct ShadowSavedContract: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var stateFieldCount: Int
    public var persistedUndoDepth: Int
    public var readAccepted: Bool
    public var restoredEqual: Bool
}

public struct ShadowScenario: Codable, Equatable, Sendable {
    public var id: String
    public var discipline: String
    public var goals: [Int]
    public var operations: [ShadowOperation]
    public var trace: [ShadowTracePoint]
    public var saved: ShadowSavedContract
}

public struct ShadowOracleIdentity: Codable, Equatable, Sendable {
    public var file: String
    public var sha256: String
    public var owner: String
    public var swiftWritesProductStorage: Bool
}

public struct ShadowUndoBounds: Codable, Equatable, Sendable {
    public var runtime: Int
    public var persisted: Int
}

public struct ShadowInProgressResult: Codable, Equatable, Sendable {
    public var accepted: Bool
    public var remains: Bool
}

public struct ShadowInProgressMatrix: Codable, Equatable, Sendable {
    public var valid: ShadowInProgressResult
    public var unknownSchema: ShadowInProgressResult
    public var unknownDiscipline: ShadowInProgressResult
    public var finished: ShadowInProgressResult
    public var saved: ShadowInProgressResult
    public var missingSession: ShadowInProgressResult
    public var malformedJson: ShadowInProgressResult
}

public struct ShadowPersistWriteFailure: Codable, Equatable, Sendable {
    public var threw: Bool
    public var previousBytesKept: Bool
}

public struct ShadowBackupMigration: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var players: Int
    public var records: Int
    public var hasCategories: Bool
    public var hasSeasons: Bool
}

public struct ShadowBackupCase: Codable, Equatable, Sendable {
    public var id: String
    public var valid: Bool
    public var migrated: ShadowBackupMigration?
    public var error: String?
}

public struct ShadowRollbackError: Codable, Equatable, Sendable {
    public var rollbackVerified: Bool
    public var dataUnchanged: Bool
    public var quota: Bool
}

public struct ShadowContracts: Codable, Equatable, Sendable {
    public var backupMatrix: [ShadowBackupCase]
    public var transactionSuccess: [String]
    public var rollbackError: ShadowRollbackError
    public var transactionAfterRollback: [String]
    public var inProgressMatrix: ShadowInProgressMatrix
    public var persistWriteFailure: ShadowPersistWriteFailure
    public var undoBounds: ShadowUndoBounds
    public var malformedJsonRejected: Bool
}

public struct ShadowEntitlement: Codable, Equatable, Sendable {
    public var isPro: Bool
    public var backup: Bool
    public var csvExport: Bool
    public var productId: Bool
}

public struct ShadowEntitlementMatrix: Codable, Equatable, Sendable {
    public var free: ShadowEntitlement
    public var pro: ShadowEntitlement
}

public struct ShadowFixture: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var generatedAt: String
    public var oracle: ShadowOracleIdentity
    public var gameplay: [ShadowScenario]
    public var contracts: ShadowContracts
    public var entitlementMatrix: ShadowEntitlementMatrix
}

private struct JPALastPocket: Equatable, Sendable {
    var ball: Int
    var playerIndex: Int
    var score: Int
    var rackScore: Int
    var run: Int
    var maxRun: Int
    var dead: Bool
}

private struct EngineSnapshot: Sendable {
    var state: ShadowState
    var lastJPA: JPALastPocket?
    var turnLockReason: String?
}

public struct PolysciasShadowEngine: Sendable {
    public static let runtimeUndoLimit = 300
    public static let persistedUndoLimit = 50

    public private(set) var state: ShadowState
    private var undo: [EngineSnapshot] = []
    private var lastJPA: JPALastPocket?
    private var turnLockReason: String?

    public init(initial: ShadowState) {
        var normalized = initial
        normalized.undoDepth = 0
        self.state = normalized
    }

    public var persistedUndoDepth: Int { min(Self.persistedUndoLimit, undo.count) }

    @discardableResult
    public mutating func apply(_ operation: ShadowOperation) -> Bool {
        switch operation.kind {
        case "pocket":
            guard let value = operation.value else { return false }
            return pocket(value)
        case "switch": return switchPlayer()
        case "safety": return safety()
        case "foul": return foul()
        case "undo": return undoOne()
        case "jpaDead": return markJPADead()
        case "carom": return carom()
        case "caromSwitch": return caromSwitch()
        case "persistRestore":
            // The test-only Swift side serializes no product state.  Web owns the
            // wrapper; only its contract is modelled: a reload keeps the most
            // recent persisted Undo entries and is otherwise state-neutral.
            if undo.count > Self.persistedUndoLimit { undo.removeFirst(undo.count - Self.persistedUndoLimit) }
            state.undoDepth = undo.count
            return true
        default: return false
        }
    }

    private func playerIndex(_ player: Int) -> Int { player == 2 ? 1 : 0 }
    private func opponent(_ player: Int) -> Int { player == 2 ? 1 : 2 }

    private mutating func save() {
        undo.append(EngineSnapshot(state: state, lastJPA: lastJPA, turnLockReason: turnLockReason))
        if undo.count > Self.runtimeUndoLimit { undo.removeFirst(undo.count - Self.runtimeUndoLimit) }
        state.undoDepth = undo.count
    }

    private mutating func appendEvent(_ type: String) {
        state.eventTypes.append(type)
        state.journal.append(ShadowJournalEntry(status: "active", type: type))
    }

    private mutating func pocket(_ ball: Int) -> Bool {
        let maxBall: Int
        switch state.discipline {
        case "nineBall", "jpa9Ball": maxBall = 9
        case "tenBall": maxBall = 10
        default: maxBall = 15
        }
        guard (1...maxBall).contains(ball), !state.usedBalls.contains(ball),
              !state.rackEnded, !state.foulLocked else { return false }
        save()
        let index = playerIndex(state.current)
        let points: Int
        switch state.discipline {
        case "nineBall", "tenBall": points = 0
        case "jpa9Ball": points = ball == 9 ? 2 : 1
        case "straightPool": points = 1
        default: points = ball
        }
        if state.discipline == "jpa9Ball" {
            lastJPA = JPALastPocket(ball: ball, playerIndex: index, score: state.scores[index], rackScore: state.rackScores[index], run: state.currentRun[index], maxRun: state.maxRun[index], dead: false)
        }
        state.scores[index] += points
        state.rackScores[index] += points
        state.currentRun[index] += ["nineBall", "tenBall"].contains(state.discipline) ? 1 : points
        state.maxRun[index] = max(state.maxRun[index], state.currentRun[index])
        state.usedBalls.append(ball)
        state.usedBalls.sort()
        if ["nineBall", "tenBall", "rotation"].contains(state.discipline) {
            state.consecutiveFouls[index] = 0
            if ["nineBall", "tenBall"].contains(state.discipline) { state.ballInHandFor = nil }
        }
        appendEvent("Shot")

        if state.discipline == "nineBall", ball == 9 {
            state.scores[index] += 1
            state.rackScores[index] = 1
            state.nextBreakPlayer = state.current
            state.rackEnded = true
            state.consecutiveFouls = [0, 0]
            state.ballInHandFor = nil
            state.rackResultCount += 1
            appendEvent("RackEnd")
        } else if state.discipline == "tenBall", ball == 10 {
            if state.usedBalls.count >= 10 {
                state.scores[index] += 1
                state.rackScores[index] = 1
                state.nextBreakPlayer = state.current
                state.rackEnded = true
                state.consecutiveFouls = [0, 0]
                state.ballInHandFor = nil
                state.rackResultCount += 1
                appendEvent("RackEnd")
            } else {
                state.usedBalls.removeAll { $0 == 10 }
                state.spotEventCount += 1
                appendEvent("SpotBall")
            }
        } else if state.discipline == "straightPool" {
            state.consecutiveFouls[index] = 0
            if state.usedBalls.count >= 14 {
                state.usedBalls = []
                state.rack += 1
                state.rackCycle = state.rack
                state.rerackEventCount += 1
                appendEvent("Rerack")
            }
        } else if state.discipline == "jpa9Ball", ball == 9 {
            state.rackEnded = true
            state.nextBreakPlayer = state.current
        } else if state.usedBalls.count >= maxBall {
            state.rackEnded = true
            state.nextBreakPlayer = state.current
        }
        state.undoDepth = undo.count
        return true
    }

    private mutating func safety() -> Bool {
        guard !state.rackEnded, !state.foulLocked else { return false }
        save()
        let index = playerIndex(state.current)
        state.safety[index] += 1
        state.currentRun[index] = 0
        if ["nineBall", "tenBall", "rotation", "straightPool"].contains(state.discipline) {
            state.consecutiveFouls[index] = 0
        }
        if ["nineBall", "tenBall"].contains(state.discipline) { state.ballInHandFor = nil }
        appendEvent("Safety")
        state.foulLocked = true
        turnLockReason = "safety"
        state.undoDepth = undo.count
        return true
    }

    private mutating func foul() -> Bool {
        guard !state.rackEnded, !state.foulLocked else { return false }
        save()
        let index = playerIndex(state.current)
        state.fouls[index] += 1
        state.currentRun[index] = 0
        appendEvent("Foul")
        switch state.discipline {
        case "nineBall", "tenBall":
            state.consecutiveFouls[index] += 1
            state.ballInHandFor = opponent(state.current)
            appendEvent("FoulCount")
        case "rotation":
            state.consecutiveFouls[index] += 1
            appendEvent("FoulCount")
        case "straightPool":
            state.scores[index] -= 1
            state.consecutiveFouls[index] += 1
            appendEvent("FoulCount")
        default: break
        }
        state.foulLocked = true
        turnLockReason = "foul"
        state.undoDepth = undo.count
        return true
    }

    private mutating func switchPlayer() -> Bool {
        guard !state.rackEnded else { return false }
        save()
        let from = state.current
        let fromIndex = playerIndex(from)
        let wasLocked = turnLockReason != nil
        if !wasLocked {
            state.misses[fromIndex] += 1
            if ["nineBall", "tenBall", "rotation", "straightPool"].contains(state.discipline) {
                state.consecutiveFouls[fromIndex] = 0
            }
            if ["nineBall", "tenBall"].contains(state.discipline) { state.ballInHandFor = nil }
        }
        state.currentRun[fromIndex] = 0
        state.current = opponent(from)
        state.foulLocked = false
        turnLockReason = nil
        if state.current == state.startingPlayer { state.inning += 1 }
        appendEvent("TurnChange")
        state.undoDepth = undo.count
        return true
    }

    private mutating func markJPADead() -> Bool {
        guard state.discipline == "jpa9Ball", !state.rackEnded,
              var last = lastJPA, !last.dead, (1...8).contains(last.ball),
              last.playerIndex == playerIndex(state.current), state.usedBalls.contains(last.ball),
              !state.deadBalls.contains(last.ball) else { return false }
        save()
        state.scores[last.playerIndex] = last.score
        state.rackScores[last.playerIndex] = last.rackScore
        state.currentRun[last.playerIndex] = last.run
        state.maxRun[last.playerIndex] = last.maxRun
        state.deadBalls.append(last.ball)
        state.deadBalls.sort()
        state.deadEventCount += 1
        appendEvent("DeadBall")
        last.dead = true
        lastJPA = last
        state.undoDepth = undo.count
        return true
    }

    private mutating func carom() -> Bool {
        guard state.discipline == "threeCushion", !state.rackEnded else { return false }
        save()
        let index = playerIndex(state.current)
        state.scores[index] += 1
        state.threeCurrentRun += 1
        state.threeHighRun[index] = max(state.threeHighRun[index], state.threeCurrentRun)
        state.currentRun[index] = state.threeCurrentRun
        state.maxRun[index] = max(state.maxRun[index], state.currentRun[index])
        if state.threeInningRowCount == 0 { state.threeInningRowCount = 1 }
        appendEvent("Shot")
        state.undoDepth = undo.count
        return true
    }

    private mutating func caromSwitch() -> Bool {
        guard state.discipline == "threeCushion", !state.rackEnded else { return false }
        save()
        let from = state.current
        let index = playerIndex(from)
        state.threeCompletedTurns[index] += 1
        state.currentRun[index] = 0
        state.threeCurrentRun = 0
        state.current = opponent(from)
        if state.current == state.startingPlayer {
            state.threeCurrentInning += 1
            state.inning = state.threeCurrentInning
            state.threeInningRowCount += 1
        } else if state.threeInningRowCount == 0 {
            state.threeInningRowCount = 1
        }
        appendEvent("TurnChange")
        state.undoDepth = undo.count
        return true
    }

    private mutating func undoOne() -> Bool {
        guard let previous = undo.popLast() else { return false }
        let removedCount = max(0, state.eventTypes.count - previous.state.eventTypes.count)
        state = previous.state
        lastJPA = previous.lastJPA
        turnLockReason = previous.turnLockReason
        if removedCount > 0 { state.journal.append(ShadowJournalEntry(status: "audit", type: "Undo")) }
        state.undoDepth = undo.count
        return true
    }
}

public struct ShadowComparisonFailure: Codable, Equatable, Sendable {
    public var scenario: String
    public var step: String
    /// Trace keys whose Web and Swift values differ (for the STOP report: which state/event diverged).
    public var fields: [String]

    public init(scenario: String, step: String, fields: [String] = []) {
        self.scenario = scenario
        self.step = step
        self.fields = fields
    }
}

public struct ShadowComparisonReport: Codable, Equatable, Sendable {
    public var scenarioCount: Int
    public var comparedStates: Int
    public var mismatchCount: Int
    public var failures: [ShadowComparisonFailure]
}

public enum ShadowComparator {
    public static func decode(_ data: Data) throws -> ShadowFixture {
        try JSONDecoder().decode(ShadowFixture.self, from: data)
    }

    /// Names of the trace keys whose encoded values differ between two states.
    public static func differingFields(_ expected: ShadowState, _ actual: ShadowState) -> [String] {
        let encoder = JSONEncoder()
        guard let left = try? JSONSerialization.jsonObject(with: encoder.encode(expected)) as? [String: Any],
              let right = try? JSONSerialization.jsonObject(with: encoder.encode(actual)) as? [String: Any] else { return ["<encoding>"] }
        return Set(left.keys).union(right.keys).sorted().filter { key in
            guard let l = left[key], let r = right[key] else { return true }
            return !(l as AnyObject).isEqual(r)
        }
    }

    public static func compare(_ fixture: ShadowFixture) -> ShadowComparisonReport {
        var failures: [ShadowComparisonFailure] = []
        var compared = 0
        for scenario in fixture.gameplay {
            guard let first = scenario.trace.first else {
                failures.append(.init(scenario: scenario.id, step: "missing-initial"))
                continue
            }
            var engine = PolysciasShadowEngine(initial: first.state)
            compared += 1
            if engine.state != first.state {
                failures.append(.init(scenario: scenario.id, step: first.step, fields: differingFields(first.state, engine.state)))
            }
            for (index, operation) in scenario.operations.enumerated() {
                if operation.kind == "persistRestore", engine.persistedUndoDepth != scenario.saved.persistedUndoDepth {
                    failures.append(.init(scenario: scenario.id, step: "persistedUndoDepth", fields: ["persistedUndoDepth"]))
                }
                _ = engine.apply(operation)
                let expectedIndex = index + 1
                guard scenario.trace.indices.contains(expectedIndex) else {
                    failures.append(.init(scenario: scenario.id, step: "missing-trace-\(expectedIndex)"))
                    continue
                }
                let expected = scenario.trace[expectedIndex]
                compared += 1
                if engine.state != expected.state {
                    failures.append(.init(scenario: scenario.id, step: expected.step, fields: differingFields(expected.state, engine.state)))
                }
            }
        }
        return .init(scenarioCount: fixture.gameplay.count, comparedStates: compared, mismatchCount: failures.count, failures: failures)
    }
}
