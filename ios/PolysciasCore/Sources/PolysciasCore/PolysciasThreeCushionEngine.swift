import Foundation

/// A JSON value, used to hold the fields of the Web engine's `snapshot()` (index.html) without loss.
/// Numbers are JavaScript numbers (IEEE-754 doubles); objects compare without key order.
public indirect enum PolysciasJSONValue: Equatable, Codable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([PolysciasJSONValue])
    case object([String: PolysciasJSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null; return }
        if let value = try? container.decode(Bool.self) { self = .bool(value); return }
        if let value = try? container.decode(Double.self) { self = .number(value); return }
        if let value = try? container.decode(String.self) { self = .string(value); return }
        if let value = try? container.decode([PolysciasJSONValue].self) { self = .array(value); return }
        self = .object(try container.decode([String: PolysciasJSONValue].self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// `value?.[key]` (only objects have properties here).
    subscript(key: String) -> PolysciasJSONValue? {
        if case .object(let object) = self { return object[key] }
        return nil
    }
}

/// Pure Swift port of the 3 Cushion score / turn / Undo rules of the shipped CueScore v1.4 Build 99 Web engine
/// (index.html): `addThreeCushionPointV1`, `switchThreeCushionPlayerV1`, `ensureThreeCushionInningV1`, `saveAndDo` +
/// `undo` (300-entry limit), `registerUndoInEventJournalV720`, `appendCommonEventV700`, `recordAnalysisEventV60`, and the
/// state effects of `checkWinner` / `goalReachedPlayer` / `isThreeCushionDrawV1` that `updateGame` applies after each step.
///
/// - Not connected to the app, the bridge or any storage. It never saves an in-progress match or a completed record:
///   in the Web engine a game end is followed by `saveCurrentMatchRecord` and an Undo across that end by
///   `removeSavedMatchRecordV100`; both stay Web-owned and are not ported (`currentGameRecordSaved` /
///   `currentGameRecordIdV100` are carried unchanged here).
/// - Input is a snapshot in the canonical form produced by the Web `snapshot()` after `restore()`. Of `restore()`'s
///   normalisation, the fallbacks of the computed sequences are ported (`restoreNormalized`, applied on entry and on every
///   Undo); its rules for the carried fields are not. Values outside the ported domain (another discipline, a player
///   other than 1/2, non-number scores, a falsy session ID, a pending break Undo) are refused (`nil`), never guessed.
/// - Parity with the Web engine is proven by `PolysciasThreeCushionParityTests` against a fixture recorded from the real
///   functions by `scripts/generate-polyscias-three-cushion-parity.mjs`.
public enum PolysciasThreeCushion {
    /// `MAX_UNDO_DEPTH_V111`.
    public static let undoLimit = 300
    /// `COMMON_EVENT_SCHEMA_VERSION_V7`.
    static let commonEventSchemaVersion: Double = 5
    static let gameType = "threeCushion"

    /// Snapshot fields this port computes. Every other field is carried unchanged.
    public static let computedFields: [String] = [
        "threeCushionStateV1", "current", "inning", "scores", "currentRun", "maxRun", "gameEnded", "gameSetDismissed", "reviewMode",
        "analysisEventsV60", "analysisEventSequenceV60", "commonEventsV7", "commonEventSequenceV7", "commonEventJournalV72",
        "commonEventJournalSequenceV72", "commonEventIdentitySequenceV72", "undoOperationSequenceV72"
    ]
    /// Fields the Web engine changes only through its completed-record save (Web-owned, not ported).
    public static let webOwnedRecordFields: [String] = ["currentGameRecordSaved", "currentGameRecordIdV100"]

    /// A `{1: x, 2: y}` number pair.
    public struct Pair: Equatable {
        public var p1: Double
        public var p2: Double
        subscript(player: Int) -> Double {
            get { player == 2 ? p2 : p1 }
            set { if player == 2 { p2 = newValue } else { p1 = newValue } }
        }
        init(p1: Double, p2: Double) { self.p1 = p1; self.p2 = p2 }
        init?(_ value: PolysciasJSONValue?) {
            guard case .object(let object)? = value, object.count == 2,
                  case .number(let p1)? = object["1"], case .number(let p2)? = object["2"] else { return nil }
            self.p1 = p1; self.p2 = p2
        }
        var json: PolysciasJSONValue { .object(["1": .number(p1), "2": .number(p2)]) }
    }

    /// One row of `threeCushionStateV1.innings`.
    public struct InningRow: Equatable {
        public var inning: Double
        public var p1: Double?
        public var p2: Double?
        public var p1Total: Double
        public var p2Total: Double
        init(inning: Double, p1: Double?, p2: Double?, p1Total: Double, p2Total: Double) {
            self.inning = inning; self.p1 = p1; self.p2 = p2; self.p1Total = p1Total; self.p2Total = p2Total
        }
        init?(_ value: PolysciasJSONValue) {
            guard case .object(let object) = value, Set(object.keys) == ["inning", "p1", "p2", "p1Total", "p2Total"],
                  case .number(let inning)? = object["inning"], case .number(let p1Total)? = object["p1Total"],
                  case .number(let p2Total)? = object["p2Total"],
                  let p1 = InningRow.optionalNumber(object["p1"]), let p2 = InningRow.optionalNumber(object["p2"]) else { return nil }
            self.init(inning: inning, p1: p1.value, p2: p2.value, p1Total: p1Total, p2Total: p2Total)
        }
        private static func optionalNumber(_ value: PolysciasJSONValue?) -> (value: Double?, ok: Bool)? {
            switch value {
            case .null?: return (nil, true)
            case .number(let number)?: return (number, true)
            default: return nil
            }
        }
        mutating func setRun(_ player: Int, _ value: Double) { if player == 2 { p2 = value } else { p1 = value } }
        mutating func setTotal(_ player: Int, _ value: Double) { if player == 2 { p2Total = value } else { p1Total = value } }
        var json: PolysciasJSONValue {
            .object(["inning": .number(inning), "p1": p1.map { .number($0) } ?? .null, "p2": p2.map { .number($0) } ?? .null,
                     "p1Total": .number(p1Total), "p2Total": .number(p2Total)])
        }
    }

    /// `threeCushionStateV1`.
    public struct TableState: Equatable {
        public var currentRun: Double
        public var currentInning: Double
        public var startingPlayer: Double
        public var completedTurns: Pair
        public var highRun: Pair
        public var innings: [InningRow]
        init?(_ value: PolysciasJSONValue?) {
            guard case .object(let object)? = value,
                  Set(object.keys) == ["currentRun", "currentInning", "startingPlayer", "completedTurns", "highRun", "innings"],
                  case .number(let currentRun)? = object["currentRun"], case .number(let currentInning)? = object["currentInning"],
                  case .number(let startingPlayer)? = object["startingPlayer"],
                  let completedTurns = Pair(object["completedTurns"]), let highRun = Pair(object["highRun"]),
                  case .array(let rows)? = object["innings"] else { return nil }
            var innings: [InningRow] = []
            for row in rows {
                guard let parsed = InningRow(row) else { return nil }
                innings.append(parsed)
            }
            self.currentRun = currentRun; self.currentInning = currentInning; self.startingPlayer = startingPlayer
            self.completedTurns = completedTurns; self.highRun = highRun; self.innings = innings
        }
        var json: PolysciasJSONValue {
            .object(["currentRun": .number(currentRun), "currentInning": .number(currentInning), "startingPlayer": .number(startingPlayer),
                     "completedTurns": completedTurns.json, "highRun": highRun.json, "innings": .array(innings.map(\.json))])
        }
    }

    /// The computed part of the game state (the fields listed in `computedFields`).
    public struct State: Equatable {
        public var table: TableState
        public var current: Int
        public var inning: Double
        public var scores: Pair
        public var currentRun: Pair
        public var maxRun: Pair
        public var gameEnded: Bool
        public var gameSetDismissed: Bool
        public var reviewMode: Bool
        public var analysisEvents: [PolysciasJSONValue]
        public var analysisEventSequence: Double
        public var commonEvents: [PolysciasJSONValue]
        public var commonEventSequence: Double
        public var journal: [PolysciasJSONValue]
        public var journalSequence: Double
        public var identitySequence: Double
        public var undoOperationSequence: Double
    }

    /// What one operation did.
    public struct StepResult: Equatable {
        /// False when the Web engine would return without changing anything (game ended, review lock, empty Undo history).
        public let applied: Bool
        /// `gameEnded` after the step.
        public let gameEnded: Bool
        /// A new `GameEnd` / `game_end` event pair was recorded by this step.
        public let gameEndRecorded: Bool
    }

    public struct Engine {
        public private(set) var state: State
        /// Read-only inputs and every field this port does not compute, carried unchanged.
        public let carried: [String: PolysciasJSONValue]
        private let goals: Pair
        private var undoStack: [State] = []
        /// The ISO time written into events (the Web engine uses `new Date().toISOString()`).
        /// Gate2 (2026-11-25): settable, so a native session can pass the current time before each operation (the Web engine
        /// reads `new Date()` inside each action). Tests keep it fixed or advance it like the Web oracle's clock.
        public var now: String
        /// Gate2 resume: the record fields `saveCurrentMatchRecord` / `dismissOfficialResultToGameV1` change (`currentGameRecordSaved`,
        /// `currentGameRecordIdV100`, `currentGameSessionIdV104`), laid over `carried` in `snapshot()`. An Undo restores the
        /// state before the end, where the record was not saved yet, so it clears this overlay (the Web `restore()` takes those fields
        /// from the Undo entry).
        public private(set) var recordOverlay: [String: PolysciasJSONValue] = [:]

        public var undoDepth: Int { undoStack.count }

        /// The rest of `startProGame()` for 3 Cushion after its assignments (PolysciasMatchStart.initialState): `match_started`, then
        /// `updateGame()` (no rack event, no break screen).
        public static func start(initial: [String: PolysciasJSONValue], now: String) -> Engine? {
            guard var engine = Engine(restoredSnapshot: initial, now: now) else { return nil }
            engine.recordAnalysisEvent(type: "match_started", details: PolysciasMatchStart.matchStartedDetails(initial))
            engine.settle()
            return engine
        }

        /// The winner `checkWinner()` would pass to the result (0 = draw at 25 innings), nil while the match goes on.
        public var checkWinnerValue: Int? { isDraw() ? 0 : goalReachedPlayer() }

        public mutating func markRecordSaved(id: PolysciasJSONValue) {
            recordOverlay["currentGameSessionIdV104"] = id
            recordOverlay["currentGameRecordSaved"] = .bool(true)
            recordOverlay["currentGameRecordIdV100"] = id
        }

        /// `dismissOfficialResultToGameV1()` (state part, after the record was removed) followed by `updateGame()`.
        public mutating func dismissResultToGame() {
            let snap = snapshot()
            if snap["currentGameRecordSaved"] == .bool(true), PolysciasThreeCushion.jsTruthy(snap["currentGameRecordIdV100"]) {
                recordOverlay["currentGameRecordSaved"] = .bool(false)
                recordOverlay["currentGameRecordIdV100"] = .null
            }
            state.gameSetDismissed = true
            state.reviewMode = true
            state.gameEnded = false
            settle()
        }

        /// - Parameter restoredSnapshot: the Web `snapshot()` taken after `restore()`.
        public init?(restoredSnapshot snapshot: [String: PolysciasJSONValue], now: String) {
            guard case .string(PolysciasThreeCushion.gameType)? = snapshot["activeGameTypeV1"],
                  snapshot["threeCushionSettingsV1"] == .object(["variant": .string("threeCushion"), "drawAt25": .bool(true)]),
                  snapshot["breakUndoRestoreV697"] == .null,
                  let table = TableState(snapshot["threeCushionStateV1"]),
                  case .number(let currentNumber)? = snapshot["current"], currentNumber == 1 || currentNumber == 2,
                  case .number(let inning)? = snapshot["inning"],
                  let scores = Pair(snapshot["scores"]), let goals = Pair(snapshot["goals"]),
                  let currentRun = Pair(snapshot["currentRun"]), let maxRun = Pair(snapshot["maxRun"]),
                  case .bool(let gameEnded)? = snapshot["gameEnded"], case .bool(let gameSetDismissed)? = snapshot["gameSetDismissed"],
                  case .bool(let reviewMode)? = snapshot["reviewMode"],
                  case .array(let analysisEvents)? = snapshot["analysisEventsV60"], case .number(let analysisSequence)? = snapshot["analysisEventSequenceV60"],
                  case .array(let commonEvents)? = snapshot["commonEventsV7"], case .number(let commonSequence)? = snapshot["commonEventSequenceV7"],
                  case .array(let journal)? = snapshot["commonEventJournalV72"], case .number(let journalSequence)? = snapshot["commonEventJournalSequenceV72"],
                  case .number(let identitySequence)? = snapshot["commonEventIdentitySequenceV72"],
                  case .number(let undoOperationSequence)? = snapshot["undoOperationSequenceV72"],
                  snapshot["rack"] != nil, snapshot["rackScores"] != nil,
                  // A falsy session ID is replaced by the Web completed-record save (`saveCurrentMatchRecord`: record ID or a
                  // random UUID). That Web-owned change is not ported, so such a state is refused instead of diverging.
                  PolysciasThreeCushion.jsTruthy(snapshot["currentGameSessionIdV104"]) else { return nil }
            var carried = snapshot
            for field in PolysciasThreeCushion.computedFields { carried.removeValue(forKey: field) }
            self.carried = carried
            self.goals = goals
            self.now = now
            // Idempotent for a snapshot that already went through the Web restore().
            self.state = PolysciasThreeCushion.restoreNormalized(State(
                table: table, current: Int(currentNumber), inning: inning, scores: scores, currentRun: currentRun, maxRun: maxRun,
                gameEnded: gameEnded, gameSetDismissed: gameSetDismissed, reviewMode: reviewMode,
                analysisEvents: analysisEvents, analysisEventSequence: analysisSequence,
                commonEvents: commonEvents, commonEventSequence: commonSequence,
                journal: journal, journalSequence: journalSequence, identitySequence: identitySequence,
                undoOperationSequence: undoOperationSequence))
        }

        // MARK: Saved Undo history and resume (full-native Gate2, 2026-11-25)

        /// Number of saved Undo states left out on resume (see `resume`).
        public private(set) var droppedUndoStates = 0
        /// Why the saved Undo import stopped early (nil when every saved state was imported).
        public private(set) var undoImportStop: String?

        /// The Undo states as complete snapshots, oldest first (what the Web engine keeps in `undoHistory`).
        public var undoHistory: [[String: PolysciasJSONValue]] {
            // Codex Review03: Undo entries are the states before each step, taken before the record was saved (steps are refused while it is
            // saved), so they keep the carried record fields; the current record overlay is not laid over them.
            undoStack.map { saved in
                var copy = self
                copy.state = saved
                copy.recordOverlay["currentGameRecordSaved"] = nil
                copy.recordOverlay["currentGameRecordIdV100"] = nil
                return copy.snapshot()
            }
        }

        /// Resume a saved match as the Web `restoreInProgressMatchV1` does: `restore(state)` (the 73-field port shared with the
        /// Pool engine), the saved Undo states (last 300), then the first render (`updateGame`). Each saved Undo state is restored
        /// the same way; one whose carried (non-computed) fields differ from the resumed state's - which this port could not put
        /// back on Undo - stops the import there, so Undo never produces a state the Web engine would not. Reported in
        /// `droppedUndoStates`.
        public static func resume(state saved: [String: PolysciasJSONValue], undoHistory: [[String: PolysciasJSONValue]], now: String) -> Engine? {
            // 3 Cushion has no break screen: a saved state with break-screen values would make the Web engine re-open one, which this
            // port does not do, so such a save is refused (r2, Codex malformed review).
            guard ["pendingBreakPlayerV61", "pendingBreakStartsNextRackV1"].allSatisfy({ !PolysciasThreeCushion.jsTruthy(saved[$0]) }),
                  let restored = PolysciasPool.restore(saved), var engine = Engine(restoredSnapshot: restored, now: now) else { return nil }
            let recent = Array(undoHistory.suffix(PolysciasThreeCushion.undoLimit))
            var kept: [State] = []
            for (offset, entry) in recent.reversed().enumerated() {
                let index = recent.count - 1 - offset
                guard let restoredEntry = PolysciasPool.restore(entry), let other = Engine(restoredSnapshot: restoredEntry, now: now) else {
                    engine.undoImportStop = "undo state \(index): outside the accepted domain"; break
                }
                // Same discipline, session and every other carried field (the port puts back only the computed fields on Undo).
                guard other.carried == engine.carried, other.goals == engine.goals else { engine.undoImportStop = "undo state \(index): other match or carried fields differ"; break }
                kept.append(other.state)
            }
            engine.undoStack = kept.reversed()
            engine.droppedUndoStates = recent.count - kept.count
            engine.settle()
            return engine
        }

        /// The complete snapshot (computed fields plus carried fields), comparable with the Web `snapshot()`.
        public func snapshot() -> [String: PolysciasJSONValue] {
            var out = carried
            for (key, value) in recordOverlay { out[key] = value }
            out["threeCushionStateV1"] = state.table.json
            out["current"] = .number(Double(state.current))
            out["inning"] = .number(state.inning)
            out["scores"] = state.scores.json
            out["currentRun"] = state.currentRun.json
            out["maxRun"] = state.maxRun.json
            out["gameEnded"] = .bool(state.gameEnded)
            out["gameSetDismissed"] = .bool(state.gameSetDismissed)
            out["reviewMode"] = .bool(state.reviewMode)
            out["analysisEventsV60"] = .array(state.analysisEvents)
            out["analysisEventSequenceV60"] = .number(state.analysisEventSequence)
            out["commonEventsV7"] = .array(state.commonEvents)
            out["commonEventSequenceV7"] = .number(state.commonEventSequence)
            out["commonEventJournalV72"] = .array(state.journal)
            out["commonEventJournalSequenceV72"] = .number(state.journalSequence)
            out["commonEventIdentitySequenceV72"] = .number(state.identitySequence)
            out["undoOperationSequenceV72"] = .number(state.undoOperationSequence)
            return out
        }

        // MARK: Operations

        /// The state effects of `checkWinner()` that `updateGame()` applies after `restore()` and after every step
        /// (rendering, the result screen and the Web record save are not part of this port).
        @discardableResult
        public mutating func settle() -> Bool {
            let goalWinner = goalReachedPlayer()
            let draw = isDraw()
            let winner: Int? = draw ? 0 : goalWinner
            guard let winner else {
                state.gameEnded = false
                state.gameSetDismissed = false
                state.reviewMode = false
                return false
            }
            if state.reviewMode || state.gameSetDismissed {
                state.gameEnded = false
                return false
            }
            let wasEnded = state.gameEnded
            let session = PolysciasThreeCushion.jsStringOrEmpty(carried["currentGameSessionIdV104"])
            let recorded = state.commonEvents.contains { event in
                event["type"] == .string("GameEnd") && PolysciasThreeCushion.jsStringOrEmpty(event["data"]?["gameSessionId"]) == session
            }
            state.gameEnded = true
            guard !wasEnded && !recorded else { return false }
            let loser: PolysciasJSONValue = winner == 0 ? .null : .number(winner == 1 ? 2 : 1)
            let details: [String: PolysciasJSONValue] = [
                "player": .number(Double(winner)), "winner": .number(Double(winner)), "loser": loser,
                "gameSessionId": carried["currentGameSessionIdV104"] ?? .null,
                "scores": .object(["1": .number(orZero(state.scores.p1)), "2": .number(orZero(state.scores.p2))]),
                "goals": .object(["1": .number(orZero(goals.p1)), "2": .number(orZero(goals.p2))]),
                "rack": carried["rack"] ?? .null, "inning": .number(state.inning),
                "reason": .string(draw ? "inning_limit_draw" : "race_target_reached")
            ]
            // recordAnalysisEventV60("game_end", details): records the GameEnd common event first, then the analysis event.
            recordAnalysisEvent(type: "game_end", details: details)
            return true
        }

        /// `addThreeCushionPointV1()` followed by `updateGame()`.
        @discardableResult
        public mutating func addPoint() -> StepResult {
            guard !state.gameEnded && !state.reviewMode else { return result(applied: false, recorded: false) }
            save()
            let player = state.current
            state.scores[player] += 1
            state.table.currentRun = orZero(state.table.currentRun) + 1
            state.table.highRun[player] = jsMax(orZero(state.table.highRun[player]), state.table.currentRun)
            let row = ensureInning()
            state.table.innings[row].setRun(player, state.table.currentRun)
            state.table.innings[row].setTotal(player, state.scores[player])
            state.currentRun[player] = state.table.currentRun
            state.maxRun[player] = jsMax(state.maxRun[player], state.currentRun[player])
            let details: [String: PolysciasJSONValue] = [
                "player": .number(Double(player)), "points": .number(1), "inning": .number(state.table.currentInning),
                "run": .number(state.table.currentRun), "total": .number(state.scores[player])
            ]
            appendCommonEvent(type: "Shot", sourceType: "carom_point", details: details)
            recordAnalysisEvent(type: "carom_point", details: details, skipCommon: true)
            if state.scores[player] >= goals[player] {
                state.table.completedTurns[player] = orZero(state.table.completedTurns[player]) + 1
            }
            return result(applied: true, recorded: settle())
        }

        /// `switchThreeCushionPlayerV1()` followed by `updateGame()`.
        @discardableResult
        public mutating func switchPlayer() -> StepResult {
            guard !state.gameEnded && !state.reviewMode else { return result(applied: false, recorded: false) }
            save()
            let from = state.current
            let to = from == 1 ? 2 : 1
            let row = ensureInning()
            state.table.innings[row].setRun(from, orZero(state.table.currentRun))
            state.table.innings[row].setTotal(from, orZero(state.scores[from]))
            state.table.completedTurns[from] = orZero(state.table.completedTurns[from]) + 1
            appendCommonEvent(type: "TurnChange", sourceType: "carom_switch", details: [
                "player": .number(Double(from)), "fromPlayer": .number(Double(from)), "toPlayer": .number(Double(to)),
                "inning": .number(state.table.currentInning), "run": .number(orZero(state.table.currentRun))
            ])
            recordAnalysisEvent(type: "player_switch", details: [
                "player": .number(Double(from)), "fromPlayer": .number(Double(from)), "toPlayer": .number(Double(to)),
                "reason": .string("carom_miss"), "inningBefore": .number(state.table.currentInning)
            ], skipCommon: true)
            state.currentRun[from] = 0
            state.table.currentRun = 0
            state.current = to
            if Double(to) == state.table.startingPlayer {
                state.table.currentInning += 1
                state.inning = state.table.currentInning
            }
            _ = ensureInning()
            return result(applied: true, recorded: settle())
        }

        /// `undo()`: restore the previous state, record the invalidated events in the journal, then `updateGame()`.
        /// The Web engine additionally removes a completed record saved after that state (`removeSavedMatchRecordV100`);
        /// that history write is Web-owned and not ported.
        @discardableResult
        public mutating func undo() -> StepResult {
            guard let previous = undoStack.popLast() else { return result(applied: false, recorded: false) }
            recordOverlay["currentGameRecordSaved"] = nil
            recordOverlay["currentGameRecordIdV100"] = nil
            let eventsBefore = state.commonEvents
            let wasReviewMode = state.reviewMode
            state = PolysciasThreeCushion.restoreNormalized(previous) // restore(state)
            registerUndo(before: eventsBefore, after: state.commonEvents)
            if wasReviewMode {
                if goalReachedPlayer() == nil && !isDraw() {
                    state.reviewMode = false; state.gameSetDismissed = false; state.gameEnded = false
                } else {
                    state.reviewMode = true; state.gameSetDismissed = true; state.gameEnded = false
                }
            }
            return result(applied: true, recorded: settle())
        }

        // MARK: Rules

        private func result(applied: Bool, recorded: Bool) -> StepResult {
            StepResult(applied: applied, gameEnded: state.gameEnded, gameEndRecorded: recorded)
        }

        /// `saveAndDo`: push the state before the action, keeping at most `undoLimit` entries.
        private mutating func save() {
            undoStack.append(state)
            if undoStack.count > PolysciasThreeCushion.undoLimit {
                undoStack.removeFirst(undoStack.count - PolysciasThreeCushion.undoLimit)
            }
        }

        /// `goalReachedPlayer()`.
        private func goalReachedPlayer() -> Int? {
            let p1Reached = state.scores.p1 >= goals.p1
            let p2Reached = state.scores.p2 >= goals.p2
            if p1Reached && !p2Reached { return 1 }
            if p2Reached && !p1Reached { return 2 }
            if !p1Reached && !p2Reached { return nil }
            if let latest = state.commonEvents.last(where: { $0["type"] == .string("Shot") && PolysciasThreeCushion.jsNumber($0["player"]) >= 1 }) {
                return PolysciasThreeCushion.jsNumber(latest["player"]) == 2 ? 2 : 1
            }
            let p1Ratio = goals.p1 > 0 ? state.scores.p1 / goals.p1 : 0
            let p2Ratio = goals.p2 > 0 ? state.scores.p2 / goals.p2 : 0
            return p2Ratio > p1Ratio ? 2 : 1
        }

        /// `isThreeCushionDrawV1()` (drawAt25 is always true after `restore()`).
        private func isDraw() -> Bool {
            orZero(state.table.completedTurns.p1) >= 25 && orZero(state.table.completedTurns.p2) >= 25 &&
                orZero(state.scores.p1) < orZero(goals.p1) && orZero(state.scores.p2) < orZero(goals.p2)
        }

        /// `ensureThreeCushionInningV1()`: index of the row of the current inning (created when missing).
        private mutating func ensureInning() -> Int {
            let number = jsMax(1, orValue(state.table.currentInning, 1))
            if let index = state.table.innings.firstIndex(where: { $0.inning == number }) { return index }
            state.table.innings.append(InningRow(inning: number, p1: nil, p2: nil, p1Total: orZero(state.scores.p1), p2Total: orZero(state.scores.p2)))
            return state.table.innings.count - 1
        }

        /// `appendCommonEventV700(type, sourceType, details)`.
        private mutating func appendCommonEvent(type: String, sourceType: String, details: [String: PolysciasJSONValue]) {
            state.commonEventSequence += 1
            state.identitySequence += 1
            let rackSource = nonNullish(details["rack"]) ?? carried["rack"]
            let inningSource = nonNullish(details["inning"]) ?? .number(state.inning)
            let playerSource = nonNullish(details["player"]) ?? .number(Double(state.current))
            let event: PolysciasJSONValue = .object([
                "id": .string("v7e\(PolysciasInProgressSnapshot.jsNumberToString(state.commonEventSequence))_u\(PolysciasInProgressSnapshot.jsNumberToString(state.identitySequence))"),
                "sequence": .number(state.commonEventSequence),
                "schemaVersion": .number(PolysciasThreeCushion.commonEventSchemaVersion),
                "type": .string(type), "sourceType": .string(sourceType), "gameType": .string(PolysciasThreeCushion.gameType),
                "occurredAt": .string(now),
                "rackNumber": .number(orValue(PolysciasThreeCushion.jsNumber(rackSource), 1)),
                "inningNumber": .number(orValue(PolysciasThreeCushion.jsNumber(inningSource), 1)),
                "player": .number(PolysciasThreeCushion.jsNumber(playerSource) == 2 ? 2 : 1),
                "data": .object(details)
            ])
            state.commonEvents.append(event)
            state.journalSequence += 1
            state.journal.append(.object(["journalSequence": .number(state.journalSequence), "status": .string("active"), "event": event]))
        }

        /// `recordAnalysisEventV60(type, details, {skipCommon})`; without skipCommon it first records the common event
        /// (`recordCommonEventV7`, whose normalisation returns these details unchanged for `game_end`).
        private mutating func recordAnalysisEvent(type: String, details: [String: PolysciasJSONValue], skipCommon: Bool = false) {
            if !skipCommon, type == "game_end" { appendCommonEvent(type: "GameEnd", sourceType: "game_end", details: details) }
            // Gate2 resume: startProGame records `match_started` (COMMON_EVENT_TYPE_MAP_V7 -> GameStart; details unchanged as for game_end).
            if !skipCommon, type == "match_started" { appendCommonEvent(type: "GameStart", sourceType: "match_started", details: details) }
            state.analysisEventSequence += 1
            let playerSource = nonNullish(details["player"]) ?? .number(Double(state.current))
            var event: [String: PolysciasJSONValue] = [
                "id": .string("e\(PolysciasInProgressSnapshot.jsNumberToString(state.analysisEventSequence))"),
                "sequence": .number(state.analysisEventSequence),
                "type": .string(type),
                "occurredAt": .string(now),
                "rack": .number(orValue(PolysciasThreeCushion.jsNumber(carried["rack"]), 1)),
                "inning": .number(orValue(state.inning, 1)),
                "player": .number(PolysciasThreeCushion.jsNumber(playerSource) == 2 ? 2 : 1),
                "scores": .object([
                    "total": .object(["1": .number(orZero(state.scores.p1)), "2": .number(orZero(state.scores.p2))]),
                    "rack": .object(["1": .number(orZero(PolysciasThreeCushion.jsNumber(carried["rackScores"]?["1"]))),
                                     "2": .number(orZero(PolysciasThreeCushion.jsNumber(carried["rackScores"]?["2"])))])
                ])
            ]
            for (key, value) in details { event[key] = value } // `...details` overrides the defaults
            state.analysisEvents.append(.object(event))
        }

        /// `registerUndoInEventJournalV720(beforeEvents, afterEvents)`.
        private mutating func registerUndo(before: [PolysciasJSONValue], after: [PolysciasJSONValue]) {
            let afterIds = after.compactMap { event -> PolysciasJSONValue? in
                guard let id = event["id"], PolysciasThreeCushion.jsTruthy(id) else { return nil }
                return id
            }
            let removed = before.filter { event in
                guard let id = event["id"], PolysciasThreeCushion.jsTruthy(id) else { return false }
                return !afterIds.contains(id)
            }
            if removed.isEmpty { return }
            state.undoOperationSequence += 1
            var pending: [PolysciasJSONValue] = [] // `new Set(removed ids)`
            for id in removed.compactMap({ $0["id"] }) where !pending.contains(id) { pending.append(id) }
            for index in state.journal.indices.reversed() {
                guard case .object(var entry) = state.journal[index], let eventId = entry["event"]?["id"],
                      let position = pending.firstIndex(of: eventId), entry["status"] == .string("active") else { continue }
                entry["status"] = .string("undone")
                entry["undoneAt"] = .string(now)
                entry["undoOperation"] = .number(state.undoOperationSequence)
                state.journal[index] = .object(entry)
                pending.remove(at: position)
                if pending.isEmpty { break }
            }
            state.journalSequence += 1
            state.journal.append(.object([
                "journalSequence": .number(state.journalSequence),
                "status": .string("audit"),
                "event": .object([
                    "id": .string("v7undo\(PolysciasInProgressSnapshot.jsNumberToString(state.undoOperationSequence))"),
                    "schemaVersion": .number(PolysciasThreeCushion.commonEventSchemaVersion),
                    "type": .string("Undo"), "sourceType": .string("undo"), "gameType": .string(PolysciasThreeCushion.gameType),
                    "occurredAt": .string(now),
                    "rackNumber": carried["rack"] ?? .null,
                    "inningNumber": .number(state.inning),
                    "player": .number(Double(state.current)),
                    "data": .object([
                        "undoOperation": .number(state.undoOperationSequence),
                        "invalidatedEventIds": .array(removed.map { $0["id"] ?? .null }),
                        "invalidatedEventTypes": .array(removed.map { $0["type"] ?? .null })
                    ])
                ])
            ]))
        }
    }

    /// What the Web `restore(state)` does to the computed fields (also on every Undo): the sequence fallbacks
    /// `Number(x) || …`, in the Web order (the identity fallback uses the restored common sequence). The other computed
    /// fields come back unchanged for the value types this port accepts (objects/arrays are JSON copies, booleans stay).
    static func restoreNormalized(_ input: State) -> State {
        var state = input
        state.analysisEventSequence = orValue(state.analysisEventSequence, Double(state.analysisEvents.count))
        state.commonEventSequence = orValue(state.commonEventSequence, Double(state.commonEvents.count))
        state.journalSequence = orValue(state.journalSequence, Double(state.journal.count))
        state.identitySequence = orValue(state.identitySequence, state.commonEventSequence)
        state.undoOperationSequence = orValue(state.undoOperationSequence, 0)
        return state
    }

    // MARK: JavaScript value rules (JSON values)

    /// `x || 0` for a number.
    static func orZero(_ value: Double) -> Double { orValue(value, 0) }
    /// `x || fallback` for a number (0 and NaN are falsy).
    static func orValue(_ value: Double, _ fallback: Double) -> Double { value == 0 || value.isNaN ? fallback : value }
    /// `Math.max(a, b)`.
    static func jsMax(_ a: Double, _ b: Double) -> Double {
        if a.isNaN || b.isNaN { return .nan }
        return a > b ? a : (b > a ? b : (a == 0 && b == 0 ? (a.sign == .plus ? a : b) : b))
    }
    /// The value unless it is null or missing (`??`).
    static func nonNullish(_ value: PolysciasJSONValue?) -> PolysciasJSONValue? {
        guard let value, value != .null else { return nil }
        return value
    }

    /// ECMAScript `ToBoolean` (missing = undefined).
    static func jsTruthy(_ value: PolysciasJSONValue?) -> Bool {
        switch value {
        case nil, .null?: return false
        case .bool(let bool)?: return bool
        case .number(let number)?: return !(number == 0 || number.isNaN)
        case .string(let string)?: return !string.isEmpty
        case .array?, .object?: return true
        }
    }

    /// ECMAScript `Number(value)` (missing = undefined = NaN).
    static func jsNumber(_ value: PolysciasJSONValue?) -> Double {
        switch value {
        case nil: return .nan
        case .null?: return 0
        case .bool(let bool)?: return bool ? 1 : 0
        case .number(let number)?: return number
        case .string(let string)?: return PolysciasInProgressSnapshot.stringToNumber(string)
        case .array(let array)?: return PolysciasInProgressSnapshot.stringToNumber(jsString(.array(array)))
        case .object?: return .nan
        }
    }

    /// ECMAScript `String(value)` for JSON values.
    static func jsString(_ value: PolysciasJSONValue) -> String {
        switch value {
        case .null: return "null"
        case .bool(let bool): return bool ? "true" : "false"
        case .number(let number): return PolysciasInProgressSnapshot.jsNumberToString(number)
        case .string(let string): return string
        case .array(let array): return array.map { $0 == .null ? "" : jsString($0) }.joined(separator: ",")
        case .object: return "[object Object]"
        }
    }

    /// `String(value || "")`.
    static func jsStringOrEmpty(_ value: PolysciasJSONValue?) -> String {
        guard let value, jsTruthy(value) else { return "" }
        return jsString(value)
    }
}
