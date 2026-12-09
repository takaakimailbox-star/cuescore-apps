import Foundation

// Polyscias full-native Gate2 (2026-11-25): the single in-progress match and its lifecycle, owned natively.
//
// The native key holds exactly one of:
//   - an in-progress archive (PolysciasInProgressArchive, difference-coded, up to 300 Undo): an active match;
//   - a lifecycle marker (format "polyscias.native.match-lifecycle"):
//       noActive   - no active match (completed, ended with Back, interrupted, replaced). The Build99 raw save is never read again;
//       completing - a completed record is being written to the history (the record and the ended match are inside);
//       returning  - the result's "Return to game" is removing that record again (the review state is inside).
// Without a native key the Build99 save carried over by the Gate1 migration is read (raw bytes, Build99 reader rules, never modified).
//
// Public Build99 behaviour kept (index.html): saveCurrentMatchRecord + persistCompletedMatchRecordsV162 (the in-progress save is gone after a
// completed record is stored), dismissOfficialResultToGameV1 (the record is removed, review mode), undo across the end, requestBackToPlayerInfo
// (confirm, then clearInProgressMatchV1: the match ends, nothing is added to the history), interruptNewMatchFromBreakV3, startProGame.
// Native ordering instead of the Web's single synchronous turn: every multi-key step first writes its intent into the native key, then the
// history, then the final native value; each write is verified by the store before the next starts. A failed or interrupted write never
// deletes the in-progress match or the previous history, and the intent is finished on retry or at the next launch.

public final class PolysciasNativeMatchSession {
    public typealias J = PolysciasJSONValue
    public static let nativeKey = "polyscias.native.inProgressMatch.v2"
    public static let legacyKey = "cueScore.inProgressMatch.v1"
    public static let historyKey = PolysciasMatchRecord.historyKey
    public static let playerLibraryKey = "rotationScoreboard.players.v1"
    static let lifecycleFormat = "polyscias.native.match-lifecycle"

    public enum Engine {
        case pool(PolysciasPool.Engine)
        case threeCushion(PolysciasThreeCushion.Engine)
    }

    public enum Operation: Equatable {
        case pocket(Int), switchTurn, safety, foul, undo, markDead
        case finishEight(PolysciasPool.Engine.EightFinish), incidentalEightBall(Int), eightRerack, eightOriginalRerack
        case breakShot(PolysciasPool.Engine.BreakSelection)
        /// Break screen controls (the screen's own state; saved like the Web screen keeps it in the in-progress save).
        case breakBall(Int), breakSpecial(String), breakPlayer(Int), breakSave
        case carom, caromSwitch
    }

    public enum LoadResult: Equatable {
        case noMatch
        case resumed(source: String, discipline: String, undoDepth: Int, undoImportStop: String?)
        /// A save exists but is outside the accepted domain; it is left untouched (not deleted).
        case refused(source: String)
        case readFailed(PolysciasStoreError)
        /// A completion / return intent could not be finished (for example a full device); nothing was deleted, the next launch retries.
        case recoveryFailed(String)
    }

    public enum StepOutcome: Equatable {
        case saved
        case notApplied
        /// The operation was applied in memory but could not be saved; the session is stopped (see `retrySave`).
        case saveFailed(PolysciasStoreError)
        /// Refused because an earlier save failed and has not been retried successfully.
        case stopped
        case noMatch
        /// The match ended and its completed record is in the history (the result screen follows).
        case completed(recordId: String)
    }

    /// What the break screen's Back button does now (`handleBreakResultBackV3`).
    public enum BreakBack: Equatable {
        /// Match-start break screen opened by a new match in this process: "ゲームを中断しますか？" (p3.d4631f77).
        case interruptConfirm
        /// Any other break screen that does not start the next rack: "ブレイク結果が未入力です" (p3.670540cd).
        case unenteredConfirm
        /// A next-rack break screen: closes directly.
        case close
    }

    enum Pending: Equatable {
        case save
        /// Completion: stage 1 intent, 2 history, 3 no-active marker.
        case completion(stage: Int, record: J, intent: String)
        /// Return to game: stage 2 history, 3 active archive.
        case returning(stage: Int, recordId: String, archive: String)
    }

    public let store: PolysciasNativeStore
    private let clock: () -> Date
    private let makeSessionId: () -> String
    public private(set) var engine: Engine?
    public private(set) var source: String?
    public private(set) var saveFailure: PolysciasStoreError?
    private var pending: Pending?
    /// Codex Review02: the review state a failed Return still has to adopt (kept with `.returning` until retry finishes it).
    private var pendingReturnEngine: Engine?
    /// The language and catalogs of the analysis texts in a completed record (the Web engine uses the UI language at that moment).
    public var language = "ja"
    public var catalog: PolysciasCatalog?
    /// The match was started (startProGame) in this process rather than resumed (the JPA goal label depends on it).
    public private(set) var startedThisLaunch = false
    /// `breakResultSourceV3`: "new-match" only for the break screen a new match opened in this process.
    public private(set) var breakSource = "game"
    /// The page values startProGame keeps (PolysciasMatchStart.carriedKeys) as the last match of this process left them.
    public private(set) var carry: [String: J] = PolysciasMatchStart.pageDefaults
    /// The completed record of the match on the result screen.
    public private(set) var lastCompletedRecordId: String?

    public init(store: PolysciasNativeStore, clock: @escaping () -> Date = Date.init, makeSessionId: @escaping () -> String = { UUID().uuidString.lowercased() }) {
        self.store = store
        self.clock = clock
        self.makeSessionId = makeSessionId
    }

    private var nowText: String { PolysciasClock.isoString(clock()) }

    public var snapshot: [String: J]? {
        switch engine { case .pool(let e)?: return e.snapshot(); case .threeCushion(let e)?: return e.snapshot(); case nil: return nil }
    }
    public var undoDepth: Int {
        switch engine { case .pool(let e)?: return e.undoDepth; case .threeCushion(let e)?: return e.undoDepth; case nil: return 0 }
    }
    private var undoHistory: [[String: J]] {
        switch engine { case .pool(let e)?: return e.undoHistory; case .threeCushion(let e)?: return e.undoHistory; case nil: return [] }
    }
    public var hasPendingWrite: Bool { pending != nil }

    /// The score screen payload for the current state (Pool disciplines and the 3 Cushion board), as the existing SwiftUI board expects it.
    public func scorePayload(language: String, catalog: PolysciasCatalog, timeZone: TimeZone = .current) -> J? {
        switch engine {
        case .pool(let e)?:
            return PolysciasScorePayloadBuilder.payload(snapshot: e.snapshot(), undoDepth: e.undoDepth, language: language, catalog: catalog,
                                                        timeZone: timeZone, canMarkDead: e.canMarkJPADeadNow, startedThisLaunch: startedThisLaunch)
        case .threeCushion(let e)?:
            return PolysciasScorePayloadBuilder.payload(snapshot: e.snapshot(), undoDepth: e.undoDepth, language: language, catalog: catalog,
                                                        timeZone: timeZone, canMarkDead: false, startedThisLaunch: startedThisLaunch)
        case nil:
            return nil
        }
    }

    // MARK: Lifecycle marker

    enum Marker: Equatable {
        case noActive(reason: String, sessionId: J)
        case completing(recordId: String, record: J, archive: String)
        case returning(recordId: String, archive: String)
    }

    static func encode(_ marker: Marker, at: String) throws -> String {
        var o: [String: J] = ["format": .string(lifecycleFormat), "version": .number(1), "at": .string(at)]
        switch marker {
        case .noActive(let reason, let sessionId): o["phase"] = .string("noActive"); o["reason"] = .string(reason); o["sessionId"] = sessionId
        case .completing(let id, let record, let archive): o["phase"] = .string("completing"); o["recordId"] = .string(id); o["record"] = record; o["archive"] = .string(archive)
        case .returning(let id, let archive): o["phase"] = .string("returning"); o["recordId"] = .string(id); o["archive"] = .string(archive)
        }
        return String(decoding: try JSONEncoder().encode(J.object(o)), as: UTF8.self)
    }

    /// nil when the text is not a lifecycle marker (an archive); `.failure` for a marker that cannot be read or is not version 1 with the
    /// expected field types (Codex Review02 marker probe). A refused marker is left in place and nothing else is changed.
    static func decodeMarker(_ text: String) -> Result<Marker, Error>? {
        guard text.contains(lifecycleFormat), let data = text.data(using: .utf8), let value = try? JSONDecoder().decode(J.self, from: data),
              value["format"] == .string(lifecycleFormat) else { return nil }
        let refused: Result<Marker, Error> = .failure(PolysciasStoreError.readFailed(code: -2))
        guard value["version"] == .number(1), case .string? = value["at"] else { return refused }
        switch (value["phase"], value["recordId"], value["archive"]) {
        case (.string("noActive")?, _, _):
            guard case .string(let reason)? = value["reason"], ["completed", "back", "interrupted", "replaced"].contains(reason) else { return refused }
            let sessionId = value["sessionId"] ?? .null
            switch sessionId { case .string, .null: break; default: return refused }
            return .success(.noActive(reason: reason, sessionId: sessionId))
        case (.string("completing")?, .string(let id)?, .string(let archive)?):
            // The record must be a completed record of this id, and the archive the ended match it came from.
            guard !id.isEmpty, case .object? = value["record"], let record = value["record"], record["id"] == .string(id), case .object? = record["players"],
                  let payload = try? PolysciasInProgressArchive.decode(archive),
                  payload.state["gameEnded"] == .bool(true), PolysciasThreeCushion.jsStringOrEmpty(payload.state["currentGameSessionIdV104"]) == id else { return refused }
            return .success(.completing(recordId: id, record: record, archive: archive))
        case (.string("returning")?, .string(let id)?, .string(let archive)?):
            guard !id.isEmpty, let payload = try? PolysciasInProgressArchive.decode(archive), payload.state["reviewMode"] == .bool(true),
                  payload.state["gameEnded"] != .bool(true), payload.state["currentGameRecordSaved"] != .bool(true),
                  PolysciasThreeCushion.jsStringOrEmpty(payload.state["currentGameSessionIdV104"]) == id else { return refused }
            return .success(.returning(recordId: id, archive: archive))
        default:
            return refused
        }
    }

    /// `readInProgressMatchV1`: an ended match or one whose record is already saved is not an in-progress match (the Web reader drops it;
    /// the native session refuses it and leaves it in place).
    static func isResumable(_ payload: PolysciasInProgressArchive.Payload) -> Bool {
        payload.state["gameEnded"] != .bool(true) && payload.state["currentGameRecordSaved"] != .bool(true)
    }

    // MARK: Load

    public func load() -> LoadResult {
        do {
            if let text = try store.value(forKey: Self.nativeKey) {
                if let marker = Self.decodeMarker(text) {
                    guard case .success(let value) = marker else { return .refused(source: "native") }
                    return try recover(value)
                }
                guard let payload = try? PolysciasInProgressArchive.decode(text), Self.isResumable(payload),
                      let engine = Self.resume(payload, now: nowText) else { return .refused(source: "native") }
                return adopt(engine, source: "native", payload: payload)
            }
            if let raw = try store.value(forKey: Self.legacyKey) {
                guard let payload = PolysciasInProgressArchive.fromBuild99(raw), Self.isResumable(payload),
                      let engine = Self.resume(payload, now: nowText) else { return .refused(source: "build99") }
                return adopt(engine, source: "build99", payload: payload)
            }
            return .noMatch
        } catch let error as PolysciasStoreError {
            return .readFailed(error)
        } catch {
            return .readFailed(.readFailed(code: -1))
        }
    }

    /// Finishes an intent found at launch.
    private func recover(_ marker: Marker) throws -> LoadResult {
        switch marker {
        case .noActive:
            return .noMatch
        case .completing(let recordId, let record, _):
            do {
                try appendToHistory(record, id: recordId)
                try store.setValue(Self.encode(.noActive(reason: "completed", sessionId: record["id"] ?? .null), at: nowText), forKey: Self.nativeKey)
                return .noMatch
            } catch {
                return .recoveryFailed(String(describing: error))
            }
        case .returning(let recordId, let archive):
            guard let payload = try? PolysciasInProgressArchive.decode(archive), Self.isResumable(payload),
                  let engine = Self.resume(payload, now: nowText) else { return .refused(source: "native") }
            do {
                try removeFromHistory(id: recordId)
                try store.setValue(archive, forKey: Self.nativeKey)
            } catch {
                return .recoveryFailed(String(describing: error))
            }
            return adopt(engine, source: "native", payload: payload)
        }
    }

    private func adopt(_ engine: Engine, source: String, payload: PolysciasInProgressArchive.Payload) -> LoadResult {
        self.engine = engine
        self.source = source
        breakSource = "game"            // restoreBreakPromptFromUndoV697 sets the source to "game"
        startedThisLaunch = false
        updateCarry()
        let stop: String?
        switch engine { case .pool(let e): stop = e.undoImportStop; case .threeCushion(let e): stop = e.undoImportStop }
        return .resumed(source: source, discipline: payload.discipline ?? "?", undoDepth: undoDepth, undoImportStop: stop)
    }

    private func updateCarry() {
        guard let s = snapshot else { return }
        for key in PolysciasMatchStart.carriedKeys { if let value = s[key] { carry[key] = value } }
    }

    static func resume(_ payload: PolysciasInProgressArchive.Payload, now: String) -> Engine? {
        if payload.discipline == "threeCushion" {
            return PolysciasThreeCushion.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: now).map { .threeCushion($0) }
        }
        return PolysciasPool.Engine.resume(state: payload.state, undoHistory: payload.undoHistory, now: now).map { .pool($0) }
    }

    // MARK: Start (startProGame)

    public enum StartOutcome: Equatable {
        case started
        case invalidSetup(PolysciasMatchStart.Failure)
        case refused
        /// The match is shown, but its first save failed (operations wait for `retrySave`).
        case saveFailed(PolysciasStoreError)
    }

    /// A new match from the setup screen. The single in-progress save is replaced (the caller has already confirmed replacing a saved match).
    @discardableResult
    public func start(_ setup: PolysciasMatchSetup) -> StartOutcome {
        let now = nowText
        let initial: [String: J]
        switch PolysciasMatchStart.initialState(setup, carry: carry, now: now, sessionId: makeSessionId()) {
        case .success(let value): initial = value
        case .failure(let failure): return .invalidSetup(failure)
        }
        let started: Engine?
        if setup.gameType == "threeCushion" {
            started = PolysciasThreeCushion.Engine.start(initial: initial, now: now).map { .threeCushion($0) }
        } else {
            started = PolysciasPool.Engine.start(initial: initial, now: now).map { .pool($0) }
        }
        guard let started else { return .refused }
        markPlayersUsed(setup.registeredIds.compactMap { $0 }.filter { !$0.isEmpty })
        engine = started
        source = "native"
        startedThisLaunch = true
        lastCompletedRecordId = nil
        pending = nil
        saveFailure = nil
        breakSource = snapshot?["pendingBreakPlayerV61"].map { $0 != .null } == true ? "new-match" : "game"
        updateCarry()
        do { try save(); return .started } catch let error as PolysciasStoreError {
            saveFailure = error; pending = .save; return .saveFailed(error)
        } catch {
            saveFailure = .writeFailed(code: -1); pending = .save; return .saveFailed(.writeFailed(code: -1))
        }
    }

    /// `markSelectedPlayersUsed()`: `lastUsed = Date.now()` on the selected registered players. Only that field is changed here; the avatar
    /// normalisation the Web library reader also writes back belongs to the Players screen (Gate3). Best effort, as in the Web flow.
    private func markPlayersUsed(_ ids: [String]) {
        guard !ids.isEmpty, let raw = try? store.value(forKey: Self.playerLibraryKey), let data = raw.data(using: .utf8),
              case .array(var players)? = try? JSONDecoder().decode(J.self, from: data) else { return }
        let millis = (clock().timeIntervalSince1970 * 1000).rounded(.down)
        var changed = false
        for index in players.indices {
            guard case .object(var player) = players[index], case .string(let id)? = player["id"], ids.contains(id) else { continue }
            player["lastUsed"] = .number(millis); players[index] = .object(player); changed = true
        }
        guard changed, let encoded = try? JSONEncoder().encode(J.array(players)) else { return }
        try? store.setValue(String(decoding: encoded, as: UTF8.self), forKey: Self.playerLibraryKey)
    }

    // MARK: Operations

    /// Applies one operation (with the current time, as the Web engine reads `new Date()` in each action) and saves it. The step that ends the
    /// match stores the completed record (completion commit) instead of an in-progress save.
    @discardableResult
    public func perform(_ operation: Operation) -> StepOutcome {
        guard var current = engine else { return .noMatch }
        guard saveFailure == nil, pending == nil else { return .stopped }
        if snapshot?["currentGameRecordSaved"] == .bool(true) { return .notApplied }   // the result screen covers the board
        let applied: Bool
        switch current {
        case .pool(var e):
            e.now = nowText
            switch operation {
            case .finishEight(let finish): applied = e.finishEight(finish).applied
            case .incidentalEightBall(let ball): applied = e.incidentalEightBall(ball).applied
            case .eightOriginalRerack: applied = e.discipline == .eightBall && e.state["pendingBreakIllegalV696"] == .bool(true) && e.saveBreakFromScreen(rerack: true, originalBreaker: true).applied
            case .eightRerack: applied = e.discipline == .eightBall && e.saveBreakFromScreen(rerack: true).applied
            case .pocket(let ball): applied = e.pocket(ball).applied
            case .switchTurn: applied = e.switchPlayer().applied
            case .safety: applied = e.safety().applied
            case .foul: applied = e.foul().applied
            case .undo: applied = e.undo().applied
            case .markDead: applied = e.markJPADead().applied
            case .breakShot(let selection): applied = e.saveBreak(selection).applied
            case .breakBall(let ball): applied = e.toggleBreakBall(ball)
            case .breakSpecial(let kind): applied = e.toggleBreakSpecial(kind)
            case .breakPlayer(let player): applied = e.selectBreakPlayer(player)
            case .breakSave: applied = e.saveBreakFromScreen().applied
            case .carom, .caromSwitch: applied = false
            }
            current = .pool(e)
        case .threeCushion(var e):
            e.now = nowText
            switch operation {
            case .carom: applied = e.addPoint().applied
            case .caromSwitch: applied = e.switchPlayer().applied
            case .undo: applied = e.undo().applied
            default: applied = false
            }
            current = .threeCushion(e)
        }
        guard applied else { engine = current; return .notApplied }
        engine = current
        switch operation {
        case .breakBall, .breakSpecial, .breakPlayer: break      // the same break screen stays open
        default: breakSource = "game"
        }
        if let s = snapshot, s["gameEnded"] == .bool(true), s["currentGameRecordSaved"] != .bool(true), let winner = winnerValue {
            return complete(snapshot: s, winner: winner)
        }
        return saveStep()
    }

    private var winnerValue: Int? {
        switch engine { case .pool(let e)?: return e.checkWinnerValue; case .threeCushion(let e)?: return e.checkWinnerValue; case nil: return nil }
    }

    private func saveStep() -> StepOutcome {
        do { try save(); return .saved } catch let error as PolysciasStoreError {
            saveFailure = error; pending = .save; return .saveFailed(error)
        } catch {
            saveFailure = .writeFailed(code: -1); pending = .save; return .saveFailed(.writeFailed(code: -1))
        }
    }

    // MARK: Completion (saveCurrentMatchRecord + persistCompletedMatchRecordsV162)

    private func complete(snapshot s: [String: J], winner: Int) -> StepOutcome {
        guard let catalog, let record = PolysciasMatchRecord.build(snapshot: s, winner: Double(winner), endedAt: nowText, language: language, catalog: catalog),
              case .string(let id)? = record["id"] else {
            saveFailure = .writeFailed(code: -3); pending = .save; return .saveFailed(.writeFailed(code: -3))
        }
        do {
            let archive = try PolysciasInProgressArchive.encode(.init(savedAt: nowText, state: s, undoHistory: undoHistory))
            let intent = try Self.encode(.completing(recordId: id, record: record, archive: archive), at: nowText)
            return runCompletion(stage: 1, record: record, intent: intent)
        } catch {
            saveFailure = .writeFailed(code: -4); pending = .save; return .saveFailed(.writeFailed(code: -4))
        }
    }

    private func runCompletion(stage: Int, record: J, intent: String) -> StepOutcome {
        guard case .string(let id)? = record["id"] else { return .notApplied }
        var current = stage
        do {
            if current == 1 { try store.setValue(intent, forKey: Self.nativeKey); current = 2 }
            if current == 2 {
                try appendToHistory(record, id: id)
                switch engine {
                case .pool(var e)?: e.markRecordSaved(id: .string(id)); engine = .pool(e)
                case .threeCushion(var e)?: e.markRecordSaved(id: .string(id)); engine = .threeCushion(e)
                case nil: break
                }
                current = 3
            }
            if current == 3 { try store.setValue(Self.encode(.noActive(reason: "completed", sessionId: .string(id)), at: nowText), forKey: Self.nativeKey) }
            pending = nil; saveFailure = nil; lastCompletedRecordId = id
            return .completed(recordId: id)
        } catch {
            let storeError = (error as? PolysciasStoreError) ?? .writeFailed(code: -5)
            pending = .completion(stage: current, record: record, intent: intent)
            saveFailure = storeError
            return .saveFailed(storeError)
        }
    }

    private func appendToHistory(_ record: J, id: String) throws {
        var records = try PolysciasMatchRecord.readHistory(try store.value(forKey: Self.historyKey))
        guard !records.contains(where: { $0["id"] == .string(id) }) else { return }   // saveCurrentMatchRecord: an existing id is not added twice
        records.append(record)
        try store.setValue(PolysciasMatchRecord.encodeHistory(records), forKey: Self.historyKey)
    }

    private func removeFromHistory(id: String) throws {
        let raw = try store.value(forKey: Self.historyKey)
        let records = try PolysciasMatchRecord.readHistory(raw)
        guard records.contains(where: { $0["id"] == .string(id) }) else { return }
        try store.setValue(PolysciasMatchRecord.encodeHistory(records.filter { $0["id"] != .string(id) }), forKey: Self.historyKey)
    }

    // MARK: Result screen

    /// "試合へ戻る" (`dismissOfficialResultToGameV1`): the completed record is removed from the history and the match continues in review
    /// mode. If the first write fails nothing changes and the result screen stays (the Web engine alerts and returns).
    /// Codex Review02: a failure after the intent is written keeps `.returning` with the review state; `retrySave()` (or the next launch) then
    /// removes the record, saves the review state and adopts it. A failure of the intent itself changes nothing (the completed match stays
    /// closed by its no-active marker and the result screen stays; Return can be tapped again).
    @discardableResult
    public func returnToGame() -> StepOutcome {
        guard let id = lastCompletedRecordId, var next = engine, pending == nil, saveFailure == nil else { return .notApplied }
        switch next {
        case .pool(var e): e.now = nowText; e.dismissResultToGame(); next = .pool(e)
        case .threeCushion(var e): e.now = nowText; e.dismissResultToGame(); next = .threeCushion(e)
        }
        let snap: [String: J], history: [[String: J]]
        switch next { case .pool(let e): snap = e.snapshot(); history = e.undoHistory; case .threeCushion(let e): snap = e.snapshot(); history = e.undoHistory }
        do {
            let archive = try PolysciasInProgressArchive.encode(.init(savedAt: nowText, state: snap, undoHistory: history))
            try store.setValue(Self.encode(.returning(recordId: id, archive: archive), at: nowText), forKey: Self.nativeKey)
            return runReturn(stage: 2, recordId: id, archive: archive, next: next)
        } catch let error as PolysciasStoreError {
            return .saveFailed(error)
        } catch {
            return .saveFailed(.writeFailed(code: -6))
        }
    }

    private func runReturn(stage: Int, recordId: String, archive: String, next: Engine?) -> StepOutcome {
        var current = stage
        do {
            if current == 2 {
                try removeFromHistory(id: recordId)       // idempotent: a record already gone (pointer written, read-back failed) is fine
                if let next { engine = next }
                lastCompletedRecordId = nil
                current = 3
            }
            if current == 3 { try store.setValue(archive, forKey: Self.nativeKey) }
            pending = nil; saveFailure = nil; pendingReturnEngine = nil
            breakSource = "game"
            return .saved
        } catch {
            let storeError = (error as? PolysciasStoreError) ?? .writeFailed(code: -7)
            // Stage 2: still on the result screen (the record may still be in the history); the review state waits in pendingReturnEngine.
            // Stage 3: the record is gone and the review state is adopted; only its in-progress save is missing.
            pending = .returning(stage: current, recordId: recordId, archive: archive)
            pendingReturnEngine = current == 2 ? (next ?? pendingReturnEngine) : nil
            saveFailure = storeError
            return .saveFailed(storeError)
        }
    }

    /// A Return is waiting for its retry while the result screen is still shown (its record may still be in the history).
    public var returnPendingOnResult: Bool {
        if case .returning(let stage, _, _)? = pending, stage == 2 { return true }
        return false
    }

    /// "ホームへ戻る" / "もう一度対戦する" from the result (`leaveResultV5`): the completed match is already closed on disk.
    @discardableResult
    public func leaveResult() -> Bool {
        guard pending == nil, saveFailure == nil else { return false }   // a pending Return / completion is finished first
        updateCarry()
        engine = nil; lastCompletedRecordId = nil; breakSource = "game"
        return true
    }

    // MARK: Back / break screen Back

    /// Confirmed Back on the score screen (`requestBackToPlayerInfo` after confirm p3.3961ce36): the match ends without a record. Returns
    /// false when the no-active marker could not be written (the match then stays open; nothing is lost).
    @discardableResult
    public func endWithBack() -> Bool { endMatch(reason: "back") }

    /// The break screen's Back now (`handleBreakResultBackV3`); nil without an open break screen.
    public var breakBack: BreakBack? {
        guard let s = snapshot, let player = s["pendingBreakPlayerV61"], player != .null else { return nil }
        if breakSource == "new-match" { return .interruptConfirm }
        if s["pendingBreakStartsNextRackV1"] != .bool(true) { return .unenteredConfirm }
        return .close
    }

    /// "閉じる" on the unentered-break confirm, or Back on a next-rack break screen: `closeBreakResultPromptV61()`, then saved.
    @discardableResult
    public func closeBreakFromBack() -> StepOutcome {
        guard case .pool(var e)? = engine else { return .noMatch }
        guard saveFailure == nil, pending == nil else { return .stopped }
        guard e.closeBreakPromptFromBack() else { return .notApplied }
        engine = .pool(e)
        breakSource = "game"
        return saveStep()
    }

    /// "中断する" on the match-start break screen (`interruptNewMatchFromBreakV3`): the new match is dropped and the setup screen returns.
    @discardableResult
    public func interruptNewMatchFromBreak() -> Bool { endMatch(reason: "interrupted") }

    /// "新しく始める" on the in-progress choice at Home (`clearInProgressMatchV1` before the new setup).
    @discardableResult
    public func discardForNewMatch() -> Bool {
        if engine == nil { _ = load() }
        return endMatch(reason: "replaced")
    }

    private func endMatch(reason: String) -> Bool {
        let sessionId = snapshot?["currentGameSessionIdV104"] ?? .null
        do {
            try store.setValue(Self.encode(.noActive(reason: reason, sessionId: sessionId), at: nowText), forKey: Self.nativeKey)
        } catch {
            return false
        }
        updateCarry()
        engine = nil; source = nil; pending = nil; saveFailure = nil; lastCompletedRecordId = nil; breakSource = "game"
        return true
    }

    // MARK: Retry / save

    /// Finishes the write that failed (an in-progress save, the completion commit or the return commit). Operations are accepted again only
    /// after this succeeds.
    @discardableResult
    public func retrySave() -> Bool {
        guard engine != nil else { return false }
        switch pending {
        case .completion(let stage, let record, let intent)?:
            if case .completed = runCompletion(stage: stage, record: record, intent: intent) { return true }
            return false
        case .returning(let stage, let recordId, let archive)?:
            return runReturn(stage: stage, recordId: recordId, archive: archive, next: pendingReturnEngine) == .saved
        case .save?, nil:
            if let s = snapshot, s["gameEnded"] == .bool(true) || s["currentGameRecordSaved"] == .bool(true) {
                // An ended match is never saved as an in-progress match (persistInProgressMatchV1). Not saved yet: run the completion again.
                if s["currentGameRecordSaved"] != .bool(true), let winner = winnerValue {
                    saveFailure = nil; pending = nil
                    if case .completed = complete(snapshot: s, winner: winner) { return true }
                    return false
                }
                saveFailure = nil; pending = nil
                return true
            }
            do { try save(); saveFailure = nil; pending = nil; return true } catch { return false }
        }
    }

    /// Writes the in-progress archive. Refuses an ended match or one whose record is saved (`persistInProgressMatchV1` clears instead of
    /// saving in that case); those states only exist inside the completion intent.
    private func save() throws {
        guard let state = snapshot else { return }
        guard state["gameEnded"] != .bool(true), state["currentGameRecordSaved"] != .bool(true) else { throw PolysciasStoreError.writeFailed(code: -8) }
        let payload = PolysciasInProgressArchive.Payload(savedAt: nowText, state: state, undoHistory: undoHistory)
        let text = try PolysciasInProgressArchive.encode(payload)
        try store.setValue(text, forKey: Self.nativeKey)
    }
}
