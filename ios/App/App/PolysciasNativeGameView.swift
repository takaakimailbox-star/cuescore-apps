import SwiftUI

// Polyscias full-native Gate2 (2026-11-25): the existing SwiftUI score board (PolysciasScoreView) driven by the native match session.
// The payload is built natively (PolysciasScorePayloadBuilder, compared with the public Build99 screen in 3 languages) and every tap goes
// to PolysciasNativeMatchSession, which saves each step before accepting the next. No WebView, no JavaScript owner.
// Gate2 resume: the winning step stores the completed record and opens the result screen; Back asks p3.3961ce36 (OK ends the match without a
// record, Cancel keeps it); the break screen's Back follows handleBreakResultBackV3 (interrupt confirm for the match-start break screen,
// "unentered" confirm for other break screens, direct close for a next-rack break screen).

@MainActor
final class PolysciasNativeGameModel: ObservableObject {
    enum Dialog: Equatable { case back, breakInterrupt, breakUnentered }

    @Published private(set) var payload: PolysciasScorePayload?
    /// SCORE-PO-REVIEW-20261130-2358 item 6: the next-input position shown on the board (display only).
    @Published private(set) var nextInput: PolysciasNextInput?
    @Published var saveFailedMessage: String?
    @Published var dialog: Dialog?
    let session: PolysciasNativeMatchSession
    let catalog: PolysciasCatalog
    let language: String
    weak var flow: PolysciasNativeFlowModel? {
        didSet { registeredAvatars = flow?.scoreAvatarSources() ?? [:]; refresh() }
    }
    private(set) var lastStepMilliseconds: Double = 0
    /// Gate4 Review06: the slots' registered-player avatars (the flow's native player library), read once when the board opens
    /// (new match, resume, migrated match): the players do not change during a match, and a step does not read the library again.
    private var registeredAvatars: [Int: String] = [:]

    init(session: PolysciasNativeMatchSession, catalog: PolysciasCatalog, language: String) {
        self.session = session; self.catalog = catalog; self.language = language
        refresh()
    }

    func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }

    func refresh() {
        guard let json = session.scorePayload(language: language, catalog: catalog),
              let data = try? JSONEncoder().encode(json),
              var decoded = try? JSONDecoder().decode(PolysciasScorePayload.self, from: data) else { payload = nil; nextInput = nil; return }
        // Gate4 Review06: the session builds the payload with the builder's default avatar; a slot with a registered player shows that
        // player's avatar on the board and the break sheet, as the public screen did. A non-default source, or a slot without one, is kept.
        for i in decoded.players.indices {
            if decoded.players[i].avatarSource == PolysciasScorePayloadBuilder.defaultAvatar, let source = registeredAvatars[i + 1] { decoded.players[i].avatarSource = source }
        }
        if let prompt = decoded.breakPrompt {
            for i in prompt.players.indices {
                if prompt.players[i].avatarSource == PolysciasScorePayloadBuilder.defaultAvatar, let source = registeredAvatars[prompt.players[i].slot] {
                    decoded.breakPrompt?.players[i].avatarSource = source
                }
            }
        }
        nextInput = Self.nextInput(session.snapshot, decoded)
        payload = decoded
    }

    /// SCORE-PO-REVIEW-20261130-2358 item 6 (display only): where the next pocketed ball is written, read from the saved match state with the
    /// engine's own rule (PolysciasPoolEngine ensureCurrentRow / addItemToCurrent): the last row while it is still the current rack and inning
    /// and no new row is forced, otherwise a new row labelled with the inning; the side is the current player. So a ball, a turn change, Undo,
    /// a new rack and a resumed match all place it from the same state. No dot for 3 Cushion, after the game, in review, or while no ball can
    /// be entered (rack end, foul choice, the break sheet).
    static func nextInput(_ s: [String: PolysciasJSONValue]?, _ payload: PolysciasScorePayload) -> PolysciasNextInput? {
        guard let s, payload.threeCushion == nil, payload.breakPrompt == nil, payload.balls.contains(where: { !$0.disabled }) else { return nil }
        for key in ["gameEnded", "reviewMode", "rackEnded", "foulLocked"] where PolysciasThreeCushion.jsTruthy(s[key]) { return nil }
        var rows: [PolysciasJSONValue] = []
        if case .array(let items)? = s["rows"] { rows = items }
        let inning = s["inning"] ?? .null, rack = s["rack"] ?? .null
        let newRow = s["forceNewRow"] == .bool(true) || rows.isEmpty || rows.last?["inning"] != inning || rows.last?["rack"] != rack
        return PolysciasNextInput(newRow: newRow, side: PolysciasThreeCushion.jsNumber(s["current"]) == 2 ? 2 : 1,
                                  rack: Int(PolysciasThreeCushion.orValue(PolysciasThreeCushion.jsNumber(rack), 1)),
                                  label: PolysciasThreeCushion.jsString(inning))
    }

    @discardableResult
    func perform(_ operation: PolysciasNativeMatchSession.Operation) -> PolysciasNativeMatchSession.StepOutcome {
        let start = Date()
        let outcome = session.perform(operation)
        refresh()
        lastStepMilliseconds = Date().timeIntervalSince(start) * 1000
        switch outcome {
        case .saveFailed, .stopped: saveFailedMessage = saveFailureText
        case .completed: flow?.gameCompleted()
        default: break
        }
        return outcome
    }

    /// Existing catalog text that does not guess a cause (r2, Codex review: p3.cb58d401 points to browser settings, wrong for the native store):
    /// p3.668f3ebc "{key}の保存確認に失敗しました" with p3.3573405f "試合" (en / zh-Hans from the same catalogs).
    var saveFailureText: String { t("p3.668f3ebc", ["key": t("p3.3573405f")]) }

    func retrySave() {
        let wasCompleting = session.hasPendingWrite && session.snapshot?["gameEnded"] == .bool(true)
        if session.retrySave() {
            saveFailedMessage = nil
            refresh()
            if wasCompleting, session.lastCompletedRecordId != nil { flow?.gameCompleted() }
        } else {
            saveFailedMessage = saveFailureText
            refresh()
        }
    }

    /// The control IDs the board sends (the same IDs as the Web screen).
    func action(_ id: String) {
        switch id {
        case "proSafetyBtn": perform(.safety)
        case "proFoulBtn": perform(.foul)
        case "proSwitchBtn": perform(.switchTurn)
        case "proUndoBtn": perform(.undo)
        case "jpaDeadBtnV1": perform(.markDead)
        case "threeCushionAddV1": perform(.carom)
        case "threeCushionSwitchV1": perform(.caromSwitch)
        case "threeCushionUndoV1": perform(.undo)
        case "proGameBackBtn": dialog = .back
        default: break // push-out (proPushOutBtnV730) is not reachable with the Build99 rule settings (pushOut false)
        }
    }

    func breakControl(_ kind: String, _ value: Int?) {
        switch kind {
        case "ball": if let value { perform(.breakBall(value)) }
        case "scratch": perform(.breakSpecial("scratch"))
        case "pushout": perform(.breakSpecial("push_out"))
        case "player": if let value { perform(.breakPlayer(value)) }
        case "save": perform(.breakSave)
        case "back": breakBack()
        default: break
        }
    }

    /// `handleBreakResultBackV3()`.
    func breakBack() {
        switch session.breakBack {
        case .interruptConfirm?: dialog = .breakInterrupt
        case .unenteredConfirm?: dialog = .breakUnentered
        case .close?: closeBreak()
        case nil: break
        }
    }

    func closeBreak() {
        let outcome = session.closeBreakFromBack()
        refresh()
        if case .saveFailed = outcome { saveFailedMessage = saveFailureText }
    }

    func confirmDialog(_ accept: Bool) {
        let current = dialog
        dialog = nil
        guard accept else { return }
        switch current {
        case .back?: flow?.backConfirmed()
        case .breakInterrupt?: flow?.breakInterrupted()
        case .breakUnentered?: closeBreak()
        case nil: break
        }
    }
}

struct PolysciasNativeGameView: View {
    @ObservedObject var model: PolysciasNativeGameModel

    var body: some View {
        Group {
            if let payload = model.payload {
                PolysciasScoreView(payload: payload,
                                   onBall: { model.perform(.pocket($0)) },
                                   onAction: { model.action($0) },
                                   onBreak: { kind, value in model.breakControl(kind, value) },
                                   shotClock: model.flow?.shotClock,
                                   nextInput: model.nextInput)
            } else {
                ProgressView()
            }
        }
        .alert(model.saveFailedMessage ?? "", isPresented: Binding(get: { model.saveFailedMessage != nil }, set: { if !$0 { model.retrySave() } })) {
            Button("OK") { model.retrySave() }
        }
        .alert(model.t("p3.3961ce36"), isPresented: Binding(get: { model.dialog == .back }, set: { if !$0 && model.dialog == .back { model.dialog = nil } })) {
            Button(model.t("p3.269b0f92"), role: .cancel) { model.confirmDialog(false) }
            Button("OK") { model.confirmDialog(true) }
        }
        .alert(model.t("p3.d4631f77"), isPresented: Binding(get: { model.dialog == .breakInterrupt }, set: { if !$0 && model.dialog == .breakInterrupt { model.dialog = nil } })) {
            Button(model.t("p3.269b0f92"), role: .cancel) { model.confirmDialog(false) }
            Button(model.t("p3.fedad0c6"), role: .destructive) { model.confirmDialog(true) }
        } message: { Text(model.t("p3.0defe6ec")) }
        .alert(model.t("p3.670540cd"), isPresented: Binding(get: { model.dialog == .breakUnentered }, set: { if !$0 && model.dialog == .breakUnentered { model.dialog = nil } })) {
            Button(model.t("p3.906b4de1"), role: .cancel) { model.confirmDialog(false) }
            Button(model.t("p3.3da5c185")) { model.confirmDialog(true) }
        } message: { Text(model.t("p3.5398641b")) }
    }
}
