import Foundation

/// Pure Swift port of the pocket-ball score / turn / Undo rules of the shipped CueScore v1.4 Build 99 Web engine
/// (index.html), shared by the pocket-ball disciplines. Enabled disciplines grow one Gate at a time (NP3: Rotation,
/// NP4: 14-1, NP5: 9-Ball and 10-Ball, NP6: JPA 9-Ball).
///
/// - State is held in exactly the shape of the Web `snapshot()` (73 fields as JSON values), so every field can be compared
///   with the Web engine key by key; the rules themselves are implemented here in Swift.
/// - `restore()` is ported for all fields (including the reset of the break prompt that `restore()` ends with), and it is
///   applied on entry and on every Undo, as in the Web engine.
/// - Not connected to the app, the bridge or any storage. It never writes an in-progress save, a completed record or the
///   history: after a game end the Web engine saves the completed record (`saveCurrentMatchRecord`) and an Undo across that
///   end removes it (`removeSavedMatchRecordV100`); both stay Web-owned. `currentGameRecordSaved` /
///   `currentGameRecordIdV100` are therefore not computed here.
/// - Values outside the ported domain are refused (`nil`), never guessed: another discipline, a player other than 1/2,
///   non-number scores, used balls outside 1...ballCount, a falsy session ID or start time (the Web `restore()` would take
///   them from the previous match), an open push-out window or a pending break Undo.
/// - The Undo history starts empty: a persisted `undoHistory` is not loaded. Event times use the fixed `now`.
public enum PolysciasPool {
    public enum Discipline: String, CaseIterable {
        case rotation
        case straightPool
        case eightBall
        case nineBall
        case tenBall
        case jpa9Ball
    }

    /// `MAX_UNDO_DEPTH_V111`.
    public static let undoLimit = 300
    /// Fields only the Web completed-record save changes (not ported).
    public static let webOwnedRecordFields: [String] = ["currentGameRecordSaved", "currentGameRecordIdV100"]
    /// The 73 fields of the Web `snapshot()`.
    public static let snapshotKeys: [String] = [
        "activeGameTypeV1", "jpa9SkillLevelsV1", "deadBallsV1", "jpaLastPocketV1", "jpaDeadEventsV1", "nineBallSettingsV1", "nineBallStateV1",
        "tenBallSettingsV1", "tenBallStateV1", "rotationStateV1", "straightPoolSettingsV1", "straightPoolStateV1", "threeCushionSettingsV1",
        "threeCushionStateV1", "current", "startingPlayer", "goals", "rack", "inning", "scores", "rackScores", "breakCount", "currentRun", "maxRun",
        "safety", "fouls", "misses", "usedBalls", "rows", "rackEnded", "foulLocked", "forceNewRow", "gameEnded", "gameSetDismissed", "reviewMode",
        "nextBreakPlayer", "currentGameRecordSaved", "currentGameRecordIdV100", "currentGameSessionIdV104", "currentGameStartedAt", "playerNames",
        "selectedRegisteredPlayer", "currentMatchCategoryV38", "currentMatchSeasonV38", "recordingModeV611", "currentGameReflectionV840",
        "currentPlayerReflectionsV841", "analysisEventsV60", "analysisEventSequenceV60", "commonEventsV7", "commonEventSequenceV7",
        "commonEventJournalV72", "commonEventJournalSequenceV72", "commonEventIdentitySequenceV72", "undoOperationSequenceV72",
        "pendingBreakPlayerV61", "pendingBreakRackV61", "pendingBreakResultV695", "pendingBreakPushOutV695", "pendingBreakBallsV696",
        "pendingBreakNoInV702", "pendingBreakPreFoulV1", "pendingBreakScratchV696", "pendingBreakIllegalV696", "pendingSafetyV62",
        "pendingFoulV63", "turnLockReasonV62", "pushOutStateV730", "pushOutInputBallsV730", "pushOutInputScratchV730", "breakUndoRestoreV697",
        "pendingBreakStartsNextRackV1", "rackBreakPromptQueuedV1"
    ]

    /// The parts of `BILLIARD_RULES[...]` the ported functions read.
    struct Rule {
        let id: String
        let ballCount: Double
        let safetyRequiresTurnChange: Bool
        let foulRequiresTurnChange: Bool
    }

    static func rule(_ discipline: Discipline) -> Rule {
        switch discipline {
        case .rotation: return Rule(id: "rotation", ballCount: 15, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        case .straightPool: return Rule(id: "straightPool", ballCount: 15, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        case .eightBall: return Rule(id: "eightBall", ballCount: 15, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        case .nineBall: return Rule(id: "nineBall", ballCount: 9, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        case .tenBall: return Rule(id: "tenBall", ballCount: 10, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        case .jpa9Ball: return Rule(id: "jpa9Ball", ballCount: 9, safetyRequiresTurnChange: true, foulRequiresTurnChange: true)
        }
    }

    /// `COMMON_EVENT_TYPE_MAP_V7`.
    static let commonEventTypes: [String: String] = [
        "match_started": "GameStart", "rack_started": "RackStart", "break_result": "Break", "ball_pocketed": "Shot", "safety": "Safety",
        "foul": "Foul", "player_switch": "TurnChange", "rack_end": "RackEnd", "game_end": "GameEnd", "push_out": "PushOut"
    ]

    public struct StepResult: Equatable {
        /// False when the Web engine would return without changing anything.
        public let applied: Bool
        public let gameEnded: Bool
        public let gameEndRecorded: Bool
    }

    public struct Engine {
        public let discipline: Discipline
        /// The complete state in the shape of the Web `snapshot()`.
        public private(set) var state: [String: PolysciasJSONValue]
        private var undoStack: [[String: PolysciasJSONValue]] = []
        /// The ISO time written into events (fixed; the Web engine uses the current time).
        /// Gate2 (2026-11-25): settable, so a native session can pass the current time before each operation (the Web engine
        /// reads `new Date()` inside each action). Tests keep it fixed or advance it like the Web oracle's clock.
        public var now: String
        private let rule: Rule

        public var undoDepth: Int { undoStack.count }

        /// - Parameter snapshot: a complete Web snapshot (73 fields); `restore()` is applied to it here.
        public init?(snapshot: [String: PolysciasJSONValue], now: String) {
            guard let restored = PolysciasPool.restore(snapshot),
                  case .string(let type)? = restored["activeGameTypeV1"], let discipline = Discipline(rawValue: type),
                  PolysciasPool.isInDomain(restored, discipline: discipline) else { return nil }
            self.discipline = discipline
            self.rule = PolysciasPool.rule(discipline)
            self.state = restored
            self.now = now
        }

        public func snapshot() -> [String: PolysciasJSONValue] { state }

        // MARK: Saved Undo history (full-native Gate2, 2026-11-25)

        /// The Undo states, oldest first (what the Web engine keeps in `undoHistory`).
        public var undoHistory: [[String: PolysciasJSONValue]] { undoStack }

        /// Resume a saved match exactly as the Web `restoreInProgressMatchV1` does (Gate2, 2026-11-25): `restore(state)`, the saved
        /// Undo states (last 300), the first render (`updateGame`), then - when the save was taken with the break screen open on a
        /// rack that is not finished - the break screen re-opened from the saved values through `restoreBreakPromptFromUndoV697`,
        /// keeping the saved `pendingBreakNoInV702`. Returns nil for a save outside the accepted domain.
        public static func resume(state saved: [String: PolysciasJSONValue], undoHistory: [[String: PolysciasJSONValue]], now: String) -> Engine? {
            guard case .string(let type)? = saved["activeGameTypeV1"], let discipline = Discipline(rawValue: type),
                  PolysciasPool.savedBreakScreenInDomain(saved, ballCount: PolysciasPool.rule(discipline).ballCount),
                  var engine = Engine(snapshot: saved, undoHistory: undoHistory, now: now) else { return nil }
            engine.settle()
            func present(_ key: String) -> Bool { if let value = saved[key], value != .null { return true }; return false }
            if present("pendingBreakPlayerV61") && !PolysciasThreeCushion.jsTruthy(saved["pendingBreakStartsNextRackV1"]) && !PolysciasThreeCushion.jsTruthy(saved["rackEnded"]) {
                engine.restoreBreakPromptFromUndo(.object([
                    "player": saved["pendingBreakPlayerV61"] ?? .null, "rackNumber": saved["pendingBreakRackV61"] ?? .null,
                    "pocketedBalls": PolysciasThreeCushion.jsTruthy(saved["pendingBreakBallsV696"]) ? (saved["pendingBreakBallsV696"] ?? .array([])) : .array([]),
                    "noIn": saved["pendingBreakNoInV702"] ?? .null, "preBreakFoul": saved["pendingBreakPreFoulV1"] ?? .null,
                    "scratch": saved["pendingBreakScratchV696"] ?? .null, "illegalBreak": saved["pendingBreakIllegalV696"] ?? .null,
                    "pushOut": saved["pendingBreakPushOutV695"] ?? .null
                ]))
                engine.state["pendingBreakNoInV702"] = .bool(PolysciasThreeCushion.jsTruthy(saved["pendingBreakNoInV702"])) // unconditional in the Web code
            }
            return engine
        }

        /// Why the saved Undo import stopped early (nil when every saved state was imported).
        public private(set) var undoImportStop: String?

        /// Number of saved Undo states that were not imported because they could not be restored (see `init(snapshot:undoHistory:now:)`).
        public private(set) var droppedUndoStates = 0

        /// Resume with a saved Undo history (the Web `restoreInProgressMatchV1`: `restore(payload.state)`, then
        /// `undoHistory = payload.undoHistory.slice(-300)`; each entry is restored when it is popped).
        /// The Web engine does not check the entries; a broken entry would throw when Undo reaches it. Here the newest entries that
        /// restore are kept and the import stops at the first one that does not, so Undo never steps into a state that cannot be
        /// restored. How many were left out is reported in `droppedUndoStates`.
        public init?(snapshot: [String: PolysciasJSONValue], undoHistory: [[String: PolysciasJSONValue]], now: String) {
            self.init(snapshot: snapshot, now: now)
            let recent = Array(undoHistory.suffix(PolysciasPool.undoLimit))
            var kept: [[String: PolysciasJSONValue]] = []
            // r2 (Codex malformed review): every saved Undo state must be a state of THIS match - restorable, inside the accepted
            // domain, the same discipline and the same session - before Undo may step into it. The import stops at the first one
            // that is not (newer valid states are kept) and says why in `undoImportStop`; nothing invalid is imported.
            for (offset, entry) in recent.reversed().enumerated() {
                guard let restoredEntry = PolysciasPool.restore(entry) else { undoImportStop = "undo state \(recent.count - 1 - offset): not restorable"; break }
                guard restoredEntry["activeGameTypeV1"] == .string(discipline.rawValue) else { undoImportStop = "undo state \(recent.count - 1 - offset): other discipline"; break }
                guard restoredEntry["currentGameSessionIdV104"] == state["currentGameSessionIdV104"] else { undoImportStop = "undo state \(recent.count - 1 - offset): other session"; break }
                guard PolysciasPool.isInDomain(restoredEntry, discipline: discipline) else { undoImportStop = "undo state \(recent.count - 1 - offset): outside the accepted domain"; break }
                kept.append(entry)
            }
            undoStack = kept.reversed()
            droppedUndoStates = recent.count - kept.count // entries beyond 300 are the normal Web limit, not counted
        }

        // MARK: Operations

        /// `pocketBall(number)`.
        @discardableResult
        public mutating func pocket(_ ball: Int) -> StepResult {
            recordPocket(ball, assignGroup: true)
        }

        private mutating func recordPocket(_ ball: Int, assignGroup: Bool) -> StepResult {
            if discipline == .eightBall && (ball == 8 || breakScreenOpen) { return result(false, false) }
            guard ball >= 1, Double(ball) <= rule.ballCount else { return result(false, false) }
            let number = Double(ball)
            guard !bool("gameEnded"), !bool("rackEnded"), !bool("foulLocked"), !bool("reviewMode"), !hasUsedBall(number) else { return result(false, false) }
            if pushOutStage == .string("available") { clearPushOutWindow() } // before saveAndDo, as in the Web engine
            save()
            let player = current
            if discipline == .eightBall && !assignGroup {
                addUsedBall(number)
                addItemToCurrent(.number(number))
                recordAnalysisEvent("incidental_ball", ["player": .number(Double(player)), "ball": .number(number)])
                return result(true, settle())
            }
            if discipline == .eightBall && lowPlayer == nil {
                setNested([rackStateKey, "lowPlayer"], .number(Double(ball < 8 ? player : 3 - player)))
            }
            let points = ballPoints(number) // activeBallPointsV1
            let jpaBefore: PolysciasJSONValue? = discipline == .jpa9Ball ? .object([
                "score": .number(PolysciasThreeCushion.orZero(pair("scores", player))), "rackScore": .number(PolysciasThreeCushion.orZero(pair("rackScores", player))),
                "run": .number(PolysciasThreeCushion.orZero(pair("currentRun", player))), "maxRun": .number(PolysciasThreeCushion.orZero(pair("maxRun", player)))
            ]) : nil
            if let pending = object("pendingSafetyV62"), pending["opponent"] == .number(Double(player)) {
                resolvePendingSafety(outcome: "failed", causedBy: "opponent_scored", actor: player)
            }
            if let pending = object("pendingFoulV63"), pending["opponent"] == .number(Double(player)) {
                resolvePendingFoul(outcome: "opponent_scored", causedBy: "ball_pocketed", actor: player, pointsAllowed: points)
            }
            setPair("scores", player, pair("scores", player) + points)
            setPair("rackScores", player, pair("rackScores", player) + points)
            setPair("currentRun", player, pair("currentRun", player) + (isRackGame ? 1 : points))
            if pair("currentRun", player) > pair("maxRun", player) { setPair("maxRun", player, pair("currentRun", player)) }
            addUsedBall(number)
            if isRackGame {
                setNested([rackStateKey, "consecutiveFouls", String(player)], .number(0))
                setNested([rackStateKey, "ballInHandFor"], .null)
            } else if discipline == .rotation {
                setNested(["rotationStateV1", "consecutiveFouls", String(player)], .number(0))
            }
            addItemToCurrent(.number(number))
            recordAnalysisEvent("ball_pocketed", [
                "player": .number(Double(player)), "ball": .number(number), "points": .number(points),
                "rackPocketCount": .number(Double(usedBallCount)), "runAfter": .number(pair("currentRun", player))
            ])
            if let jpaBefore {
                // jpaLastPocketV1: the only ball that "dead" can still take back.
                let rows = array("rows")
                let side = player == 1 ? "p1" : "p2"
                let sideLength: Double = { if case .array(let items)? = rows.last?[side] { return Double(items.count) }; return .nan }()
                state["jpaLastPocketV1"] = .object([
                    "ball": .number(number), "player": .number(Double(player)), "rack": .number(PolysciasThreeCushion.jsNumber(state["rack"])),
                    "inning": .number(PolysciasThreeCushion.jsNumber(state["inning"])), "rowIndex": .number(Double(rows.count - 1)),
                    "itemIndex": .number(max(0, PolysciasThreeCushion.orValue(sideLength, 1) - 1)), "side": .string(side), "dead": .bool(false), "before": jpaBefore
                ])
            }
            if discipline == .nineBall && number == 9 {
                completeRack(winner: player, reason: "legalNine", details: ["ballNumber": .number(9), "source": .string("normal_shot")])
            } else if discipline == .tenBall && number == 10 {
                if usedBallCount >= 10 {
                    completeRack(winner: player, reason: "legalTen", details: ["ballNumber": .number(10), "source": .string("simple_shot")])
                } else {
                    spotTenBall(reason: "early_ten", player: player)
                }
            } else if discipline == .straightPool {
                setNested(["straightPoolStateV1", "consecutiveFouls", String(player)], .number(0))
                straightPoolSpotAndMaybeRerack(shooter: player)
            } else if (discipline == .jpa9Ball && number == 9) || Double(usedBallCount) >= rule.ballCount {
                state["rackEnded"] = .bool(true)
                state["foulLocked"] = .bool(false)
                state["nextBreakPlayer"] = .number(Double(player))
            }
            return result(true, settle())
        }

        public var lowPlayer: Int? {
            guard case .number(let slot)? = state["eightBallState"]?["lowPlayer"] else { return nil }
            return Int(exactly: slot)
        }

        public func eightRemaining(for player: Int) -> Int? {
            guard let lowPlayer else { return nil }
            return (lowPlayer == player ? 1...7 : 9...15).filter { !hasUsedBall(Double($0)) }.count
        }

        public var lastOwnBallJustEntered: Bool {
            guard eightRemaining(for: current) == 0, let previous = undoStack.last,
                  previous["current"] == state["current"], previous["rack"] == state["rack"],
                  case .array(let used)? = previous["usedBalls"] else { return false }
            let group = lowPlayer == current ? 1...7 : 9...15
            return group.contains { !used.contains(.number(Double($0))) }
        }

        public enum EightFinish: String, Equatable {
            case called, early, sameShot, wrongPocket, foul, offTable
            public var label: String {
                switch self {
                case .called: return "⑧入球"
                case .early: return "⑧早入れ"
                case .sameShot: return "最後の球と⑧が同時"
                case .wrongPocket: return "⑧指定外ポケット"
                case .foul: return "⑧入球とファウル"
                case .offTable: return "⑧場外"
                }
            }
        }

        public var canCallEight: Bool {
            if let remaining = eightRemaining(for: current) { return remaining == 0 }
            return (1...7).allSatisfy { hasUsedBall(Double($0)) } || (9...15).allSatisfy { hasUsedBall(Double($0)) }
        }

        public mutating func finishEight(_ finish: EightFinish) -> StepResult {
            guard discipline == .eightBall, !breakScreenOpen, !bool("gameEnded"), !bool("rackEnded"),
                  !bool("foulLocked"), !bool("reviewMode"), !hasUsedBall(8),
                  finish != .called || canCallEight,
                  finish != .early || !canCallEight,
                  finish != .sameShot || lastOwnBallJustEntered else { return result(false, false) }
            save()
            let winner = finish == .called ? current : 3 - current
            addUsedBall(8)
            addItemToCurrent(.number(8))
            addItemToCurrent(.string(finish.label))
            let name = PolysciasThreeCushion.jsStringOrEmpty(state["playerNames"]?[String(winner)])
            addItemToCurrent(.string("\(name) 獲得"))
            if finish == .foul || finish == .offTable {
                setPair("fouls", current, pair("fouls", current) + 1)
                recordAnalysisEvent("foul", ["player": .number(Double(current)), "foulType": .string(finish.rawValue)])
            }
            if finish == .called { recordAnalysisEvent("ball_pocketed", ["player": .number(Double(current)), "ball": .number(8), "points": .number(0)]) }
            completeRack(winner: winner, reason: finish.rawValue, details: ["ballNumber": .number(8), "shooter": .number(Double(current))])
            return result(true, settle())
        }

        public mutating func incidentalEightBall(_ ball: Int) -> StepResult {
            guard discipline == .eightBall else { return result(false, false) }
            return recordPocket(ball, assignGroup: false)
        }

        // MARK: JPA 9-Ball dead ball

        /// `canMarkJPADeadV1()`.
        private var canMarkJPADead: Bool {
            guard discipline == .jpa9Ball, let target = object("jpaLastPocketV1"), !PolysciasThreeCushion.jsTruthy(target["dead"]) else { return false }
            let ball = PolysciasThreeCushion.jsNumber(target["ball"])
            return ball >= 1 && ball <= 8 && PolysciasThreeCushion.jsNumber(target["player"]) == number("current")
                && PolysciasThreeCushion.jsNumber(target["rack"]) == PolysciasThreeCushion.jsNumber(state["rack"])
                && PolysciasThreeCushion.jsNumber(target["inning"]) == PolysciasThreeCushion.jsNumber(state["inning"])
                && hasUsedBall(ball) && !array("deadBallsV1").contains(.number(ball))
        }

        /// `markLastJPA9BallDeadV1()`: the last pocketed ball (1-8) of the current player in this rack and inning becomes
        /// dead: score, rack score, run and high run go back to the values before that pocket, the log item and the matching
        /// Shot / analysis events are rewritten, and a DeadBall event is added.
        @discardableResult
        public mutating func markJPADead() -> StepResult {
            guard canMarkJPADead, !bool("gameEnded"), !bool("rackEnded"), !bool("reviewMode"), let target = object("jpaLastPocketV1") else { return result(false, false) }
            save()
            let ball = PolysciasThreeCushion.jsNumber(target["ball"])
            let player = PolysciasThreeCushion.jsNumber(target["player"]) == 2 ? 2 : 1
            let before = target["before"] ?? .object([:])
            setPair("scores", player, PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(before["score"])))
            setPair("rackScores", player, PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(before["rackScore"])))
            setPair("currentRun", player, PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(before["run"])))
            setPair("maxRun", player, PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(before["maxRun"])))
            if !array("deadBallsV1").contains(.number(ball)) { state["deadBallsV1"] = .array(array("deadBallsV1") + [.number(ball)]) }
            let rowIndex = Int(exactly: PolysciasThreeCushion.jsNumber(target["rowIndex"])) ?? -1
            let itemIndex = Int(exactly: PolysciasThreeCushion.jsNumber(target["itemIndex"])) ?? -1
            if case .string(let side)? = target["side"] {
                mutateRow(rowIndex, side) { items in
                    if items.indices.contains(itemIndex), PolysciasThreeCushion.jsNumber(items[itemIndex]) == ball {
                        items[itemIndex] = .object(["type": .string("jpa_dead"), "ball": .number(ball)])
                    }
                }
            }
            let rack = PolysciasThreeCushion.jsNumber(state["rack"])
            var analysis = array("analysisEventsV60")
            if let index = analysis.indices.last(where: { i in
                let e = analysis[i]
                return e["type"] == .string("ball_pocketed") && !PolysciasThreeCushion.jsTruthy(e["dead"]) && PolysciasThreeCushion.jsNumber(e["player"]) == Double(player)
                    && PolysciasThreeCushion.jsNumber(e["ball"]) == ball && PolysciasThreeCushion.jsNumber(e["rack"]) == rack
            }), case .object(var event) = analysis[index] {
                event["points"] = .number(0); event["dead"] = .bool(true)
                event["scores"] = .object([
                    "total": .object(["1": .number(PolysciasThreeCushion.orZero(pair("scores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("scores", 2)))]),
                    "rack": .object(["1": .number(PolysciasThreeCushion.orZero(pair("rackScores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("rackScores", 2)))])
                ])
                analysis[index] = .object(event)
                state["analysisEventsV60"] = .array(analysis)
            }
            var common = array("commonEventsV7")
            if let index = common.indices.last(where: { i in
                let e = common[i]
                return e["sourceType"] == .string("ball_pocketed") && !PolysciasThreeCushion.jsTruthy(e["data"]?["dead"]) && PolysciasThreeCushion.jsNumber(e["player"]) == Double(player)
                    && PolysciasThreeCushion.jsNumber(e["data"]?["ball"]) == ball && PolysciasThreeCushion.jsNumber(e["rackNumber"]) == rack
            }), case .object(var event) = common[index], case .object(var data)? = event["data"] {
                data["points"] = .number(0); data["dead"] = .bool(true); data["scoreAfter"] = .number(PolysciasThreeCushion.orZero(pair("scores", player)))
                event["data"] = .object(data)
                common[index] = .object(event)
                state["commonEventsV7"] = .array(common)
            }
            let deadEvent: [String: PolysciasJSONValue] = [
                "player": .number(Double(player)), "ball": .number(ball), "rack": .number(rack), "inning": .number(PolysciasThreeCushion.jsNumber(state["inning"])),
                "points": .number(0), "at": .string(now)
            ]
            state["jpaDeadEventsV1"] = .array(array("jpaDeadEventsV1") + [.object(deadEvent)])
            appendCommonEvent("DeadBall", "ball_dead", deadEvent)
            recordAnalysisEvent("ball_dead", deadEvent, skipCommon: true)
            var marked = target; marked["dead"] = .bool(true)
            state["jpaLastPocketV1"] = .object(marked)
            return result(true, settle())
        }

        /// `switchPlayer()`.
        @discardableResult
        public mutating func switchPlayer() -> StepResult {
            guard !bool("gameEnded"), !bool("rackEnded"), !bool("reviewMode") else { return result(false, false) }
            save()
            _ = ensureCurrentRow()
            let from = current
            let to = from == 1 ? 2 : 1
            // `const lockedReasonV62 = turnLockReasonV62; const switchReasonV62 = lockedReasonV62 || "miss";`
            let isLocked = PolysciasThreeCushion.jsTruthy(state["turnLockReasonV62"])
            let reason: PolysciasJSONValue = isLocked ? state["turnLockReasonV62"]! : .string("miss")
            if !isLocked, isRackGame {
                setNested([rackStateKey, "consecutiveFouls", String(from)], .number(0))
                setNested([rackStateKey, "ballInHandFor"], .null)
            }
            if !isLocked, discipline == .rotation { setNested(["rotationStateV1", "consecutiveFouls", String(from)], .number(0)) }
            if !isLocked, discipline == .straightPool { setNested(["straightPoolStateV1", "consecutiveFouls", String(from)], .number(0)) }
            if !isLocked, pushOutStage == .string("available") { clearPushOutWindow() }
            if !isLocked { setPair("misses", from, pair("misses", from) + 1) }
            if !isLocked, let pending = object("pendingSafetyV62"), pending["opponent"] == .number(Double(from)) {
                resolvePendingSafety(outcome: "success", causedBy: "opponent_missed", actor: from)
            }
            if !isLocked, let pending = object("pendingFoulV63"), pending["opponent"] == .number(Double(from)) {
                resolvePendingFoul(outcome: "no_score", causedBy: "opponent_missed", actor: from, pointsAllowed: 0)
            }
            let inning = number("inning")
            let startingPlayer = number("startingPlayer")
            recordAnalysisEvent("player_switch", [
                "player": .number(Double(from)), "fromPlayer": .number(Double(from)), "toPlayer": .number(Double(to)), "reason": reason,
                "countsAsMiss": .bool(reason == .string("miss")), "inningBefore": .number(inning),
                "inningAfter": .number(inning + (Double(to) == startingPlayer ? 1 : 0)), "runBeforeEnd": .number(pair("currentRun", from))
            ])
            endCurrentRun(from)
            state["current"] = .number(Double(to))
            state["foulLocked"] = .bool(false)
            state["turnLockReasonV62"] = .null
            makeWaitingPushOutAvailable()
            if Double(to) == startingPlayer {
                state["inning"] = .number(number("inning") + 1)
                state["forceNewRow"] = .bool(true)
            }
            return result(true, settle())
        }

        /// `safetyEvent()`.
        @discardableResult
        public mutating func safety() -> StepResult {
            guard !bool("gameEnded"), !bool("rackEnded"), !bool("foulLocked"), !bool("reviewMode") else { return result(false, false) }
            if pushOutStage == .string("available") { clearPushOutWindow() } // before saveAndDo, as in the Web engine
            save()
            let player = current
            if let pending = object("pendingSafetyV62"), pending["opponent"] == .number(Double(player)) {
                resolvePendingSafety(outcome: "success", causedBy: "opponent_safety", actor: player)
            }
            if let pending = object("pendingFoulV63"), pending["opponent"] == .number(Double(player)) {
                resolvePendingFoul(outcome: "no_score", causedBy: "opponent_safety", actor: player, pointsAllowed: 0)
            }
            setPair("safety", player, pair("safety", player) + 1)
            addItemToCurrent(.string("S"))
            recordAnalysisEvent("safety", [
                "player": .number(Double(player)),
                "result": .string(isDetailRecording ? "pending_auto_judgement" : "unclassified"),
                "runBeforeEnd": .number(pair("currentRun", player))
            ])
            if isDetailRecording {
                state["pendingSafetyV62"] = .object(["player": .number(Double(player)), "opponent": .number(Double(player == 1 ? 2 : 1)),
                                                     "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null])
            }
            endCurrentRun(player)
            if discipline == .rotation { setNested(["rotationStateV1", "consecutiveFouls", String(player)], .number(0)) }
            if isRackGame {
                setNested([rackStateKey, "consecutiveFouls", String(player)], .number(0))
                setNested([rackStateKey, "ballInHandFor"], .null)
            }
            if discipline == .straightPool { setNested(["straightPoolStateV1", "consecutiveFouls", String(player)], .number(0)) }
            beginManualTurnChange("safety")
            return result(true, settle())
        }

        /// `foulEvent()`.
        @discardableResult
        public mutating func foul() -> StepResult {
            guard !bool("gameEnded"), !bool("rackEnded"), !bool("foulLocked"), !bool("reviewMode") else { return result(false, false) }
            if pushOutStage == .string("available") { clearPushOutWindow() } // before saveAndDo, as in the Web engine
            save()
            let player = current
            if let pending = object("pendingSafetyV62"), pending["opponent"] == .number(Double(player)) {
                resolvePendingSafety(outcome: "success", causedBy: "opponent_foul", actor: player)
            }
            if let pending = object("pendingFoulV63"), pending["opponent"] == .number(Double(player)) {
                resolvePendingFoul(outcome: "no_score", causedBy: "opponent_foul", actor: player, pointsAllowed: 0)
            }
            setPair("fouls", player, pair("fouls", player) + 1)
            addItemToCurrent(.string("F"))
            let pocketed = Double(usedBallCount)
            recordAnalysisEvent("foul", [
                "player": .number(Double(player)), "foulType": .string("unspecified"), "phase": .string(foulPhase()),
                "scoreSituation": .string(scoreSituation(player)), "ballsPocketedInRack": .number(pocketed),
                "ballsRemainingInRack": .number(max(0, rule.ballCount - pocketed)), "runBeforeEnd": .number(pair("currentRun", player))
            ])
            let opponent = player == 1 ? 2 : 1
            state["pendingFoulV63"] = .object([
                "player": .number(Double(player)), "opponent": .number(Double(opponent)), "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null,
                "scoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", player))),
                "opponentScoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", opponent)))
            ])
            endCurrentRun(player)
            switch discipline {
            case .rotation:
                incrementRotationFoul(player)
                beginManualTurnChange("foul")
            case .straightPool:
                straightPoolFoul(player)
            case .nineBall, .tenBall:
                rackGameFoul(player)
            case .eightBall, .jpa9Ball:
                beginManualTurnChange("foul")
            }
            return result(true, settle())
        }

        // MARK: Push-out (9-Ball / 10-Ball, potential path)

        /// Synthetic live context: sets the 9/10-Ball setting `pushOut`. The shipped app fixes it to false at match start,
        /// on settings load and in `restore()` (which this port keeps), so push-out is unreachable from the normal UI; this
        /// input exists only to compare the push-out functions with the Web engine. It adds no Undo entry, and every
        /// Undo turns it off again through `restore()`, as in the Web engine.
        @discardableResult
        public mutating func setPushOutContext(enabled: Bool) -> Bool {
            guard isRackGame else { return false }
            setNested([rackSettingsKey, "pushOut"], .bool(enabled))
            return true
        }

        private var pushOutStage: PolysciasJSONValue? { state["pushOutStateV730"]?["stage"] }
        /// `isNineBallPushOutEnabledV1() && rule.pushOut.enabled` (the rule enables it for 9/10-Ball).
        private var isPushOutEnabled: Bool { discipline != .eightBall && isRackGame && state[rackSettingsKey]?["pushOut"] != .bool(false) }

        /// `isPushOutAvailableV730()`.
        private var isPushOutAvailable: Bool {
            guard isPushOutEnabled, pushOutStage == .string("available"), let window = object("pushOutStateV730") else { return false }
            return PolysciasThreeCushion.jsNumber(window["executor"]) == Double(current) && PolysciasThreeCushion.jsNumber(window["rack"]) == PolysciasThreeCushion.jsNumber(state["rack"])
                && !bool("rackEnded") && !bool("foulLocked") && !bool("gameEnded") && !bool("reviewMode")
        }

        /// `clearPushOutWindowV730()` (state part).
        private mutating func clearPushOutWindow() {
            state["pushOutStateV730"] = .null
            state["pushOutInputBallsV730"] = .array([])
            state["pushOutInputScratchV730"] = .bool(false)
        }

        /// `if (pushOutStateV730?.stage === "waiting_turn_change" && Number(pushOutStateV730.executor) === Number(current)) stage = "available"`.
        private mutating func makeWaitingPushOutAvailable() {
            guard pushOutStage == .string("waiting_turn_change"), let window = object("pushOutStateV730"),
                  PolysciasThreeCushion.jsNumber(window["executor"]) == Double(current) else { return }
            setNested(["pushOutStateV730", "stage"], .string("available"))
        }

        /// `openPushOutV730()` (state part): clears the push-out input when the window is available.
        @discardableResult
        public mutating func openPushOut() -> Bool {
            guard isPushOutAvailable else { return false }
            state["pushOutInputBallsV730"] = .array([])
            state["pushOutInputScratchV730"] = .bool(false)
            return true
        }

        /// `confirmPushOutV730()` with the push-out screen input (`pushOutInputBallsV730`, scratch) given as input.
        /// When the window is not available the Web engine clears it (state changes, no Undo entry; `applied` is false).
        @discardableResult
        public mutating func confirmPushOut(balls: [Int], scratch: Bool) -> StepResult {
            guard isRackGame else { return result(false, false) }
            var input: [PolysciasJSONValue] = []
            for ball in balls where !input.contains(.number(Double(ball))) { input.append(.number(Double(ball))) }
            state["pushOutInputBallsV730"] = .array(input)
            state["pushOutInputScratchV730"] = .bool(scratch)
            guard isPushOutAvailable else { clearPushOutWindow(); return result(false, false) }
            let executor = current, chooser = current == 1 ? 2 : 1
            let pocketed = input.compactMap { value -> Double? in
                guard case .number(let ball) = value, ball == ball.rounded(), ball >= 1, ball <= rule.ballCount, !hasUsedBall(ball) else { return nil }
                return ball
            }.sorted()
            let scratchFoul = scratch // cfg.scratchIsFoul is true for 9/10-Ball
            let window = object("pushOutStateV730") ?? [:]
            save()
            let winningBall: Double = discipline == .eightBall ? 8 : discipline == .tenBall ? 10 : 9
            for ball in pocketed where ball != winningBall { addUsedBall(ball) }
            if discipline == .nineBall && pocketed.contains(9) { spotNineBall(reason: "push_out", player: executor) }
            if discipline == .tenBall && pocketed.contains(10) { spotTenBall(reason: "push_out", player: executor) }
            if scratchFoul {
                setPair("fouls", executor, pair("fouls", executor) + 1)
                let count = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state[rackStateKey]?["consecutiveFouls"]?[String(executor)])) + 1
                setNested([rackStateKey, "consecutiveFouls", String(executor)], .number(count))
                setNested([rackStateKey, "ballInHandFor"], .number(Double(chooser)))
                addItemToCurrent(.string("F"))
                let pocketedCount = Double(usedBallCount)
                recordAnalysisEvent("foul", [
                    "player": .number(Double(executor)), "foulType": .string("push_out_scratch"), "phase": .string(foulPhase()),
                    "scoreSituation": .string(scoreSituation(executor)), "ballsPocketedInRack": .number(pocketedCount),
                    "ballsRemainingInRack": .number(max(0, rule.ballCount - pocketedCount)), "runBeforeEnd": .number(pair("currentRun", executor)),
                    "source": .string("push_out")
                ])
                state["pendingFoulV63"] = .object([
                    "player": .number(Double(executor)), "opponent": .number(Double(chooser)), "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null,
                    "scoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", executor))),
                    "opponentScoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", chooser)))
                ])
            }
            let pocketedJSON: PolysciasJSONValue = .array(pocketed.map { .number($0) })
            let source = window["sourceBreakEventId"].flatMap { PolysciasThreeCushion.jsTruthy($0) ? $0 : nil } ?? .null
            appendCommonEvent("PushOut", "push_out", [
                "player": .number(Double(executor)), "executor": .number(Double(executor)), "chooser": .number(Double(chooser)), "pocketedBalls": pocketedJSON,
                "scratch": .bool(scratchFoul), "scoreAdded": .number(0), "opponentDecisionRequired": .bool(!scratchFoul), "sourceBreakEventId": source
            ])
            recordAnalysisEvent("push_out", [
                "player": .number(Double(executor)), "executor": .number(Double(executor)), "chooser": .number(Double(chooser)), "pocketedBalls": pocketedJSON,
                "scratch": .bool(scratchFoul), "result": .string(scratchFoul ? "foul_waiting_turn_change" : "awaiting_opponent_decision")
            ], skipCommon: true)
            endCurrentRun(executor)
            if scratchFoul {
                state["pushOutStateV730"] = .null
                let streak = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state[rackStateKey]?["consecutiveFouls"]?[String(executor)]))
                let threeFoulRule = discipline != .eightBall && state[rackSettingsKey]?["threeFoul"] != .bool(false)
                appendCommonEvent("FoulCount", "consecutive_foul", ["player": .number(Double(executor)), "count": .number(streak), "threeFoulRule": .bool(threeFoulRule), "source": .string("push_out")])
                if streak >= 3 && threeFoulRule {
                    completeRack(winner: chooser, reason: "threeFoulLoss", details: ["foulingPlayer": .number(Double(executor)), "consecutiveFouls": .number(3), "source": .string("push_out")])
                } else {
                    state["current"] = .number(Double(chooser))
                    if Double(chooser) == number("startingPlayer") {
                        state["inning"] = .number(number("inning") + 1)
                        state["forceNewRow"] = .bool(true)
                    }
                    state["foulLocked"] = .bool(false)
                    state["turnLockReasonV62"] = .null
                }
            } else {
                state["foulLocked"] = .bool(true)
                state["turnLockReasonV62"] = .string("push_out_decision")
                var decided = window
                decided["stage"] = .string("decision"); decided["executor"] = .number(Double(executor)); decided["chooser"] = .number(Double(chooser))
                decided["pocketedBalls"] = pocketedJSON; decided["scratch"] = .bool(false)
                state["pushOutStateV730"] = .object(decided)
            }
            return result(true, settle())
        }

        /// `decidePushOutV730(choice)`: "return" gives the shot back to the executor, anything else lets the chooser play.
        @discardableResult
        public mutating func decidePushOut(choice: String) -> StepResult {
            guard pushOutStage == .string("decision"), let window = object("pushOutStateV730") else { return result(false, false) }
            let nextValue = choice == "return" ? window["executor"] : window["chooser"]
            save()
            let from = current
            let next = PolysciasThreeCushion.jsNumber(nextValue) == 2 ? 2 : 1
            state["current"] = .number(Double(next))
            state["foulLocked"] = .bool(false)
            state["turnLockReasonV62"] = .null
            let decision = choice == "return" ? "return" : "play"
            var event: [String: PolysciasJSONValue] = ["decision": .string(decision), "nextPlayer": .number(Double(next))]
            event["player"] = window["chooser"]; event["chooser"] = window["chooser"]; event["executor"] = window["executor"]
            let analysis = event
            event["pocketedBalls"] = window["pocketedBalls"]; event["scratch"] = window["scratch"]
            appendCommonEvent("PushOutDecision", "push_out_decision", event)
            recordAnalysisEvent("push_out_decision", analysis, skipCommon: true)
            if next != from && Double(next) == number("startingPlayer") {
                state["inning"] = .number(number("inning") + 1)
                state["forceNewRow"] = .bool(true)
            }
            state["pushOutStateV730"] = .null
            return result(true, settle())
        }

        // MARK: Break (9-Ball / 10-Ball)

        /// What the break screen holds when it is saved (`pendingBreakBallsV696`, the toggles). In the Web engine the toggle
        /// handlers of the screen fill these; here they are passed in as the screen-owned input.
        public struct BreakSelection: Equatable {
            public var balls: [Int]
            public var scratch = false
            public var preBreakFoul = false
            public var illegalBreak = false
            public var noIn = false
            public var pushOut = false
            public init(balls: [Int] = [], scratch: Bool = false, preBreakFoul: Bool = false, illegalBreak: Bool = false, noIn: Bool = false, pushOut: Bool = false) {
                self.balls = balls; self.scratch = scratch; self.preBreakFoul = preBreakFoul; self.illegalBreak = illegalBreak; self.noIn = noIn; self.pushOut = pushOut
            }
        }

        /// `showBreakResultPromptV61(player, rackNumber)` (state part; used at the match start). No Undo entry.
        @discardableResult
        public mutating func openBreakPrompt(player: Int, rack rackNumber: Double) -> StepResult {
            guard isRackGame || discipline == .jpa9Ball || discipline == .rotation, openBreakPromptState(player: player, rackNumber: rackNumber, nextRack: false) else { return result(false, false) } // Gate2: Rotation added
            return result(true, false)
        }

        // MARK: Break screen controls (full-native Gate2, 2026-11-25)

        private var breakScreenOpen: Bool { if let value = state["pendingBreakPlayerV61"], value != .null { return true }; return false }

        /// `toggleBreakBallV696(number)`: a ball tile on the open break screen.
        @discardableResult
        public mutating func toggleBreakBall(_ ball: Int) -> Bool {
            guard breakScreenOpen, ball >= 1, Double(ball) <= rule.ballCount, bool("pendingBreakStartsNextRackV1") || !hasUsedBall(Double(ball)) else { return false }
            if bool("pendingBreakNoInV702") { state["pendingBreakNoInV702"] = .bool(false) }
            if bool("pendingBreakPreFoulV1") { state["pendingBreakPreFoulV1"] = .bool(false) }
            var picks = array("pendingBreakBallsV696")
            if let index = picks.firstIndex(of: .number(Double(ball))) { picks.remove(at: index) } else { picks.append(.number(Double(ball))) }
            if discipline == .eightBall && !picks.isEmpty { state["pendingBreakIllegalV696"] = .bool(false) }
            state["pendingBreakBallsV696"] = .array(picks)
            return true
        }

        /// `toggleBreakSpecialV696(kind)`: "scratch", "illegal" or "push_out" on the open break screen.
        @discardableResult
        public mutating func toggleBreakSpecial(_ kind: String) -> Bool {
            guard breakScreenOpen, ["scratch", "illegal", "push_out"].contains(kind) else { return false }
            if bool("pendingBreakNoInV702") { state["pendingBreakNoInV702"] = .bool(false) }
            if bool("pendingBreakPreFoulV1") { state["pendingBreakPreFoulV1"] = .bool(false) }
            switch kind {
            case "scratch":
                state["pendingBreakScratchV696"] = .bool(!bool("pendingBreakScratchV696"))
                if bool("pendingBreakScratchV696") { state["pendingBreakPushOutV695"] = .bool(false) }
            case "illegal":
                state["pendingBreakIllegalV696"] = .bool(!bool("pendingBreakIllegalV696"))
                if bool("pendingBreakIllegalV696") { state["pendingBreakPushOutV695"] = .bool(false) }
            default:
                state["pendingBreakPushOutV695"] = .bool(!bool("pendingBreakPushOutV695"))
                if bool("pendingBreakPushOutV695") { state["pendingBreakScratchV696"] = .bool(false); state["pendingBreakIllegalV696"] = .bool(false) }
            }
            return true
        }

        /// The OK button of the break screen (`saveBreakResultV61` with the screen's current values).
        @discardableResult
        public mutating func saveBreakFromScreen(rerack: Bool = false, originalBreaker: Bool = false) -> StepResult {
            var balls: [Int] = []
            for item in array("pendingBreakBallsV696") { if case .number(let n) = item { balls.append(Int(n)) } }
            return saveBreak(BreakSelection(balls: balls, scratch: bool("pendingBreakScratchV696"), preBreakFoul: bool("pendingBreakPreFoulV1"),
                                            illegalBreak: bool("pendingBreakIllegalV696"), noIn: bool("pendingBreakNoInV702"), pushOut: bool("pendingBreakPushOutV695")), rerack: rerack, originalBreaker: originalBreaker)
        }

        /// `canMarkJPADeadV1()` for the score screen (the existing exact port, exposed read-only).
        public var canMarkJPADeadNow: Bool { canMarkJPADead }

        /// `selectBreakPlayerV1(player)` (state part): the breaker chosen on an open break screen; the screen's other values
        /// (including `pendingBreakStartsNextRackV1`) stay. Only accepted while a break screen is open, the only time the
        /// screen can call it.
        @discardableResult
        public mutating func selectBreakPlayer(_ player: Int) -> Bool {
            guard state["pendingBreakPlayerV61"] != .null else { return false }
            state["pendingBreakPlayerV61"] = .number(player == 2 ? 2 : 1)
            return true
        }

        /// `showBreakResultPromptV61` state effects. Returns false when the Web function returns early.
        private mutating func openBreakPromptState(player: Int, rackNumber: Double, nextRack: Bool) -> Bool {
            guard isDetailRecording, !bool("gameEnded"), !bool("reviewMode"), discipline != .straightPool else { return false }
            PolysciasPool.resetBreakPromptSelection(&state)
            state["pendingBreakPlayerV61"] = .number(player == 2 ? 2 : 1)
            state["pendingBreakRackV61"] = .number(PolysciasThreeCushion.orValue(rackNumber, PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["rack"]), 1)))
            state["pendingBreakStartsNextRackV1"] = .bool(nextRack)
            return true
        }

        /// `saveBreakResultV61()` with the screen selection given as input (9-Ball / 10-Ball only). A next-rack break first
        /// starts the next rack (`startNextRackWith`, its own Undo entry). Push-out is never armed: the shipped settings fix
        /// `pushOut:false` for 9/10-Ball, so `armPushOutWindowV730` always clears it.
        @discardableResult
        public mutating func saveBreak(_ selection: BreakSelection, rerack: Bool = false, originalBreaker: Bool = false) -> StepResult {
            // Gate2: Rotation added (its break screen opens at the match start and for each next rack). 14-1 has no break screen in
            // Build99 (openingBreak is forced false), so it stays refused here.
            guard isRackGame || discipline == .jpa9Ball || discipline == .rotation else { return result(false, false) }
            var balls: [PolysciasJSONValue] = []
            for ball in selection.balls where !balls.contains(.number(Double(ball))) { balls.append(.number(Double(ball))) }
            state["pendingBreakBallsV696"] = .array(balls)
            state["pendingBreakScratchV696"] = .bool(selection.scratch)
            state["pendingBreakPreFoulV1"] = .bool(selection.preBreakFoul)
            state["pendingBreakIllegalV696"] = .bool(selection.illegalBreak)
            state["pendingBreakNoInV702"] = .bool(selection.noIn)
            state["pendingBreakPushOutV695"] = .bool(selection.pushOut)
            let playerValue = state["pendingBreakPlayerV61"] ?? .null, rackValue = state["pendingBreakRackV61"] ?? .null
            guard PolysciasThreeCushion.jsTruthy(playerValue), PolysciasThreeCushion.jsTruthy(rackValue) else {
                closeBreakPrompt()
                return result(false, false)
            }
            let player = PolysciasThreeCushion.jsNumber(playerValue) == 2 ? 2 : 1 // pendingBreakPlayerV61 is always 1/2 when set
            let startsNextRack = bool("pendingBreakStartsNextRackV1")
            let requestedPushOut = bool("pendingBreakPushOutV695")
            let candidates = array("pendingBreakBallsV696").compactMap { value -> Double? in
                guard case .number(let ball) = value, startsNextRack || !hasUsedBall(ball) else { return nil }
                return ball
            }
            let decision = breakDecision(player: player, rackNumber: rackValue, pocketedBalls: candidates, preBreakFoul: selection.preBreakFoul,
                                         scratch: selection.scratch, illegalBreak: selection.illegalBreak, pushOutRequested: requestedPushOut)
            let payload: PolysciasJSONValue = .object([
                "player": .number(Double(player)), "rackNumber": rackValue, "pocketedBalls": .array(decision.pocketed.map { .number($0) }),
                "noIn": state["pendingBreakNoInV702"] ?? .bool(false), "preBreakFoul": .bool(decision.preBreakFoul), "scratch": .bool(decision.scratch),
                "illegalBreak": .bool(decision.illegalBreak), "pushOut": .bool(requestedPushOut)
            ])
            closeBreakPrompt()
            if startsNextRack && !startNextRack(player: player) { return result(false, false) }
            save()
            if discipline == .eightBall && state[rackStateKey]?["rackBreaker"] == nil {
                setNested([rackStateKey, "rackBreaker"], .number(Double(player)))
            }
            applyBreak(decision, player: player, rackNumber: rackValue)
            if discipline == .eightBall && decision.illegalBreak && !decision.scratch {
                setNested([rackStateKey, "ballInHandFor"], .null)
            }
            if discipline == .eightBall && rerack && (decision.pocketed.contains(8) || decision.illegalBreak) {
                let next = decision.foul && !(decision.illegalBreak && originalBreaker) ? 3 - player : player
                setNested([rackStateKey, "ballInHandFor"], .null)
                state["usedBalls"] = .array([])
                state["currentRun"] = .object(["1": .number(0), "2": .number(0)])
                state["current"] = .number(Double(next))
                addItemToCurrent(.string("再ブレイク"))
                _ = openBreakPromptState(player: next, rackNumber: decision.rack, nextRack: false)
            }
            let recorded = settle()
            state["breakUndoRestoreV697"] = .object(["undoDepth": .number(Double(undoStack.count)), "payload": payload])
            if decision.preBreakFoul && !bool("gameEnded") {
                let nextBreaker = decision.nextPlayer
                if pair("breakCount", player) > 0 { setPair("breakCount", player, pair("breakCount", player) - 1) }
                setPair("breakCount", nextBreaker, PolysciasThreeCushion.orZero(pair("breakCount", nextBreaker)) + 1)
                _ = openBreakPromptState(player: nextBreaker, rackNumber: PolysciasThreeCushion.jsNumber(rackValue), nextRack: false)
            }
            // setTimeout(() => { if (isPushOutAvailableV730()) openPushOutV730(); }, 0) after a requested legal push-out break.
            if decision.pushOutRequested && !decision.foul { _ = openPushOut() }
            return result(true, recorded)
        }

        // MARK: Gate2 resume (2026-11-25): the match lifecycle fields the Web engine sets outside the score rules

        /// The rest of `startProGame()` after its assignments (PolysciasMatchStart.initialState): `match_started` and (outside 14-1)
        /// `rack_started`, `updateGame()`, then with detailed recording outside 14-1 the match-start break screen
        /// (`showBreakResultPromptV61(startingPlayer, 1, {source:"new-match"})`, no Undo entry).
        public static func start(initial: [String: PolysciasJSONValue], now: String) -> Engine? {
            guard var engine = Engine(snapshot: initial, now: now) else { return nil }
            let starter: PolysciasJSONValue = .number(engine.number("startingPlayer") == 2 ? 2 : 1)
            engine.recordAnalysisEvent("match_started", PolysciasMatchStart.matchStartedDetails(engine.state))
            if engine.discipline != .straightPool {
                engine.recordAnalysisEvent("rack_started", ["player": starter, "breakPlayer": starter, "source": .string("match_start")])
            }
            engine.settle()
            if engine.discipline != .straightPool && engine.isDetailRecording {
                _ = engine.openBreakPromptState(player: Int(PolysciasThreeCushion.jsNumber(starter)), rackNumber: 1, nextRack: false)
            }
            return engine
        }

        /// The winner `checkWinner()` would pass to the result (`goalReachedPlayer()`), nil while no one has reached the goal.
        public var checkWinnerValue: Int? { goalReachedPlayer() }

        /// `saveCurrentMatchRecord`: after the record is stored, `currentGameSessionIdV104 = stableRecordId`,
        /// `currentGameRecordSaved = true`, `currentGameRecordIdV100 = record.id`.
        public mutating func markRecordSaved(id: PolysciasJSONValue) {
            state["currentGameSessionIdV104"] = id
            state["currentGameRecordSaved"] = .bool(true)
            state["currentGameRecordIdV100"] = id
        }

        /// `dismissOfficialResultToGameV1()` (state part, after the record was removed) followed by `updateGame()`.
        public mutating func dismissResultToGame() {
            if bool("currentGameRecordSaved"), PolysciasThreeCushion.jsTruthy(state["currentGameRecordIdV100"]) {
                state["currentGameRecordSaved"] = .bool(false)
                state["currentGameRecordIdV100"] = .null
            }
            state["gameSetDismissed"] = .bool(true)
            state["reviewMode"] = .bool(true)
            state["gameEnded"] = .bool(false)
            settle()
        }

        /// The break screen's Back when it closes the prompt (`closeBreakResultFromBackConfirmV1` / `handleBreakResultBackV3`
        /// for a next-rack prompt): `closeBreakResultPromptV61()`. False when no prompt is open.
        @discardableResult
        public mutating func closeBreakPromptFromBack() -> Bool {
            guard let player = state["pendingBreakPlayerV61"], player != .null else { return false }
            closeBreakPrompt()
            return true
        }

        /// `closeBreakResultPromptV61()` (state part).
        private mutating func closeBreakPrompt() {
            state["pendingBreakPlayerV61"] = .null
            state["pendingBreakRackV61"] = .null
            state["pendingBreakStartsNextRackV1"] = .bool(false)
            PolysciasPool.resetBreakPromptSelection(&state)
        }

        struct BreakDecision {
            let player: Int
            let rack: Double
            let pocketed: [Double]
            let scratch: Bool
            let preBreakFoul: Bool
            let illegalBreak: Bool
            let pushOutRequested: Bool
            /// Balls that score on the break (JPA legal breaks only; 9/10-Ball never score on the break).
            var scored: [Double] = []
            /// JPA: balls 1-8 pocketed on a fouled break (not a pre-break foul) are dead.
            var deadBalls: [Double] = []
            var scoreAdded: Double = 0
            var foul: Bool { preBreakFoul || scratch || illegalBreak }
            var changesTurn: Bool { preBreakFoul || foul } // scratchChangesTurn is true for 9/10-Ball
            var nextPlayer: Int { changesTurn ? (player == 1 ? 2 : 1) : player }
            var result: String { preBreakFoul ? "pre_break_foul" : scratch ? "scratch" : illegalBreak ? "illegal" : pocketed.isEmpty ? "dry" : "scored" }
            var postBreakAction: String { changesTurn ? "opponent_play" : pushOutRequested ? "push_out_available" : "normal_play" }
        }

        /// `buildBreakDecisionV700(input)` for 9/10-Ball (balls never score on the break; illegalBreak is always enabled).
        private func breakDecision(player: Int, rackNumber: PolysciasJSONValue, pocketedBalls: [Double], preBreakFoul: Bool, scratch: Bool, illegalBreak: Bool, pushOutRequested: Bool) -> BreakDecision {
            var unique: [Double] = []
            for ball in pocketedBalls where !unique.contains(ball) { unique.append(ball) }
            let pocketed = unique.filter { $0 == $0.rounded() && $0 >= 1 && $0 <= rule.ballCount }.sorted()
            // Rack games: the setting (always true after restore()); JPA: the rule (illegalBreakEnabled false).
            let illegalEnabled = isRackGame ? state[rackSettingsKey]?["illegalBreak"] != .bool(false) : false
            let rack = PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(rackNumber), PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["rack"]), 1))
            let illegal = illegalEnabled && illegalBreak && (discipline != .eightBall || pocketed.isEmpty)
            let foul = preBreakFoul || scratch || illegal
            var decision = BreakDecision(player: player, rack: rack, pocketed: pocketed, scratch: scratch, preBreakFoul: preBreakFoul, illegalBreak: illegal,
                                         pushOutRequested: pushOutRequested && isPushOutEnabled && !foul)
            if discipline == .jpa9Ball {
                if foul && !preBreakFoul {
                    var dead: [Double] = []
                    for ball in pocketed where ball >= 1 && ball <= 8 && !dead.contains(ball) { dead.append(ball) }
                    decision.deadBalls = dead.sorted()
                }
                decision.scored = (preBreakFoul || foul) ? [] : pocketed
                decision.scoreAdded = decision.scored.reduce(0) { $0 + ballPoints($1) }
            }
            if discipline == .rotation {
                // BILLIARD_RULES.rotation.break: pocketedBallsScore true (also on a scratch), remain down, scratchChangesTurn true.
                decision.scored = preBreakFoul ? [] : pocketed
                decision.scoreAdded = decision.scored.reduce(0) { $0 + ballPoints($1) }
            }
            return decision
        }

        /// `startNextRackWith(player, {showPrompt:false})` for 9/10-Ball, and its other branch for JPA.
        private mutating func startNextRack(player: Int) -> Bool {
            guard !bool("gameEnded"), bool("rackEnded"), !bool("reviewMode") else { return false }
            if !isRackGame { return startNextRackOther(player: player) }
            save()
            if discipline == .eightBall, case .object(var eight)? = state[rackStateKey] {
                eight["lowPlayer"] = .null
                eight.removeValue(forKey: "rackBreaker")
                state[rackStateKey] = .object(eight)
            }
            let completedRack = state["rack"] ?? .null
            let previousPlayer = state["current"] ?? .null
            state["pushOutStateV730"] = .null; state["pushOutInputBallsV730"] = .array([]); state["pushOutInputScratchV730"] = .bool(false)
            let breaker = player == 2 ? 2 : 1
            state["current"] = .number(Double(breaker))
            state["nextBreakPlayer"] = .number(Double(breaker))
            setPair("breakCount", breaker, pair("breakCount", breaker) + 1)
            state["rack"] = .number(number("rack") + 1)
            state["inning"] = .number(number("inning") + 1)
            state["rackScores"] = .object(["1": .number(0), "2": .number(0)])
            state["currentRun"] = .object(["1": .number(0), "2": .number(0)])
            state["usedBalls"] = .array([]); state["deadBallsV1"] = .array([]); state["jpaLastPocketV1"] = .null
            state["rackEnded"] = .bool(false); state["foulLocked"] = .bool(false); state["turnLockReasonV62"] = .null
            setNested([rackStateKey, "ballInHandFor"], .null)
            setNested([rackStateKey, "consecutiveFouls"], .object(["1": .number(0), "2": .number(0)]))
            state["forceNewRow"] = .bool(true)
            recordAnalysisEvent("rack_started", [
                "player": .number(Double(breaker)), "breakPlayer": .number(Double(breaker)), "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null,
                "previousRack": completedRack, "previousPlayer": previousPlayer, "source": .string("nine_ball_next_rack")
            ])
            settle()
            return true
        }

        /// The non-rack-game branch of `startNextRackWith` (used here for JPA): the 9-ball shooter's run continues when the same
        /// player breaks the next rack; otherwise the run ends and the inning advances.
        private mutating func startNextRackOther(player: Int) -> Bool {
            save()
            let finisherValue = state["nextBreakPlayer"] ?? .null
            let finisher = PolysciasThreeCushion.jsNumber(finisherValue)
            let changesPlayer = Double(player) != finisher || finisherValue == .null
            let completedRack = number("rack"), completedInning = number("inning")
            let finisherKey = Int(exactly: finisher) ?? 0
            let completedRun = finisherKey == 1 || finisherKey == 2 ? PolysciasThreeCushion.orZero(pair("currentRun", finisherKey)) : 0
            let breakRunOut = finalizeBreakRunOut(completedRack: completedRack, finisher: finisher)
            recordAnalysisEvent("rack_completed", [
                "player": finisherValue, "rack": .number(completedRack), "inning": .number(completedInning), "completedRack": .number(completedRack),
                "completedInning": .number(completedInning), "nextBreakPlayer": .number(Double(player)),
                "rackFinalScores": .object(["1": .number(PolysciasThreeCushion.orZero(pair("rackScores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("rackScores", 2)))]),
                "runAtRackEnd": .number(completedRun), "runContinuesToNextRack": .bool(!changesPlayer), "breakRunOut": .bool(breakRunOut)
            ])
            if changesPlayer {
                if finisherKey == 1 || finisherKey == 2 { endCurrentRun(finisherKey) }
                setPair("currentRun", player, 0)
                state["inning"] = .number(number("inning") + 1)
            }
            clearPushOutWindow()
            state["current"] = .number(Double(player))
            state["nextBreakPlayer"] = .number(Double(player))
            setPair("breakCount", player, pair("breakCount", player) + 1)
            state["rack"] = .number(number("rack") + 1)
            state["rackScores"] = .object(["1": .number(0), "2": .number(0)])
            state["usedBalls"] = .array([]); state["deadBallsV1"] = .array([]); state["jpaLastPocketV1"] = .null
            state["rackEnded"] = .bool(false); state["foulLocked"] = .bool(false); state["turnLockReasonV62"] = .null
            if discipline == .rotation { setNested(["rotationStateV1", "consecutiveFouls"], .object(["1": .number(0), "2": .number(0)])) }
            state["forceNewRow"] = .bool(true)
            recordAnalysisEvent("rack_started", [
                "player": .number(Double(player)), "breakPlayer": .number(Double(player)), "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null,
                "previousRack": .number(completedRack), "previousInning": .number(completedInning),
                "continuedRun": .number(!changesPlayer ? PolysciasThreeCushion.orZero(pair("currentRun", player)) : 0), "source": .string("next_rack_selection")
            ])
            settle()
            return true
        }

        /// `finalizeBreakRunOutV695(completedRack, finisher)`: marks the rack's break event as a run-out when the breaker
        /// cleared the rack without the opponent acting, losing the turn or fouling.
        private mutating func finalizeBreakRunOut(completedRack: Double, finisher: Double) -> Bool {
            guard isDetailRecording else { return false }
            var analysis = array("analysisEventsV60")
            let rackIndexes = analysis.indices.filter { PolysciasThreeCushion.jsNumber(analysis[$0]["rack"]) == completedRack }
            guard let breakIndex = rackIndexes.first(where: { analysis[$0]["type"] == .string("break_result") }) else { return false }
            let breakEvent = analysis[breakIndex]
            let breakerSource: PolysciasJSONValue? = PolysciasThreeCushion.jsTruthy(breakEvent["breakPlayer"]) ? breakEvent["breakPlayer"]
                : PolysciasThreeCushion.jsTruthy(breakEvent["player"]) ? breakEvent["player"] : .number(0)
            let breaker = PolysciasThreeCushion.jsNumber(breakerSource)
            guard PolysciasThreeCushion.jsTruthy(.number(breaker)), finisher == breaker else { return false }
            if ["scratch", "breakFailed", "breakFoul", "illegalBreak"].contains(where: { PolysciasThreeCushion.jsTruthy(breakEvent[$0]) }) { return false }
            let rackEvents = rackIndexes.map { analysis[$0] }
            let acting: Set<String> = ["ball_pocketed", "safety", "foul", "player_switch"]
            let opponentActed = rackEvents.contains { e in
                guard case .string(let type)? = e["type"] else { return false }
                return PolysciasThreeCushion.jsNumber(e["player"]) != breaker && acting.contains(type)
            }
            let breakerLostTurn = rackEvents.contains { $0["type"] == .string("player_switch") && PolysciasThreeCushion.jsNumber($0["fromPlayer"]) == breaker }
            let breakerFouled = rackEvents.contains { $0["type"] == .string("foul") && PolysciasThreeCushion.jsNumber($0["player"]) == breaker }
            if opponentActed || breakerLostTurn || breakerFouled { return false }
            if case .object(var event) = breakEvent {
                event["breakRunOut"] = .bool(true)
                analysis[breakIndex] = .object(event)
                state["analysisEventsV60"] = .array(analysis)
            }
            recordAnalysisEvent("break_run_out", ["player": .number(breaker), "breakPlayer": .number(breaker), "rack": .number(completedRack), "result": .string("completed")])
            return true
        }

        /// The `saveAndDo` action of `saveBreakResultV61()` for 9/10-Ball and JPA 9-Ball.
        private mutating func applyBreak(_ decision: BreakDecision, player: Int, rackNumber: PolysciasJSONValue) {
            let opponent = player == 1 ? 2 : 1
            state["current"] = .number(Double(player))
            if decision.preBreakFoul {
                addItemToCurrent(.string("f"))
            } else {
                addItemToCurrent(.string("B"))
                for ball in decision.pocketed {
                    addItemToCurrent(decision.deadBalls.contains(ball) ? .object(["type": .string("jpa_dead"), "ball": .number(ball)]) : .number(ball))
                }
                if decision.foul { addItemToCurrent(.string("F")) }
            }
            addItemToCurrent(.string("/"))
            for ball in decision.scored {
                let points = ballPoints(ball)
                setPair("scores", player, pair("scores", player) + points)
                setPair("rackScores", player, pair("rackScores", player) + points)
                setPair("currentRun", player, pair("currentRun", player) + points)
                if pair("currentRun", player) > pair("maxRun", player) { setPair("maxRun", player, pair("currentRun", player)) }
                if !decision.preBreakFoul { addUsedBall(ball) } // ballsRemainDown
                recordAnalysisEvent("ball_pocketed", [
                    "player": .number(Double(player)), "ball": .number(ball), "points": .number(points), "rackPocketCount": .number(Double(usedBallCount)),
                    "runAfter": .number(pair("currentRun", player)), "source": .string("break_prompt")
                ], skipCommon: true)
            }
            let winningBall: Double = discipline == .eightBall ? 8 : discipline == .tenBall ? 10 : 9
            if isRackGame {
                for ball in decision.pocketed {
                    if ball == winningBall && (discipline == .eightBall || decision.foul) { continue }
                    addUsedBall(ball)
                    setPair("currentRun", player, pair("currentRun", player) + 1)
                    if pair("currentRun", player) > pair("maxRun", player) { setPair("maxRun", player, pair("currentRun", player)) }
                }
            }
            if decision.foul && decision.pocketed.contains(9) { spotNineBall(reason: decision.illegalBreak ? "illegal_break" : "break_foul", player: player) }
            if decision.foul && decision.pocketed.contains(10) { spotTenBall(reason: "break_foul", player: player) }
            for ball in decision.deadBalls {
                addUsedBall(ball)
                if !array("deadBallsV1").contains(.number(ball)) { state["deadBallsV1"] = .array(array("deadBallsV1") + [.number(ball)]) }
            }
            let pocketedJSON: PolysciasJSONValue = .array(decision.pocketed.map { .number($0) })
            let scoredJSON: PolysciasJSONValue = .array(decision.scored.map { .number($0) })
            appendCommonEvent("Break", "break_result", [
                "player": .number(Double(player)), "breakPlayer": .number(Double(player)), "rack": .number(decision.rack), "result": .string(decision.result),
                "pocketedBalls": pocketedJSON, "scoredBalls": scoredJSON, "deadBalls": .array(decision.deadBalls.map { .number($0) }), "scoreAdded": .number(decision.scoreAdded),
                "scratch": .bool(decision.scratch), "preBreakFoul": .bool(decision.preBreakFoul), "illegalBreak": .bool(decision.illegalBreak),
                "foul": .bool(decision.foul), "legalBreak": .bool(!decision.foul), "ballsRemainDown": .bool(!decision.preBreakFoul),
                "changesTurn": .bool(decision.changesTurn), "nextPlayer": .number(Double(decision.nextPlayer)), "pushOutRequested": .bool(decision.pushOutRequested),
                "postBreakAction": .string(decision.postBreakAction),
                "rulesApplied": .object(["pocketedBallsRemainDown": .bool(true), "pocketedBallsScore": .bool(!isRackGame), "scratchKeepsPocketedBalls": .bool(true), "scratchChangesTurn": .bool(true)])
            ])
            // armPushOutWindowV730(decision): cleared under the shipped settings (pushOut false); armed only in the synthetic context.
            if !isPushOutEnabled || decision.foul {
                clearPushOutWindow()
            } else {
                let dry = decision.pocketed.isEmpty
                let source = array("commonEventsV7").last?["id"].flatMap { PolysciasThreeCushion.jsTruthy($0) ? $0 : nil } ?? .null
                state["pushOutStateV730"] = .object([
                    "stage": .string(dry ? "waiting_turn_change" : "available"),
                    "rack": state["rack"] ?? .null, // `Number(decision.rackNumber) || rack`: the decision has no rackNumber
                    "breaker": .number(Double(player)), "executor": .number(Double(dry ? opponent : player)), "chooser": .null,
                    "pocketedBalls": .array([]), "scratch": .bool(false), "sourceBreakEventId": source
                ])
            }
            let label = decision.preBreakFoul ? "ファール（ブレイク交代）" : decision.scratch ? "スクラッチ" : decision.illegalBreak ? "イリーガル"
                : decision.pocketed.isEmpty ? "無得点" : "\(decision.pocketed.count)球イン"
            recordAnalysisEvent("break_result", [
                "player": .number(Double(player)), "breakPlayer": .number(Double(player)), "rack": rackNumber, "result": .string(decision.result),
                "resultLabel": .string(label), "pocketCount": .number(Double(decision.pocketed.count)), "pocketedBalls": pocketedJSON, "pocketPoints": .number(decision.scoreAdded),
                "scoredBalls": scoredJSON, "legalBreak": .bool(!decision.foul), "scratch": .bool(decision.scratch), "preBreakFoul": .bool(decision.preBreakFoul),
                "breakFailed": .bool(false), "breakFoul": .bool(decision.foul), "illegalBreak": .bool(decision.illegalBreak), "pushOut": .bool(decision.pushOutRequested),
                "postBreakAction": .string(decision.postBreakAction), "nextPlayer": .number(Double(decision.nextPlayer)), "breakRunOut": .bool(false),
                "schemaVersion": .string("break-v4")
            ], skipCommon: true)
            if decision.foul {
                setPair("fouls", player, pair("fouls", player) + 1)
                let pocketedCount = Double(usedBallCount)
                let foulType = decision.preBreakFoul ? "pre_break_foul" : decision.scratch ? "break_scratch" : "illegal_break"
                let parent: PolysciasJSONValue = array("commonEventsV7").last?["id"].flatMap { PolysciasThreeCushion.jsTruthy($0) ? $0 : nil } ?? .null
                recordAnalysisEvent("foul", [
                    "player": .number(Double(player)), "foulType": .string(foulType), "phase": .string("opening"),
                    "scoreSituation": .string(scoreSituation(player)), "ballsPocketedInRack": .number(pocketedCount),
                    "ballsRemainingInRack": .number(max(0, rule.ballCount - pocketedCount)), "runBeforeEnd": .number(pair("currentRun", player)),
                    "source": .string("break_prompt"), "parentBreakEvent": parent
                ], skipCommon: decision.preBreakFoul)
                state["pendingFoulV63"] = .object([
                    "player": .number(Double(player)), "opponent": .number(Double(opponent)), "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null,
                    "scoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", player))),
                    "opponentScoreAtFoul": .number(PolysciasThreeCushion.orZero(pair("scores", opponent)))
                ])
                endCurrentRun(player)
                state["foulLocked"] = .bool(true)
                state["turnLockReasonV62"] = .string(foulType)
            } else if decision.pocketed.isEmpty {
                setPair("misses", player, pair("misses", player) + 1)
                endCurrentRun(player)
                state["foulLocked"] = .bool(true)
                state["turnLockReasonV62"] = .string("dry_break")
            }
            if discipline == .jpa9Ball && (decision.foul || decision.pocketed.isEmpty) {
                endCurrentRun(player)
                state["current"] = .number(Double(opponent))
                if Double(opponent) == number("startingPlayer") {
                    state["inning"] = .number(number("inning") + 1)
                    state["forceNewRow"] = .bool(true)
                }
                state["foulLocked"] = .bool(false)
                state["turnLockReasonV62"] = .null
            }
            if isRackGame && (decision.foul || decision.pocketed.isEmpty) {
                endCurrentRun(player)
                if decision.foul {
                    let count = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state[rackStateKey]?["consecutiveFouls"]?[String(player)])) + 1
                    setNested([rackStateKey, "consecutiveFouls", String(player)], .number(count))
                    replaceCurrentFoulMarker(count)
                    let threeFoulRule = discipline != .eightBall && state[rackSettingsKey]?["threeFoul"] != .bool(false)
                    appendCommonEvent("FoulCount", "consecutive_foul", ["player": .number(Double(player)), "count": .number(count), "threeFoulRule": .bool(threeFoulRule), "source": .string("break")])
                    setNested([rackStateKey, "ballInHandFor"], decision.preBreakFoul ? .null : .number(Double(opponent)))
                } else {
                    setNested([rackStateKey, "consecutiveFouls", String(player)], .number(0))
                    setNested([rackStateKey, "ballInHandFor"], .null)
                }
                state["current"] = .number(Double(opponent))
                if Double(opponent) == number("startingPlayer") {
                    state["inning"] = .number(number("inning") + 1)
                    state["forceNewRow"] = .bool(true)
                }
                state["foulLocked"] = .bool(false)
                state["turnLockReasonV62"] = .null
                makeWaitingPushOutAvailable()
                let streak = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state[rackStateKey]?["consecutiveFouls"]?[String(player)]))
                if discipline != .eightBall && decision.foul && streak >= 3 && state[rackSettingsKey]?["threeFoul"] != .bool(false) {
                    completeRack(winner: opponent, reason: "threeFoulLoss", details: ["foulingPlayer": .number(Double(player)), "consecutiveFouls": .number(3), "source": .string("break")])
                }
            }
            if discipline == .rotation {
                // Gate2: the Rotation branch of saveBreakResultV61.
                if decision.foul {
                    incrementRotationFoul(player)
                } else {
                    setNested(["rotationStateV1", "consecutiveFouls", String(player)], .number(0))
                    if decision.pocketed.isEmpty {
                        state["current"] = .number(Double(opponent))
                        if Double(opponent) == number("startingPlayer") {
                            state["inning"] = .number(number("inning") + 1)
                            state["forceNewRow"] = .bool(true)
                        }
                        state["foulLocked"] = .bool(false)
                        state["turnLockReasonV62"] = .null
                    }
                }
            }
            // `if (decision.preBreakFoul && current === player)`: only Rotation can reach it (the other branches already changed the turn).
            if decision.preBreakFoul && Int(number("current")) == player {
                endCurrentRun(player)
                state["current"] = .number(Double(opponent))
                if Double(opponent) == number("startingPlayer") {
                    state["inning"] = .number(number("inning") + 1)
                    state["forceNewRow"] = .bool(true)
                }
                state["foulLocked"] = .bool(false)
                state["turnLockReasonV62"] = .null
            }
            if discipline != .eightBall && isRackGame && !decision.foul && decision.pocketed.contains(winningBall) {
                completeRack(winner: player, reason: discipline == .tenBall ? "legalBreakTen" : "legalBreakNine",
                             details: ["ballNumber": .number(winningBall), "source": .string("break")])
            } else if (discipline == .jpa9Ball && !decision.foul && decision.pocketed.contains(9)) || Double(usedBallCount) == rule.ballCount {
                state["rackEnded"] = .bool(true)
                state["foulLocked"] = .bool(false)
                state["nextBreakPlayer"] = .number(Double(player))
            }
        }

        /// `restoreBreakPromptFromUndoV697(payload)`: the Undo of a break reopens the break screen with its selection.
        private mutating func restoreBreakPromptFromUndo(_ payload: PolysciasJSONValue) {
            guard isDetailRecording else { return }
            state["pendingBreakPlayerV61"] = .number(PolysciasThreeCushion.jsNumber(payload["player"]) == 2 ? 2 : 1)
            state["pendingBreakRackV61"] = .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(payload["rackNumber"]), PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["rack"]), 1)))
            let count = max(0, min(15, rule.ballCount))
            var balls: [PolysciasJSONValue] = []
            if case .array(let items)? = payload["pocketedBalls"] {
                for item in items {
                    let ball = PolysciasThreeCushion.jsNumber(item)
                    if ball == ball.rounded(), ball >= 1, ball <= count, !balls.contains(.number(ball)) { balls.append(.number(ball)) }
                }
            }
            state["pendingBreakBallsV696"] = .array(balls)
            let preBreakFoul = PolysciasThreeCushion.jsTruthy(payload["preBreakFoul"])
            state["pendingBreakNoInV702"] = .bool(!preBreakFoul && (PolysciasThreeCushion.jsTruthy(payload["noIn"]) || (balls.isEmpty && !PolysciasThreeCushion.jsTruthy(payload["scratch"]) && !PolysciasThreeCushion.jsTruthy(payload["illegalBreak"]) && !PolysciasThreeCushion.jsTruthy(payload["pushOut"]))))
            state["pendingBreakPreFoulV1"] = .bool(preBreakFoul)
            state["pendingBreakScratchV696"] = .bool(PolysciasThreeCushion.jsTruthy(payload["scratch"]))
            state["pendingBreakIllegalV696"] = .bool(PolysciasThreeCushion.jsTruthy(payload["illegalBreak"]) && (isRackGame ? state[rackSettingsKey]?["illegalBreak"] != .bool(false) : false))
            state["pendingBreakPushOutV695"] = .bool(PolysciasThreeCushion.jsTruthy(payload["pushOut"]))
            state["pendingBreakStartsNextRackV1"] = .bool(false)
        }

        // MARK: 9-Ball / 10-Ball

        private var isRackGame: Bool { discipline == .eightBall || discipline == .nineBall || discipline == .tenBall }
        /// `activeRackStateV1()` / `activeRackSettingsV1()` keys.
        private var rackStateKey: String { discipline == .eightBall ? "eightBallState" : discipline == .tenBall ? "tenBallStateV1" : "nineBallStateV1" }
        private var rackSettingsKey: String { discipline == .tenBall ? "tenBallSettingsV1" : "nineBallSettingsV1" }

        /// `activeBallPointsV1(number)`: 9/10-Ball balls score nothing (racks score), 14-1 one point, Rotation the number.
        private func ballPoints(_ number: Double) -> Double {
            switch discipline {
            case .eightBall, .nineBall, .tenBall: return 0
            case .straightPool: return 1
            case .rotation: return number
            case .jpa9Ball: return number == 9 ? 2 : 1
            }
        }

        /// The 9/10-Ball branch of `foulEvent()`: consecutive fouls, FoulCount; the third (threeFoul is always true after
        /// restore()) loses the rack, otherwise ball in hand for the opponent.
        private mutating func rackGameFoul(_ player: Int) {
            let opponent = player == 1 ? 2 : 1
            let previous = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state[rackStateKey]?["consecutiveFouls"]?[String(player)]))
            let streak = previous + 1
            setNested([rackStateKey, "consecutiveFouls", String(player)], .number(streak))
            let threeFoulRule = discipline != .eightBall && state[rackSettingsKey]?["threeFoul"] != .bool(false)
            appendCommonEvent("FoulCount", "consecutive_foul", ["player": .number(Double(player)), "count": .number(streak), "threeFoulRule": .bool(threeFoulRule)])
            replaceCurrentFoulMarker(streak)
            if streak >= 3 && threeFoulRule {
                completeRack(winner: opponent, reason: "threeFoulLoss", details: ["foulingPlayer": .number(Double(player)), "consecutiveFouls": .number(3)])
            } else {
                setNested([rackStateKey, "ballInHandFor"], .number(Double(opponent)))
                beginManualTurnChange("foul")
            }
        }

        /// `completeNineBallRackV1(rackWinner, reason, details)`.
        private mutating func completeRack(winner: Int, reason: String, details: [String: PolysciasJSONValue]) {
            guard isRackGame, !bool("rackEnded") else { return }
            let loser = winner == 1 ? 2 : 1
            setPair("scores", winner, pair("scores", winner) + 1)
            setPair("rackScores", winner, 1)
            let breaker = state[rackStateKey]?["rackBreaker"] ?? state["startingPlayer"]
            let next = discipline == .eightBall ? (breaker == .number(2) ? 1 : 2) : winner
            state["nextBreakPlayer"] = .number(Double(next))
            state["rackEnded"] = .bool(true)
            state["foulLocked"] = .bool(false)
            state["turnLockReasonV62"] = .null
            setNested([rackStateKey, "ballInHandFor"], .null)
            let rack = PolysciasThreeCushion.jsNumber(state["rack"])
            var result: [String: PolysciasJSONValue] = [
                "rack": .number(rack), "winner": .number(Double(winner)), "loser": .number(Double(loser)), "reason": .string(reason),
                "nextBreakPlayer": .number(Double(next)), "endedAt": .string(now)
            ]
            for (key, value) in details { result[key] = value }
            var results: [PolysciasJSONValue] = []
            if case .array(let existing)? = state[rackStateKey]?["rackResults"] { results = existing }
            results.append(.object(result))
            setNested([rackStateKey, "rackResults"], .array(results))
            setNested([rackStateKey, "consecutiveFouls"], .object(["1": .number(0), "2": .number(0)]))
            var event: [String: PolysciasJSONValue] = [
                "player": .number(Double(winner)), "winner": .number(Double(winner)), "loser": .number(Double(loser)), "rack": .number(rack),
                "rackEndReason": .string(reason), "nextBreakPlayer": .number(Double(next))
            ]
            for (key, value) in details { event[key] = value }
            appendCommonEvent("RackEnd", "rack_end", event)
            recordAnalysisEvent("rack_end", event, skipCommon: true)
        }

        /// `spotTenBallV1(reason, player)`: an early 10 goes back on the table.
        private mutating func spotTenBall(reason: String, player: Int) {
            guard discipline == .tenBall else { return }
            removeUsedBall(10)
            let event: [String: PolysciasJSONValue] = [
                "rack": .number(PolysciasThreeCushion.jsNumber(state["rack"])), "player": .number(player == 2 ? 2 : 1),
                "ballNumber": .number(10), "reason": .string(reason), "at": .string(now)
            ]
            var spots: [PolysciasJSONValue] = []
            if case .array(let existing)? = state["tenBallStateV1"]?["spotEvents"] { spots = existing }
            spots.append(.object(event))
            setNested(["tenBallStateV1", "spotEvents"], .array(spots))
            appendCommonEvent("SpotBall", "spot_ball", event)
        }

        /// `spotNineBallV1(reason, player)`: a 9 pocketed on a fouled break goes back on the table.
        private mutating func spotNineBall(reason: String, player: Int) {
            guard discipline == .nineBall else { return }
            removeUsedBall(9)
            appendCommonEvent("SpotBall", "spot_ball", ["player": .number(Double(player)), "ballNumber": .number(9), "reason": .string(reason),
                                                        "rack": .number(PolysciasThreeCushion.jsNumber(state["rack"]))])
        }

        /// `decideStraightBreakV1(choice)` after `openStraightBreakDecisionV1(breaker)` (14-1 only). In the Web engine the
        /// decision is opened by a fouled opening break entered on the break screen (`saveBreakResultV61`, not ported); that
        /// pending context is not part of the snapshot, so the breaker is passed in. Like the Web function it has no guard.
        @discardableResult
        public mutating func decideOpeningBreak(breaker: Int, choice: String) -> StepResult {
            guard discipline == .straightPool, breaker == 1 || breaker == 2 else { return result(false, false) }
            let opponent = breaker == 1 ? 2 : 1
            save()
            if choice == "rebreak" {
                state["current"] = .number(Double(breaker))
                state["usedBalls"] = .array([])
                setNested(["straightPoolStateV1", "phase"], .string("openingBreak"))
                setNested(["straightPoolStateV1", "openingBreaker"], .number(Double(breaker)))
                state["forceNewRow"] = .bool(true)
                appendCommonEvent("OpeningBreakDecision", "straight_pool_rebreak", ["player": .number(Double(opponent)), "breaker": .number(Double(breaker))])
            } else {
                state["current"] = .number(Double(opponent))
                setNested(["straightPoolStateV1", "phase"], .string("playing"))
                appendCommonEvent("OpeningBreakDecision", "straight_pool_accept_table", ["player": .number(Double(opponent)), "breaker": .number(Double(breaker))])
            }
            state["foulLocked"] = .bool(false)
            state["turnLockReasonV62"] = .null
            return result(true, settle())
        }

        /// `undo()`: restore the previous state (Web `restore()`), record the invalidated events in the journal, then
        /// `updateGame()`; the Undo of a break then reopens the break screen with its selection
        /// (`breakUndoRestoreV697` + `restoreBreakPromptFromUndoV697`). The Web engine also removes a completed record saved
        /// after that state; that is Web-owned.
        @discardableResult
        public mutating func undo() -> StepResult {
            // `Boolean(breakUndoRestoreV697 && breakUndoRestoreV697.undoDepth === undoHistory.length)`, before the pop.
            var breakPayload: PolysciasJSONValue? = nil
            if case .object(let pendingBreak)? = state["breakUndoRestoreV697"], pendingBreak["undoDepth"] == .number(Double(undoStack.count)) {
                breakPayload = pendingBreak["payload"] ?? .null
            }
            guard let previous = undoStack.popLast() else { return result(false, false) }
            let eventsBefore = array("commonEventsV7")
            let wasReviewMode = bool("reviewMode")
            guard let restored = PolysciasPool.restore(previous) else { return result(false, false) }
            state = restored
            registerUndo(before: eventsBefore, after: array("commonEventsV7"))
            if wasReviewMode {
                // Not reachable in the ported operations (review lock blocks them, so the Undo history stays empty).
                if goalReachedPlayer() == nil {
                    state["reviewMode"] = .bool(false); state["gameSetDismissed"] = .bool(false); state["gameEnded"] = .bool(false)
                } else {
                    state["reviewMode"] = .bool(true); state["gameSetDismissed"] = .bool(true); state["gameEnded"] = .bool(false)
                }
            }
            let recorded = settle()
            if let payload = breakPayload, PolysciasThreeCushion.jsTruthy(payload) {
                state["breakUndoRestoreV697"] = .null
                restoreBreakPromptFromUndo(payload)
            }
            return result(true, recorded)
        }

        /// The state effects of `updateGame()`: `checkWinner()`, then the rack-end block of `updateButtons()` that opens the
        /// next-rack break prompt (`showBreakResultPromptV61(..., {nextRack:true})`). The prompt is open exactly while
        /// `pendingBreakPlayerV61` is set (checked against the Web DOM in the fixture). Rendering and persistence are not ported.
        @discardableResult
        public mutating func settle() -> Bool {
            var recorded = false
            if let winner = goalReachedPlayer() {
                if bool("reviewMode") || bool("gameSetDismissed") {
                    state["gameEnded"] = .bool(false)
                } else {
                    let wasEnded = bool("gameEnded")
                    let session = PolysciasThreeCushion.jsStringOrEmpty(state["currentGameSessionIdV104"])
                    let already = array("commonEventsV7").contains { event in
                        event["type"] == .string("GameEnd") && PolysciasThreeCushion.jsStringOrEmpty(event["data"]?["gameSessionId"]) == session
                    }
                    state["gameEnded"] = .bool(true)
                    if !wasEnded && !already {
                        let loser = winner == 1 ? 2 : 1
                        recordAnalysisEvent("game_end", [
                            "player": .number(Double(winner)), "winner": .number(Double(winner)), "loser": .number(Double(loser)),
                            "gameSessionId": state["currentGameSessionIdV104"] ?? .null,
                            "scores": .object(["1": .number(PolysciasThreeCushion.orZero(pair("scores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("scores", 2)))]),
                            "goals": .object(["1": .number(PolysciasThreeCushion.orZero(pair("goals", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("goals", 2)))]),
                            "rack": state["rack"] ?? .null, "inning": state["inning"] ?? .null, "reason": .string("race_target_reached")
                        ])
                        recorded = true
                    }
                }
            } else {
                state["gameEnded"] = .bool(false)
                state["gameSetDismissed"] = .bool(false)
                state["reviewMode"] = .bool(false)
            }
            if bool("rackEnded"), !bool("gameEnded"), rule.id != "straightPool", !bool("reviewMode"), isDetailRecording,
               state["pendingBreakPlayerV61"] == .null, !bool("rackBreakPromptQueuedV1") {
                let nextRack = PolysciasThreeCushion.jsNumber(state["rack"]) + 1
                let nextBreaker: Double = PolysciasThreeCushion.jsNumber(state["nextBreakPlayer"]) == 2 ? 2 : 1
                PolysciasPool.resetBreakPromptSelection(&state)
                state["pendingBreakPlayerV61"] = .number(nextBreaker)
                state["pendingBreakRackV61"] = .number(PolysciasThreeCushion.orValue(nextRack, PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["rack"]), 1)))
                state["pendingBreakStartsNextRackV1"] = .bool(true)
            }
            return recorded
        }

        // MARK: Rules

        private func result(_ applied: Bool, _ recorded: Bool) -> StepResult {
            StepResult(applied: applied, gameEnded: bool("gameEnded"), gameEndRecorded: recorded)
        }

        private var current: Int { number("current") == 2 ? 2 : 1 }
        private var isDetailRecording: Bool { state["recordingModeV611"] == .string("detail") }

        /// `saveAndDo`: push the state before the action, keeping at most `undoLimit` entries.
        private mutating func save() {
            undoStack.append(state)
            if undoStack.count > PolysciasPool.undoLimit { undoStack.removeFirst(undoStack.count - PolysciasPool.undoLimit) }
        }

        /// `goalReachedPlayer()`.
        private func goalReachedPlayer() -> Int? {
            let p1Reached = pair("scores", 1) >= pair("goals", 1)
            let p2Reached = pair("scores", 2) >= pair("goals", 2)
            if p1Reached && !p2Reached { return 1 }
            if p2Reached && !p1Reached { return 2 }
            if !p1Reached && !p2Reached { return nil }
            if let latest = array("commonEventsV7").last(where: { $0["type"] == .string("Shot") && PolysciasThreeCushion.jsNumber($0["player"]) >= 1 }) {
                return PolysciasThreeCushion.jsNumber(latest["player"]) == 2 ? 2 : 1
            }
            let g1 = pair("goals", 1), g2 = pair("goals", 2)
            let r1 = g1 > 0 ? pair("scores", 1) / g1 : 0
            let r2 = g2 > 0 ? pair("scores", 2) / g2 : 0
            return r2 > r1 ? 2 : 1
        }

        /// `beginManualTurnChangeV1(reason)`.
        private mutating func beginManualTurnChange(_ reason: String) {
            state["foulLocked"] = .bool(true)
            state["turnLockReasonV62"] = .string(reason)
        }

        /// `endCurrentRun(player)`.
        private mutating func endCurrentRun(_ player: Int) {
            if pair("currentRun", player) > pair("maxRun", player) { setPair("maxRun", player, pair("currentRun", player)) }
            setPair("currentRun", player, 0)
        }

        /// `foulPhaseV63()`.
        private func foulPhase() -> String {
            let pocketed = usedBallCount
            if pocketed <= 4 { return "opening" }
            if pocketed <= 10 { return "middle" }
            return "late"
        }

        /// `scoreSituationV63(player)`.
        private func scoreSituation(_ player: Int) -> String {
            let opponent = player == 1 ? 2 : 1
            if pair("scores", player) > pair("scores", opponent) { return "ahead" }
            if pair("scores", player) < pair("scores", opponent) { return "behind" }
            return "tied"
        }

        /// `incrementRotationFoulV1(player)`: 1, 2, 3, then back to 1 (Rotation has no three-foul loss).
        private mutating func incrementRotationFoul(_ player: Int) {
            let previous = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state["rotationStateV1"]?["consecutiveFouls"]?[String(player)]))
            let next = previous >= 3 ? 1 : previous + 1
            setNested(["rotationStateV1", "consecutiveFouls", String(player)], .number(next))
            appendCommonEvent("FoulCount", "consecutive_foul", [
                "player": .number(Double(player)), "count": .number(next), "actualSequence": .number(previous + 1),
                "cycle": .bool(true), "threeFoulRule": .bool(false)
            ])
            replaceCurrentFoulMarker(next)
        }

        /// The 14-1 branch of `foulEvent()`: -1, consecutive count, FoulCount; the third consecutive foul adds -15, clears the
        /// table, advances the rack and lets the fouler break again (FoulPenalty -16). `threeFoul` is always true after restore().
        private mutating func straightPoolFoul(_ player: Int) {
            setPair("scores", player, pair("scores", player) - 1)
            let previous = PolysciasThreeCushion.jsNumber(PolysciasPool.orZeroValue(state["straightPoolStateV1"]?["consecutiveFouls"]?[String(player)]))
            let streak = previous + 1
            setNested(["straightPoolStateV1", "consecutiveFouls", String(player)], .number(streak))
            let threeFoulRule = state["straightPoolSettingsV1"]?["threeFoul"] != .bool(false)
            appendCommonEvent("FoulCount", "consecutive_foul", [
                "player": .number(Double(player)), "count": .number(streak), "threeFoulRule": .bool(threeFoulRule), "discipline": .string("straightPool")
            ])
            replaceCurrentFoulMarker(streak)
            if streak >= 3 && threeFoulRule {
                setPair("scores", player, pair("scores", player) - 15)
                setNested(["straightPoolStateV1", "consecutiveFouls", String(player)], .number(0))
                state["usedBalls"] = .array([])
                let rack = number("rack") + 1
                state["rack"] = .number(rack)
                setNested(["straightPoolStateV1", "rackCycle"], .number(rack))
                state["current"] = .number(Double(player))
                state["forceNewRow"] = .bool(true)
                appendCommonEvent("FoulPenalty", "straight_pool_three_foul", ["player": .number(Double(player)), "penalty": .number(-16), "nextBreaker": .number(Double(player))])
                setNested(["straightPoolStateV1", "phase"], .string("playing"))
                state["foulLocked"] = .bool(false)
                state["turnLockReasonV62"] = .null
            } else {
                beginManualTurnChange("foul")
            }
        }

        /// `straightPoolSpotAndMaybeRerackV1([], "legal_shot", shooter)`: with 14 balls down the table is re-racked; the
        /// shooter's run continues. The re-rack notice is screen-only.
        private mutating func straightPoolSpotAndMaybeRerack(shooter: Int) {
            guard usedBallCount >= 14 else { return }
            let used = array("usedBalls")
            let remaining = (1...15).map(Double.init).filter { !used.contains(.number($0)) }
            let fullRack = usedBallCount >= 15
            let breakBall: PolysciasJSONValue = fullRack ? .null : (remaining.first.map { .number($0) } ?? .null)
            let run = PolysciasThreeCushion.orZero(pair("currentRun", shooter))
            var reracks: [PolysciasJSONValue] = []
            if case .array(let existing)? = state["straightPoolStateV1"]?["rerackEvents"] { reracks = existing }
            reracks.append(.object([
                "rack": .number(PolysciasThreeCushion.jsNumber(state["rack"])), "inning": .number(PolysciasThreeCushion.jsNumber(state["inning"])),
                "player": .number(Double(shooter)), "breakBall": breakBall, "fullRack": .bool(fullRack), "run": .number(run), "at": .string(now)
            ]))
            setNested(["straightPoolStateV1", "rerackEvents"], .array(reracks))
            appendCommonEvent("Rerack", "straight_pool_rerack", [
                "player": .number(Double(shooter)), "breakBall": breakBall, "fullRack": .bool(fullRack), "continuedRun": .number(run)
            ])
            state["usedBalls"] = .array([])
            let rack = number("rack") + 1
            state["rack"] = .number(rack)
            setNested(["straightPoolStateV1", "rackCycle"], .number(rack))
            state["forceNewRow"] = .bool(true)
        }

        /// `resolvePendingSafetyV62(outcome, causedBy, actor)`.
        private mutating func resolvePendingSafety(outcome: String, causedBy: String, actor: Int) {
            guard let item = object("pendingSafetyV62") else { return }
            var details: [String: PolysciasJSONValue] = ["outcome": .string(outcome), "causedBy": .string(causedBy), "actor": .number(Double(actor))]
            details["player"] = item["player"]; details["opponent"] = item["opponent"]
            details["sourceRack"] = item["rack"]; details["sourceInning"] = item["inning"]
            recordAnalysisEvent("safety_result", details)
            state["pendingSafetyV62"] = .null
        }

        /// `resolvePendingFoulV63(outcome, causedBy, actor, pointsAllowed)`.
        private mutating func resolvePendingFoul(outcome: String, causedBy: String, actor: Int, pointsAllowed: Double) {
            guard let item = object("pendingFoulV63") else { return }
            var details: [String: PolysciasJSONValue] = ["outcome": .string(outcome), "causedBy": .string(causedBy), "actor": .number(Double(actor)),
                                                         "pointsAllowed": .number(PolysciasThreeCushion.orZero(pointsAllowed))]
            details["player"] = item["player"]; details["opponent"] = item["opponent"]
            details["sourceRack"] = item["rack"]; details["sourceInning"] = item["inning"]
            recordAnalysisEvent("foul_result", details)
            state["pendingFoulV63"] = .null
        }

        // MARK: Log rows

        /// `ensureCurrentRow()`: index of the row for the current rack and inning (created when needed).
        private mutating func ensureCurrentRow() -> Int {
            var rows = array("rows")
            let inning = state["inning"] ?? .null, rack = state["rack"] ?? .null
            if bool("forceNewRow") || rows.isEmpty || rows[rows.count - 1]["inning"] != inning || rows[rows.count - 1]["rack"] != rack {
                rows.append(.object(["rack": rack, "inning": inning, "label": .string(PolysciasThreeCushion.jsString(inning)), "p1": .array([]), "p2": .array([])]))
                state["rows"] = .array(rows)
                state["forceNewRow"] = .bool(false)
            }
            return rows.count - 1
        }

        /// `addItemToCurrent(item)`.
        private mutating func addItemToCurrent(_ item: PolysciasJSONValue) {
            let index = ensureCurrentRow()
            let side = current == 1 ? "p1" : "p2"
            mutateRow(index, side) { $0.append(item) }
        }

        /// `replaceCurrentFoulMarkerV1(count)`.
        private mutating func replaceCurrentFoulMarker(_ count: Double) {
            let index = ensureCurrentRow()
            let side = current == 1 ? "p1" : "p2"
            mutateRow(index, side) { items in
                let position = max(items.lastIndex(of: .string("F")) ?? -1, items.lastIndex(of: .string("f")) ?? -1)
                guard position >= 0 else { return }
                if count == 2 { items[position] = .string("2 Fouls") }
                if count == 3 { items[position] = .string("3 Fouls!") }
            }
        }

        private mutating func mutateRow(_ index: Int, _ side: String, _ change: (inout [PolysciasJSONValue]) -> Void) {
            var rows = array("rows")
            guard rows.indices.contains(index), case .object(var row) = rows[index], case .array(var items)? = row[side] else { return }
            change(&items)
            row[side] = .array(items)
            rows[index] = .object(row)
            state["rows"] = .array(rows)
        }

        // MARK: Events

        /// `appendCommonEventV700(type, sourceType, details)`.
        private mutating func appendCommonEvent(_ type: String, _ sourceType: String, _ details: [String: PolysciasJSONValue]) {
            let sequence = number("commonEventSequenceV7") + 1
            let identity = number("commonEventIdentitySequenceV72") + 1
            state["commonEventSequenceV7"] = .number(sequence)
            state["commonEventIdentitySequenceV72"] = .number(identity)
            let rackSource = PolysciasThreeCushion.nonNullish(details["rack"]) ?? state["rack"]
            let inningSource = PolysciasThreeCushion.nonNullish(details["inning"]) ?? state["inning"]
            let playerSource = PolysciasThreeCushion.nonNullish(details["player"]) ?? .number(Double(current))
            let event: PolysciasJSONValue = .object([
                "id": .string("v7e\(PolysciasInProgressSnapshot.jsNumberToString(sequence))_u\(PolysciasInProgressSnapshot.jsNumberToString(identity))"),
                "sequence": .number(sequence), "schemaVersion": .number(5), "type": .string(type), "sourceType": .string(sourceType),
                "gameType": .string(rule.id), "occurredAt": .string(now),
                "rackNumber": .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(rackSource), 1)),
                "inningNumber": .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(inningSource), 1)),
                "player": .number(PolysciasThreeCushion.jsNumber(playerSource) == 2 ? 2 : 1),
                "data": .object(details)
            ])
            state["commonEventsV7"] = .array(array("commonEventsV7") + [event])
            let journalSequence = number("commonEventJournalSequenceV72") + 1
            state["commonEventJournalSequenceV72"] = .number(journalSequence)
            state["commonEventJournalV72"] = .array(array("commonEventJournalV72") + [.object(["journalSequence": .number(journalSequence), "status": .string("active"), "event": event])])
        }

        /// `scoreStateForPlayerV710(player)`.
        private func scoreState(_ player: Int) -> (total: Double, rack: Double, run: Double) {
            (PolysciasThreeCushion.orZero(pair("scores", player)), PolysciasThreeCushion.orZero(pair("rackScores", player)), PolysciasThreeCushion.orZero(pair("currentRun", player)))
        }

        /// `buildGameplayEventDataV710(sourceType, details)`.
        private func gameplayEventData(_ sourceType: String, _ details: [String: PolysciasJSONValue]) -> [String: PolysciasJSONValue] {
            let playerSource = PolysciasThreeCushion.nonNullish(details["player"]) ?? .number(Double(current))
            let player = PolysciasThreeCushion.jsNumber(playerSource) == 2 ? 2 : 1
            let score = scoreState(player)
            var out = details
            switch sourceType {
            case "ball_pocketed":
                let pointsSource = PolysciasThreeCushion.nonNullish(details["points"]) ?? details["ball"]
                let points = PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(pointsSource))
                out["player"] = .number(Double(player)); out["action"] = .string("pocket")
                out["ball"] = .number(PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(details["ball"])))
                out["points"] = .number(points); out["legal"] = .bool(true)
                out["scoreBefore"] = .number(max(0, score.total - points)); out["scoreAfter"] = .number(score.total)
                out["rackScoreBefore"] = .number(max(0, score.rack - points)); out["rackScoreAfter"] = .number(score.rack)
                out["runBefore"] = .number(max(0, score.run - points)); out["runAfter"] = .number(score.run)
                out["ballsRemainingAfter"] = .number(max(0, rule.ballCount - Double(usedBallCount)))
                out["turnContinues"] = .bool(true)
            case "safety":
                out["player"] = .number(Double(player)); out["declared"] = .bool(true)
                out["outcome"] = PolysciasThreeCushion.jsTruthy(details["result"]) ? details["result"]! : .string("pending_auto_judgement")
                out["scoreAtAction"] = .number(score.total)
                out["runBeforeEnd"] = .number(PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(PolysciasThreeCushion.nonNullish(details["runBeforeEnd"]) ?? .number(score.run))))
                out["requiresTurnChange"] = .bool(rule.safetyRequiresTurnChange); out["nextPlayer"] = .number(player == 1 ? 2 : 1)
            case "foul":
                out["player"] = .number(Double(player))
                out["foulType"] = PolysciasThreeCushion.jsTruthy(details["foulType"]) ? details["foulType"]! : .string("unspecified")
                out["scoreAtAction"] = .number(score.total)
                out["runBeforeEnd"] = .number(PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(PolysciasThreeCushion.nonNullish(details["runBeforeEnd"]) ?? .number(score.run))))
                out["requiresTurnChange"] = .bool(rule.foulRequiresTurnChange); out["nextPlayer"] = .number(player == 1 ? 2 : 1)
            case "player_switch":
                let fromSource = PolysciasThreeCushion.nonNullish(details["fromPlayer"]) ?? .number(Double(player))
                let from: Double = PolysciasThreeCushion.jsNumber(fromSource) == 2 ? 2 : 1
                let toSource = PolysciasThreeCushion.nonNullish(details["toPlayer"]) ?? .number(from == 1 ? 2 : 1)
                let to: Double = PolysciasThreeCushion.jsNumber(toSource) == 2 ? 2 : 1
                let increments = to == PolysciasThreeCushion.jsNumber(state["startingPlayer"])
                let inningBefore = PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["inning"]), 1)
                out["player"] = .number(from); out["fromPlayer"] = .number(from); out["toPlayer"] = .number(to)
                out["reason"] = PolysciasThreeCushion.jsTruthy(details["reason"]) ? details["reason"]! : .string("miss")
                out["inningBefore"] = .number(inningBefore); out["inningAfter"] = .number(inningBefore + (increments ? 1 : 0))
                out["incrementsInning"] = .bool(increments)
                out["runBeforeEnd"] = .number(PolysciasThreeCushion.orZero(PolysciasThreeCushion.jsNumber(details["runBeforeEnd"])))
            default:
                break
            }
            return out
        }

        /// `recordAnalysisEventV60(type, details, {skipCommon})` (with `recordCommonEventV7` first unless skipped).
        private mutating func recordAnalysisEvent(_ type: String, _ details: [String: PolysciasJSONValue], skipCommon: Bool = false) {
            if !skipCommon, let commonType = PolysciasPool.commonEventTypes[type] {
                appendCommonEvent(commonType, type, gameplayEventData(type, details))
            }
            let sequence = number("analysisEventSequenceV60") + 1
            state["analysisEventSequenceV60"] = .number(sequence)
            let playerSource = PolysciasThreeCushion.nonNullish(details["player"]) ?? .number(Double(current))
            var event: [String: PolysciasJSONValue] = [
                "id": .string("e\(PolysciasInProgressSnapshot.jsNumberToString(sequence))"), "sequence": .number(sequence), "type": .string(type),
                "occurredAt": .string(now),
                "rack": .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["rack"]), 1)),
                "inning": .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(state["inning"]), 1)),
                "player": .number(PolysciasThreeCushion.jsNumber(playerSource) == 2 ? 2 : 1),
                "scores": .object([
                    "total": .object(["1": .number(PolysciasThreeCushion.orZero(pair("scores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("scores", 2)))]),
                    "rack": .object(["1": .number(PolysciasThreeCushion.orZero(pair("rackScores", 1))), "2": .number(PolysciasThreeCushion.orZero(pair("rackScores", 2)))])
                ])
            ]
            for (key, value) in details { event[key] = value } // `...details`
            state["analysisEventsV60"] = .array(array("analysisEventsV60") + [.object(event)])
        }

        /// `registerUndoInEventJournalV720(beforeEvents, afterEvents)`.
        private mutating func registerUndo(before: [PolysciasJSONValue], after: [PolysciasJSONValue]) {
            let afterIds = after.compactMap { event -> PolysciasJSONValue? in
                guard let id = event["id"], PolysciasThreeCushion.jsTruthy(id) else { return nil }
                return id
            }
            // `afterIds.has(id)` / `removedIds.has(eventId)`: Set membership, so object/array IDs (separate JSON copies) never match.
            let removed = before.filter { event in
                guard let id = event["id"], PolysciasThreeCushion.jsTruthy(id) else { return false }
                return !afterIds.contains { PolysciasPool.sameValue($0, id) }
            }
            if removed.isEmpty { return }
            let undoOperation = number("undoOperationSequenceV72") + 1
            state["undoOperationSequenceV72"] = .number(undoOperation)
            var pending: [PolysciasJSONValue] = [] // `new Set(removed ids)`
            for id in removed.compactMap({ $0["id"] }) where !pending.contains(where: { PolysciasPool.sameValue($0, id) }) { pending.append(id) }
            var journal = array("commonEventJournalV72")
            for index in journal.indices.reversed() {
                guard case .object(var entry) = journal[index], let eventId = entry["event"]?["id"],
                      let position = pending.firstIndex(where: { PolysciasPool.sameValue($0, eventId) }), entry["status"] == .string("active") else { continue }
                entry["status"] = .string("undone"); entry["undoneAt"] = .string(now); entry["undoOperation"] = .number(undoOperation)
                journal[index] = .object(entry)
                pending.remove(at: position)
                if pending.isEmpty { break }
            }
            let journalSequence = number("commonEventJournalSequenceV72") + 1
            state["commonEventJournalSequenceV72"] = .number(journalSequence)
            journal.append(.object([
                "journalSequence": .number(journalSequence), "status": .string("audit"),
                "event": .object([
                    "id": .string("v7undo\(PolysciasInProgressSnapshot.jsNumberToString(undoOperation))"), "schemaVersion": .number(5),
                    "type": .string("Undo"), "sourceType": .string("undo"), "gameType": .string(rule.id), "occurredAt": .string(now),
                    "rackNumber": state["rack"] ?? .null, "inningNumber": state["inning"] ?? .null, "player": state["current"] ?? .null,
                    "data": .object([
                        "undoOperation": .number(undoOperation),
                        "invalidatedEventIds": .array(removed.map { $0["id"] ?? .null }),
                        "invalidatedEventTypes": .array(removed.map { $0["type"] ?? .null })
                    ])
                ])
            ]))
            state["commonEventJournalV72"] = .array(journal)
        }

        // MARK: Field access (types are checked on entry)

        private func number(_ key: String) -> Double { if case .number(let value)? = state[key] { return value }; return .nan }
        private func bool(_ key: String) -> Bool { state[key] == .bool(true) }
        private func array(_ key: String) -> [PolysciasJSONValue] { if case .array(let value)? = state[key] { return value }; return [] }
        private func object(_ key: String) -> [String: PolysciasJSONValue]? { if case .object(let value)? = state[key] { return value }; return nil }
        private func pair(_ key: String, _ player: Int) -> Double {
            if case .number(let value)? = state[key]?[String(player)] { return value }
            return .nan
        }
        private mutating func setPair(_ key: String, _ player: Int, _ value: Double) { setNested([key, String(player)], .number(value)) }
        private mutating func setNested(_ path: [String], _ value: PolysciasJSONValue) {
            guard let first = path.first else { return }
            var top = state[first] ?? .null
            top.setValue(value, at: path.dropFirst())
            state[first] = top
        }
        private var usedBallCount: Int { array("usedBalls").count }
        private func hasUsedBall(_ ball: Double) -> Bool { array("usedBalls").contains(.number(ball)) }
        private mutating func addUsedBall(_ ball: Double) {
            if !hasUsedBall(ball) { state["usedBalls"] = .array(array("usedBalls") + [.number(ball)]) }
        }
        /// `usedBalls.delete(ball)`.
        private mutating func removeUsedBall(_ ball: Double) {
            state["usedBalls"] = .array(array("usedBalls").filter { $0 != .number(ball) })
        }
    }

    // MARK: restore()

    /// The Web `restore(state)` followed by the `closeBreakResultPromptV61()` it ends with, as a function on snapshots.
    /// Returns nil for an incomplete snapshot or for values the Web engine would throw on or turn into another shape.
    static func restore(_ s: [String: PolysciasJSONValue]) -> [String: PolysciasJSONValue]? {
        let keys = s["activeGameTypeV1"] == .string("eightBall") ? snapshotKeys + ["eightBallState"] : snapshotKeys
        guard Set(s.keys) == Set(keys) else { return nil }
        func v(_ key: String) -> PolysciasJSONValue { s[key] ?? .null }
        func truthy(_ key: String) -> Bool { PolysciasThreeCushion.jsTruthy(s[key]) }
        func pair(_ a: Double, _ b: Double) -> PolysciasJSONValue { .object(["1": .number(a), "2": .number(b)]) }
        var o: [String: PolysciasJSONValue] = [:]
        o["eightBallState"] = s["eightBallState"]
        o["activeGameTypeV1"] = truthy("activeGameTypeV1") ? v("activeGameTypeV1") : .string("rotation")
        guard let jpa = objectCopyOrDefault(v("jpa9SkillLevelsV1"), pair(5, 5)) else { return nil }
        o["jpa9SkillLevelsV1"] = jpa
        guard let dead = setFrom(v("deadBallsV1"), allowNullish: true) else { return nil }
        o["deadBallsV1"] = dead
        o["jpaLastPocketV1"] = truthy("jpaLastPocketV1") ? v("jpaLastPocketV1") : .null
        o["jpaDeadEventsV1"] = arrayOrEmpty(v("jpaDeadEventsV1"))
        let nineDefaults: [String: PolysciasJSONValue] = ["breakRule": .string("winner"), "threeFoul": .bool(true), "pushOut": .bool(false), "illegalBreak": .bool(true),
                                                          "recordMode": .string("detail"), "nineOnFoot": .bool(false), "breakBox": .bool(false)]
        guard let nine = spreadWithForced(v("nineBallSettingsV1"), nineDefaults) else { return nil }
        o["nineBallSettingsV1"] = nine
        o["nineBallStateV1"] = truthy("nineBallStateV1") ? v("nineBallStateV1") : .object(["consecutiveFouls": pair(0, 0), "ballInHandFor": .null, "initialBreaker": .number(1), "rackResults": .array([])])
        var tenDefaults = nineDefaults; tenDefaults.removeValue(forKey: "nineOnFoot")
        guard let ten = spreadWithForced(v("tenBallSettingsV1"), tenDefaults) else { return nil }
        o["tenBallSettingsV1"] = ten
        o["tenBallStateV1"] = truthy("tenBallStateV1") ? v("tenBallStateV1") : .object(["consecutiveFouls": pair(0, 0), "ballInHandFor": .null, "initialBreaker": .number(1), "rackResults": .array([]), "spotEvents": .array([])])
        o["rotationStateV1"] = truthy("rotationStateV1") ? v("rotationStateV1") : .object(["consecutiveFouls": pair(0, 0)])
        guard let straightSettings = spreadWithForced(v("straightPoolSettingsV1"), ["threeFoul": .bool(true), "openingBreak": .bool(false), "recordMode": .string("detail")]) else { return nil }
        o["straightPoolSettingsV1"] = straightSettings
        if truthy("straightPoolStateV1") {
            guard case .object(var straight) = v("straightPoolStateV1") else { return nil }
            straight["openingBreaker"] = .null; straight["phase"] = .string("playing")
            o["straightPoolStateV1"] = .object(straight)
        } else {
            o["straightPoolStateV1"] = .object(["consecutiveFouls": pair(0, 0), "openingBreaker": .null, "phase": .string("playing"), "rackCycle": .number(1),
                                                "spotEvents": .array([]), "rerackEvents": .array([]), "openingBreakEvents": .array([])])
        }
        o["threeCushionSettingsV1"] = .object(["variant": .string("threeCushion"), "drawAt25": .bool(true)])
        o["threeCushionStateV1"] = truthy("threeCushionStateV1") ? v("threeCushionStateV1") : .object([
            "currentRun": .number(0), "currentInning": .number(1), "startingPlayer": truthy("startingPlayer") ? v("startingPlayer") : .number(1),
            "completedTurns": pair(0, 0), "highRun": pair(0, 0), "innings": .array([])])
        for key in ["current", "startingPlayer", "rack", "inning", "rackEnded", "foulLocked", "forceNewRow", "gameEnded", "gameSetDismissed"] { o[key] = v(key) }
        for key in ["goals", "scores", "rackScores", "breakCount", "currentRun", "maxRun", "safety", "fouls"] {
            guard let spread = objectSpread(v(key)) else { return nil }
            o[key] = spread
        }
        guard let misses = objectCopyOrDefault(v("misses"), pair(0, 0)) else { return nil }
        o["misses"] = misses
        guard let used = setFrom(v("usedBalls"), allowNullish: true, allowFalsy: false) else { return nil }
        o["usedBalls"] = used
        guard case .array = v("rows") else { return nil } // JSON.parse(JSON.stringify(undefined)) throws; null breaks the log
        o["rows"] = v("rows")
        o["reviewMode"] = .bool(truthy("reviewMode"))
        o["nextBreakPlayer"] = PolysciasThreeCushion.nonNullish(s["nextBreakPlayer"]) ?? v("current")
        o["currentGameRecordSaved"] = .bool(truthy("currentGameRecordSaved"))
        o["currentGameRecordIdV100"] = truthy("currentGameRecordIdV100") ? v("currentGameRecordIdV100") : .null
        // `state.x || <current global> || null`: the global (previous match) is not known here.
        guard truthy("currentGameSessionIdV104"), truthy("currentGameStartedAt") else { return nil }
        o["currentGameSessionIdV104"] = v("currentGameSessionIdV104")
        o["currentGameStartedAt"] = v("currentGameStartedAt")
        o["playerNames"] = v("playerNames") // snapshot() reads the names from the screen; restore() does not set them
        guard let selected = objectCopyOrDefault(v("selectedRegisteredPlayer"), .object(["1": .null, "2": .null])) else { return nil }
        o["selectedRegisteredPlayer"] = selected
        o["currentMatchCategoryV38"] = .string(PolysciasThreeCushion.jsStringOrEmpty(s["currentMatchCategoryV38"]))
        o["currentMatchSeasonV38"] = .string(PolysciasThreeCushion.jsStringOrEmpty(s["currentMatchSeasonV38"]))
        o["recordingModeV611"] = .string(v("recordingModeV611") == .string("simple") ? "simple" : "detail")
        let emptyReflection: PolysciasJSONValue = .object(["mood": .string(""), "mental": .array([]), "technicalNote": .string(""), "nextFocus": .string(""), "freeMemo": .string("")])
        o["currentGameReflectionV840"] = truthy("currentGameReflectionV840") ? v("currentGameReflectionV840") : emptyReflection
        o["currentPlayerReflectionsV841"] = truthy("currentPlayerReflectionsV841") ? v("currentPlayerReflectionsV841") : .object(["1": emptyReflection, "2": emptyReflection])
        let analysis = arrayOrEmpty(v("analysisEventsV60")), common = arrayOrEmpty(v("commonEventsV7")), journal = arrayOrEmpty(v("commonEventJournalV72"))
        guard case .array(let analysisItems) = analysis, case .array(let commonItems) = common, case .array(let journalItems) = journal else { return nil }
        o["analysisEventsV60"] = analysis
        o["analysisEventSequenceV60"] = .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s["analysisEventSequenceV60"]), Double(analysisItems.count)))
        o["commonEventsV7"] = common
        let commonSequence = PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s["commonEventSequenceV7"]), Double(commonItems.count))
        o["commonEventSequenceV7"] = .number(commonSequence)
        o["commonEventJournalV72"] = journal
        o["commonEventJournalSequenceV72"] = .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s["commonEventJournalSequenceV72"]), Double(journalItems.count)))
        o["commonEventIdentitySequenceV72"] = .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s["commonEventIdentitySequenceV72"]), commonSequence))
        o["undoOperationSequenceV72"] = .number(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(s["undoOperationSequenceV72"]), 0))
        guard setFrom(v("pendingBreakBallsV696"), allowNullish: true) != nil else { return nil } // new Set(x || []) must not throw
        o["pendingSafetyV62"] = truthy("pendingSafetyV62") ? (objectSpread(v("pendingSafetyV62")) ?? .null) : .null
        o["pendingFoulV63"] = truthy("pendingFoulV63") ? (objectSpread(v("pendingFoulV63")) ?? .null) : .null
        if truthy("pendingSafetyV62"), objectSpread(v("pendingSafetyV62")) == nil { return nil }
        if truthy("pendingFoulV63"), objectSpread(v("pendingFoulV63")) == nil { return nil }
        o["turnLockReasonV62"] = PolysciasThreeCushion.nonNullish(s["turnLockReasonV62"]) ?? .null
        o["pushOutStateV730"] = truthy("pushOutStateV730") ? v("pushOutStateV730") : .null
        guard let pushOutBalls = setFrom(v("pushOutInputBallsV730"), allowNullish: true) else { return nil }
        o["pushOutInputBallsV730"] = pushOutBalls
        o["pushOutInputScratchV730"] = .bool(truthy("pushOutInputScratchV730"))
        o["breakUndoRestoreV697"] = truthy("breakUndoRestoreV697") ? v("breakUndoRestoreV697") : .null
        // closeBreakResultPromptV61(): the break prompt is closed and its selection reset.
        o["pendingBreakPlayerV61"] = .null
        o["pendingBreakRackV61"] = .null
        resetBreakPromptSelection(&o)
        return o
    }

    /// `resetBreakPromptSelectionV695()` (state part).
    static func resetBreakPromptSelection(_ o: inout [String: PolysciasJSONValue]) {
        o["pendingBreakResultV695"] = .null
        o["pendingBreakPushOutV695"] = .bool(false)
        o["pendingBreakBallsV696"] = .array([])
        o["pendingBreakNoInV702"] = .bool(false)
        o["pendingBreakPreFoulV1"] = .bool(false)
        o["pendingBreakScratchV696"] = .bool(false)
        o["pendingBreakIllegalV696"] = .bool(false)
        o["pendingBreakStartsNextRackV1"] = .bool(false)
        o["rackBreakPromptQueuedV1"] = .bool(false)
    }

    /// `x ? {...x} : fallback` (a truthy non-object is refused).
    static func objectCopyOrDefault(_ value: PolysciasJSONValue, _ fallback: PolysciasJSONValue) -> PolysciasJSONValue? {
        guard PolysciasThreeCushion.jsTruthy(value) else { return fallback }
        if case .object = value { return value }
        return nil
    }

    /// `{...x}` for an object, null or missing (anything else is refused).
    static func objectSpread(_ value: PolysciasJSONValue) -> PolysciasJSONValue? {
        switch value {
        case .object: return value
        case .null: return .object([:])
        default: return nil
        }
    }

    /// `x ? {...x, ...forced} : forced` for settings objects.
    static func spreadWithForced(_ value: PolysciasJSONValue, _ forced: [String: PolysciasJSONValue]) -> PolysciasJSONValue? {
        guard PolysciasThreeCushion.jsTruthy(value) else { return .object(forced) }
        guard case .object(var object) = value else { return nil }
        for (key, item) in forced { object[key] = item }
        return .object(object)
    }

    /// `Array.isArray(x) ? copy : []`.
    static func arrayOrEmpty(_ value: PolysciasJSONValue) -> PolysciasJSONValue {
        if case .array = value { return value }
        return .array([])
    }

    /// A JSON value that JavaScript compares by value (`===` / SameValueZero). Objects and arrays are compared by reference,
    /// and every JSON copy in the Web engine is a new reference, so two of them are never the same value there.
    static func isPrimitive(_ value: PolysciasJSONValue) -> Bool {
        switch value {
        case .null, .bool, .number, .string: return true
        case .array, .object: return false
        }
    }

    /// `===` for values that went through separate JSON copies (objects / arrays never match).
    static func sameValue(_ a: PolysciasJSONValue, _ b: PolysciasJSONValue) -> Bool {
        isPrimitive(a) && isPrimitive(b) && a == b
    }

    /// `[...new Set(x)]`: insertion order, duplicates removed. Strings, numbers, booleans and objects are refused, and so
    /// is an array with object/array elements (a JS Set keeps equal-looking objects apart by reference; Codex NP3 review).
    static func setFrom(_ value: PolysciasJSONValue, allowNullish: Bool, allowFalsy: Bool = true) -> PolysciasJSONValue? {
        switch value {
        case .null: return allowNullish ? .array([]) : nil
        case .array(let items):
            guard items.allSatisfy(isPrimitive) else { return nil }
            var out: [PolysciasJSONValue] = []
            for item in items where !out.contains(item) { out.append(item) }
            return .array(out)
        case .bool(false), .number(0), .string(""):
            return allowFalsy ? .array([]) : nil // `new Set(x || [])`
        default:
            return nil
        }
    }

    /// `x || 0` as a JSON value (missing / falsy -> 0).
    static func orZeroValue(_ value: PolysciasJSONValue?) -> PolysciasJSONValue {
        PolysciasThreeCushion.jsTruthy(value) ? value! : .number(0)
    }

    /// The values the ported operations rely on, after `restore()`.
    /// Gate2 (2026-11-25): the break-Undo memo the Web engine leaves after a confirmed break (`saveBreakResultV61`:
    /// `breakUndoRestoreV697 = {undoDepth: undoHistory.length, payload: undoPromptPayloadV697}`) is accepted in exactly that shape;
    /// any other shape is still refused. 37 of Codex's 51 public-Web Pool saves carry it (Rotation, 9-Ball, 10-Ball, JPA).
    static func isBreakUndoMemoInDomain(_ value: PolysciasJSONValue?, ballCount: Double) -> Bool {
        guard let value, value != .null else { return true }
        guard case .object(let memo) = value, Set(memo.keys) == ["undoDepth", "payload"],
              case .number(let depth)? = memo["undoDepth"], depth >= 0, depth == depth.rounded(), depth <= Double(undoLimit),
              case .object(let payload)? = memo["payload"],
              Set(payload.keys) == ["player", "rackNumber", "pocketedBalls", "noIn", "preBreakFoul", "scratch", "illegalBreak", "pushOut"],
              case .number(let player)? = payload["player"], player == 1 || player == 2,
              case .number? = payload["rackNumber"],
              case .array(let balls)? = payload["pocketedBalls"], isBallList(balls, ballCount: ballCount),
              ["noIn", "preBreakFoul", "scratch", "illegalBreak", "pushOut"].allSatisfy({ if case .bool? = payload[$0] { return true }; return false })
        else { return false }
        return true
    }

    /// Ball numbers of the discipline (integers 1...ballCount), no repeats (r2, Codex malformed review: e.g. [999] is refused).
    static func isBallList(_ balls: [PolysciasJSONValue], ballCount: Double) -> Bool {
        var seen: Set<Double> = []
        for item in balls {
            guard case .number(let ball) = item, ball == ball.rounded(), ball >= 1, ball <= ballCount, seen.insert(ball).inserted else { return false }
        }
        return true
    }

    /// The break-screen values of a SAVED state, checked before `resume` uses them (restore() clears them, so the domain check of
    /// the restored state never sees them). r2, Codex malformed review: pendingBreakPlayerV61 = 3 was accepted.
    static func savedBreakScreenInDomain(_ s: [String: PolysciasJSONValue], ballCount: Double) -> Bool {
        func nullOrBool(_ key: String) -> Bool { switch s[key] { case nil, .null?, .bool?: return true; default: return false } }
        switch s["pendingBreakPlayerV61"] {
        case nil, .null?: break
        case .number(let player)? where player == 1 || player == 2: break
        default: return false
        }
        switch s["pendingBreakRackV61"] { case nil, .null?, .number?: break; default: return false }
        switch s["pendingBreakBallsV696"] {
        case nil, .null?: break
        case .array(let balls)?: guard isBallList(balls, ballCount: ballCount) else { return false }
        default: return false
        }
        return ["pendingBreakNoInV702", "pendingBreakPreFoulV1", "pendingBreakScratchV696", "pendingBreakIllegalV696", "pendingBreakPushOutV695",
                "pendingBreakStartsNextRackV1"].allSatisfy(nullOrBool)
    }

    static func isInDomain(_ s: [String: PolysciasJSONValue], discipline: Discipline) -> Bool {
        func isPair(_ key: String) -> Bool {
            guard case .object(let object)? = s[key], object.count == 2, case .number? = object["1"], case .number? = object["2"] else { return false }
            return true
        }
        func isNumber(_ key: String) -> Bool { if case .number? = s[key] { return true }; return false }
        func isBool(_ key: String) -> Bool { if case .bool? = s[key] { return true }; return false }
        guard case .number(let current)? = s["current"], current == 1 || current == 2,
              isNumber("startingPlayer"), isNumber("rack"), isNumber("inning"), isNumber("nextBreakPlayer"),
              ["goals", "scores", "rackScores", "currentRun", "maxRun", "safety", "fouls", "misses"].allSatisfy(isPair),
              ["rackEnded", "foulLocked", "forceNewRow", "gameEnded", "gameSetDismissed"].allSatisfy(isBool),
              isBreakUndoMemoInDomain(s["breakUndoRestoreV697"], ballCount: rule(discipline).ballCount) else { return false }
        if s["pushOutStateV730"] != .null {
            // A push-out window exists only in 9/10-Ball (potential path); Rotation and 14-1 have push-out disabled by rule.
            guard discipline == .nineBall || discipline == .tenBall, case .object(let window)? = s["pushOutStateV730"], case .string? = window["stage"] else { return false }
        }
        let ballCount = rule(discipline).ballCount
        guard case .array(let used)? = s["usedBalls"], used.allSatisfy({ item in
            if case .number(let ball) = item { return ball == ball.rounded() && ball >= 1 && ball <= ballCount }
            return false
        }) else { return false }
        guard case .array(let rows)? = s["rows"], rows.allSatisfy({ row in
            guard case .object(let object) = row, case .number? = object["rack"], case .number? = object["inning"],
                  case .array? = object["p1"], case .array? = object["p2"] else { return false }
            return true
        }) else { return false }
        for key in ["pendingSafetyV62", "pendingFoulV63"] where s[key] != .null {
            guard case .object(let pending)? = s[key], case .number? = pending["player"], case .number? = pending["opponent"],
                  pending["rack"] != nil, pending["inning"] != nil else { return false }
        }
        switch s["turnLockReasonV62"] {
        case .null?, .string?: break
        default: return false
        }
        func hasFoulPair(_ key: String) -> Bool {
            guard case .object(let state)? = s[key], case .object(let fouls)? = state["consecutiveFouls"], fouls.count == 2,
                  case .number? = fouls["1"], case .number? = fouls["2"] else { return false }
            return true
        }
        switch discipline {
        case .rotation:
            guard hasFoulPair("rotationStateV1") else { return false }
        case .straightPool:
            guard hasFoulPair("straightPoolStateV1"), case .array? = s["straightPoolStateV1"]?["rerackEvents"],
                  case .object? = s["straightPoolSettingsV1"] else { return false }
        case .eightBall:
            guard let low = s["eightBallState"]?["lowPlayer"], [.null, .number(1), .number(2)].contains(low),
                  case .array? = s["eightBallState"]?["rackResults"] else { return false }
        case .nineBall, .tenBall:
            let stateKey = discipline == .tenBall ? "tenBallStateV1" : "nineBallStateV1"
            guard hasFoulPair(stateKey), case .array? = s[stateKey]?["rackResults"] else { return false }
            switch s[stateKey]?["ballInHandFor"] {
            case .null?, .number?: break
            default: return false
            }
            if discipline == .tenBall { guard case .array? = s["tenBallStateV1"]?["spotEvents"] else { return false } }
        case .jpa9Ball:
            guard case .array(let dead)? = s["deadBallsV1"], dead.allSatisfy({ if case .number = $0 { return true }; return false }),
                  case .array? = s["jpaDeadEventsV1"] else { return false }
            // The JPA next rack (`startNextRackWith`, non-rack branch) uses nextBreakPlayer as a player key
            // (`endCurrentRun(nextBreakPlayer)`); another value would add a new key to currentRun in the Web engine.
            // Refused (Codex NP6 review), not approximated.
            guard case .number(let nextBreaker)? = s["nextBreakPlayer"], nextBreaker == 1 || nextBreaker == 2 else { return false }
            if s["jpaLastPocketV1"] != .null {
                guard case .object(let last)? = s["jpaLastPocketV1"], case .number? = last["ball"], case .number? = last["player"],
                      case .number? = last["rowIndex"], case .number? = last["itemIndex"], case .string? = last["side"] else { return false }
                switch last["before"] {
                case nil, .object?: break
                default: return false
                }
            }
        }
        return true
    }
}

extension PolysciasJSONValue {
    /// Sets a nested object value (creating intermediate objects as the JS assignment would require them to exist).
    mutating func setValue(_ value: PolysciasJSONValue, at path: ArraySlice<String>) {
        guard let key = path.first else { self = value; return }
        guard case .object(var object) = self else { return }
        var child = object[key] ?? .null
        child.setValue(value, at: path.dropFirst())
        object[key] = child
        self = .object(object)
    }
}
