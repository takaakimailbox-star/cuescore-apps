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
    enum EightSheet: Equatable, Identifiable {
        case open(Int), otherBall(Int), finish, confirm(PolysciasPool.Engine.EightFinish), breakEight, illegalBreak
        var id: String { String(describing: self) }
    }
    @Published var eightSheet: EightSheet?
    var eight: PolysciasPool.Engine? {
        guard case .pool(let engine)? = session.engine, engine.discipline == .eightBall else { return nil }
        return engine
    }
    var shooter: Int { session.snapshot?["current"] == .number(2) ? 2 : 1 }
    func playerName(_ slot: Int) -> String {
        PolysciasThreeCushion.jsStringOrEmpty(session.snapshot?["playerNames"]?[String(slot)])
    }
    func tapBall(_ ball: Int) {
        guard let eight else { perform(.pocket(ball)); return }
        if ball == 8 {
            eightSheet = eight.canCallEight ? .finish : .confirm(.early)
        } else if let low = eight.lowPlayer {
            if (low == shooter) == (ball < 8) { perform(.pocket(ball)) }
            else { eightSheet = .otherBall(ball) }
        } else { eightSheet = .open(ball) }
    }
    func acceptEight(_ operation: PolysciasNativeMatchSession.Operation) {
        eightSheet = nil
        perform(operation)
    }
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
        if let eight {
            if session.snapshot?["pendingBreakBallsV696"] == .array([]) {
                decoded.breakPrompt?.illegalEight = session.snapshot?["pendingBreakIllegalV696"] == .bool(true)
            }
            for index in decoded.players.indices {
                if let remaining = eight.eightRemaining(for: index + 1) {
                    let isLow = eight.lowPlayer == index + 1
                    let group = isLow ? "ロー" : "ハイ"
                    decoded.players[index].eightLow = isLow
                    decoded.players[index].eightLabel = remaining == 0 ? "\(group)｜次は⑧" : "\(group)｜残り\(remaining)球"
                } else { decoded.players[index].eightLabel = "グループ未決定" }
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
        case "illegal": perform(.breakSpecial("illegal"))
        case "scratch": perform(.breakSpecial("scratch"))
        case "pushout": perform(.breakSpecial("push_out"))
        case "player": if let value { perform(.breakPlayer(value)) }
        case "save":
            if eight != nil, case .array(let picks)? = session.snapshot?["pendingBreakBallsV696"], picks.contains(.number(8)) {
                eightSheet = .breakEight
            } else if eight != nil && session.snapshot?["pendingBreakIllegalV696"] == .bool(true) {
                eightSheet = .illegalBreak
            } else { perform(.breakSave) }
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
                                   onBall: { model.tapBall($0) },
                                   onAction: { model.action($0) },
                                   onBreak: { kind, value in model.breakControl(kind, value) },
                                   shotClock: model.flow?.shotClock,
                                   nextInput: model.nextInput)
            } else {
                ProgressView()
            }
        }
        .sheet(item: $model.eightSheet) { sheet in
            if #available(iOS 16.0, *) {
                eightControls(sheet).padding(20)
                    .presentationDetents(sheet == .finish ? [.large] : [.medium, .large])
                    .presentationDragIndicator(.visible)
            } else { eightControls(sheet).padding(20) }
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
    @ViewBuilder
    private func eightControls(_ sheet: PolysciasNativeGameModel.EightSheet) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                switch sheet {
                case .open(let ball):
                    Text("球のグループを決めますか？").font(.headline)
                    Text("\(ball)番を指定したポケットに入れた場合は、\(model.playerName(model.shooter))さんの担当が決まります。")
                    choice(ball < 8 ? "ローで確定" : "ハイで確定") { model.acceptEight(.pocket(ball)) }
                    choice("偶然の入球・未決定のまま") { model.acceptEight(.incidentalEightBall(ball)) }
                case .otherBall(let ball):
                    Text("相手の球が入りました").font(.headline)
                    choice("\(ball)番の入球を記録") { model.acceptEight(.incidentalEightBall(ball)) }
                case .illegalBreak:
                    let breaker = model.session.snapshot?["pendingBreakPlayerV61"] == .number(2) ? 2 : 1
                    Text("不正ブレイク").font(.headline)
                    Text("\(model.playerName(3 - breaker))さんが選びます")
                    choice("現在の配置で続行") { model.acceptEight(.breakSave) }
                    choice("自分が再ブレイク") { model.acceptEight(.eightRerack) }
                    choice("元の選手が再ブレイク") { model.acceptEight(.eightOriginalRerack) }
                case .breakEight:
                    let breaker = model.session.snapshot?["pendingBreakPlayerV61"] == .number(2) ? 2 : 1
                    let foul = model.session.snapshot?["pendingBreakScratchV696"] == .bool(true)
                    Text("ブレイクで⑧が入りました").font(.headline)
                    Text("\(model.playerName(foul ? 3 - breaker : breaker))さんが選びます")
                    choice(foul ? "⑧を戻す・ヘッドライン後方から手球フリー" : "⑧を戻して続行") { model.acceptEight(.breakSave) }
                    choice("組み直して再ブレイク") { model.acceptEight(.eightRerack) }
                case .finish:
                    Text("⑧の結果").font(.headline)
                    if model.eight?.lastOwnBallJustEntered == true {
                        Text("最後の自球と⑧は同じショットでしたか？")
                        choice("同じショットで入った") { model.eightSheet = .confirm(.sameShot) }
                    }
                    choice("⑧を指定ポケットに入れた") { model.eightSheet = .confirm(.called) }
                    choice("⑧が指定外のポケットに入った") { model.eightSheet = .confirm(.wrongPocket) }
                    choice("⑧入球とファウル") { model.eightSheet = .confirm(.foul) }
                    choice("⑧が台の外に出た") { model.eightSheet = .confirm(.offTable) }
                case .confirm(let finish):
                    Image(systemName: "8.circle.fill").font(.system(size: 42)).accessibilityHidden(true)
                    Text(finish == .offTable ? "⑧が台の外に出ました" : "⑧が入りました").font(.title2.bold())
                    let winner = model.playerName(finish == .called ? model.shooter : 3 - model.shooter)
                    if finish == .early, let left = model.eight?.eightRemaining(for: model.shooter) {
                        let group = model.eight?.lowPlayer == model.shooter ? "ロー" : "ハイ"
                        Text("\(model.playerName(model.shooter))さんの\(group)は残り\(left)球です。")
                    } else { Text(finish.label) }
                    Text("\(winner)さんがこのラックを獲得します。")
                    choice("\(winner)さんの獲得で確定") { model.acceptEight(.finishEight(finish)) }
                }
                Button("入力に戻る") { model.eightSheet = nil }.frame(minHeight: 44)
            }.frame(maxWidth: .infinity)
        }
    }

    private func choice(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).frame(maxWidth: .infinity, minHeight: 38) }
            .buttonStyle(.borderedProminent).tint(PolysciasTheme.ink)
    }

}
