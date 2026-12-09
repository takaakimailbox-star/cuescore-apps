import SwiftUI
import UIKit

/// Dedicated SwiftUI score screen for the rack disciplines and 3 Cushion main board, plus the
/// break-result sheet. All scoring stays in the existing engine: every tap is sent to the same
/// control the Web screen uses, and the board re-renders from the engine's structured state
/// (`scores`, `rows`, `usedBalls`, pending break state). Other in-match dialogs (foul choice,
/// rack end, Game Set, result pages, push-out input, memo) use the existing Web screens.
struct PolysciasScoreView: View {
    let payload: PolysciasScorePayload
    let onBall: (Int) -> Void
    let onAction: (String) -> Void
    let onBreak: (String, Int?) -> Void
    /// Shot clock dock (public shotclock-v1: appended to the bottom of `.pro-log-wrap`; the log keeps the rest of the card). nil while OFF.
    var shotClock: PolysciasShotClockModel? = nil
    /// SCORE-PO-REVIEW-20261130-2358 item 6: where the next pocketed ball goes (nil: no dot - 3 Cushion, after the game, balls locked).
    var nextInput: PolysciasNextInput? = nil
    @State private var logWidth: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            header
            scoreboard
                .padding(.horizontal, 12)
                .padding(.top, 6)
            if let board = payload.threeCushion {
                threeCushionBoard(board)
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            } else {
                if let status = payload.status {
                    statusRow(status).padding(.horizontal, 12).padding(.top, 8)
                }
                logView
                    .padding(.horizontal, 12)
                    .padding(.top, 8)
            }
            dock
        }
        .background(PolysciasTheme.background.ignoresSafeArea())
        .blur(radius: payload.breakPrompt == nil ? 0 : 7)
        .overlay {
            if let prompt = payload.breakPrompt {
                breakSheet(prompt)
                    .transition(.opacity)
            }
        }
        .accessibilityIdentifier("polyscias.score")
    }

    private func color(_ number: Int) -> String? { payload.ballColors[String(number)] }

    /// Gate4 Review06: the public discipline accent (index.html GAME_DISCIPLINE_VISUALS_V1, set as --cue-discipline-accent on
    /// .pro-game-screen and .break-result-overlay-v61; Rotation is also the fallback). The active player panel and the selected break
    /// player use it for the border and a 5 % mix with white for the background (color-mix in srgb); the turn and break arrows use it as
    /// their colour. Sizes, widths, text colours and every control are unchanged.
    private var accentRGB: (Double, Double, Double) {
        switch payload.discipline {
        case "9ball", "jpa9": return (0xF4, 0xB4, 0x00)
        case "10ball": return (0x00, 0x57, 0xB8)
        case "straightPool": return (0x0A, 0x7D, 0x2C)
        case "threeCushion": return (0x6F, 0x6F, 0x6F)
        default: return (0x9A, 0x3F, 0x0A)   // rotation
        }
    }
    private var accent: Color { let c = accentRGB; return Color(red: c.0 / 255, green: c.1 / 255, blue: c.2 / 255) }
    private var accentTint: Color {
        let c = accentRGB
        return Color(red: (c.0 * 0.05 + 255 * 0.95) / 255, green: (c.1 * 0.05 + 255 * 0.95) / 255, blue: (c.2 * 0.05 + 255 * 0.95) / 255)
    }

    // MARK: Header

    private var header: some View {
        ZStack {
            HStack(spacing: 7) {
                PolysciasDisciplineIcon(discipline: payload.discipline, size: 26)
                Text(payload.title)
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundColor(PolysciasTheme.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack {
                Button { onAction("proGameBackBtn") } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(PolysciasTheme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityLabel(payload.backAccessibility)
                .accessibilityIdentifier("polyscias.score.back")
                Spacer()
                Text(payload.startTime)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(PolysciasTheme.secondary)
                    .lineLimit(1)
                    .padding(.trailing, 12)
            }
            .padding(.leading, 6)
        }
        .frame(height: 50)
    }

    // MARK: Scoreboard

    private var scoreboard: some View {
        HStack(spacing: 12) {
            ForEach(Array(payload.players.enumerated()), id: \.offset) { index, player in
                panel(player, slot: index + 1)
            }
        }
        .overlay {
            Image(systemName: payload.turnArrowToward == 2 ? "arrow.right" : "arrow.left")
                .font(.system(size: 13, weight: .heavy))
                .foregroundColor(accent)
                .frame(width: 28, height: 28)
                .background(Color.white)
                .clipShape(Circle())
                .overlay(Circle().stroke(PolysciasTheme.cardLine, lineWidth: 1))
                .accessibilityHidden(true)
        }
    }

    private func panel(_ player: PolysciasScorePayload.Player, slot: Int) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 6) {
                PolysciasAvatarView(source: player.avatarSource, size: 22)
                Text(player.name)
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundColor(PolysciasTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            Text(player.score)
                .font(.system(size: 58, weight: .heavy, design: .rounded))
                .foregroundColor(PolysciasTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .monospacedDigit()
            if let label = player.eightLabel {
                HStack(spacing: 4) {
                    if let low = player.eightLow {
                        Circle().fill(low ? Color.primary : Color.white)
                            .overlay { if !low { Rectangle().fill(Color.primary).frame(height: 3) } }
                            .clipShape(Circle()).overlay(Circle().stroke(Color.primary))
                            .frame(width: 11, height: 11)
                    }
                    Text(label).font(.system(size: 13, weight: .bold))
                }
            }
            Text("\(player.goalLabel) \(player.goal)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(PolysciasTheme.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 112)
        .background(player.active ? accentTint : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(player.active ? accent : PolysciasTheme.cardLine, lineWidth: player.active ? 2 : 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.name), \(player.score), \(player.goalLabel) \(player.goal) \(player.eightLabel ?? "")")
        .accessibilityAddTraits(player.active ? .isSelected : [])
        .accessibilityIdentifier("polyscias.score.player.\(slot)")
    }

    private func statusRow(_ status: PolysciasScorePayload.Status) -> some View {
        HStack(spacing: 0) {
            statusCell(status.rackLabel, status.rack)
            statusCell(status.inningLabel, status.inning)
            if let label = status.deadLabel, let value = status.dead { statusCell(label, value) }
        }
        .frame(minHeight: 34)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
    }

    private func statusCell(_ label: String, _ value: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundColor(PolysciasTheme.secondary)
            Text(value).font(.system(size: 15, weight: .heavy)).foregroundColor(PolysciasTheme.ink)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    // MARK: Log

    /// SCORE-PO-REVIEW-20261130-2358 items 4 / 6: the engine's rows in the shared pocket history style (PolysciasPocketHistoryRows), plus,
    /// while a ball can be entered, the next-input dot on the current player's side of the current inning - after that side's last item, or
    /// alone in a new row when the next ball starts one. The dot is display only: the payload, record, score and history are unchanged.
    private var pocketRows: [PolysciasPocketRow] {
        var rows = payload.log.map { row in
            PolysciasPocketRow(rack: row.rack, label: row.label, p1: row.p1.map(Self.pocketItem), p2: row.p2.map(Self.pocketItem), active: row.active)
        }
        if let next = nextInput {
            if next.newRow || rows.isEmpty {
                rows.append(PolysciasPocketRow(rack: next.rack, label: next.label, p1: next.side == 1 ? [.nextInput] : [], p2: next.side == 2 ? [.nextInput] : [], active: false))
            } else if next.side == 2 {
                rows[rows.count - 1].p2.append(.nextInput)
            } else {
                rows[rows.count - 1].p1.append(.nextInput)
            }
        }
        return rows
    }

    static func pocketItem(_ item: PolysciasScorePayload.LogItem) -> PolysciasPocketItem {
        switch item.kind {
        case "ball": return .ball(item.number ?? 1)
        case "dead": return .dead(item.number ?? 1)
        default: return .symbol(item.symbol ?? "")
        }
    }

    private var logView: some View {
        let rows = pocketRows
        return VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        PolysciasPocketHistoryRows(rows: rows, ballColors: payload.ballColors, width: logWidth)
                    }
                    .padding(.vertical, 4)
                }
                .background(GeometryReader { geo in Color.clear.preference(key: PolysciasPocketWidthKey.self, value: geo.size.width) })
                .onPreferenceChange(PolysciasPocketWidthKey.self) { logWidth = $0 }
                .onAppear { proxy.scrollTo(rows.count - 1, anchor: .bottom) }
                .onChange(of: rows.count) { count in proxy.scrollTo(count - 1, anchor: .bottom) }
                // A wrapped last row (or the dot moving to a new line) keeps the latest input in view.
                .onChange(of: rows.last) { _ in proxy.scrollTo(rows.count - 1, anchor: .bottom) }
            }
            .frame(maxHeight: .infinity)
            if let clock = shotClock { PolysciasShotClockDock(model: clock) }
        }
        .frame(maxHeight: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        .accessibilityIdentifier("polyscias.score.log")
    }

    // MARK: 3 Cushion board

    /// The public 3 Cushion board: the run in play above the innings table (name | INN | name), the current inning circled.
    private func threeCushionBoard(_ board: PolysciasScorePayload.ThreeCushionBoard) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(board.runLabel)
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundColor(PolysciasTheme.ink)
                Text(board.runValue)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundColor(PolysciasTheme.ink)
                    .monospacedDigit()
            }
            .padding(.top, 6)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("polyscias.score.threeCushion.run")
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        threeCushionRow(board.head.first ?? "", board.head.count > 1 ? board.head[1] : "", board.head.last ?? "", current: false, header: true)
                        ForEach(Array(board.rows.enumerated()), id: \.offset) { index, row in
                            threeCushionRow(row.p1, row.inning, row.p2, current: row.current, header: false).id(index)
                        }
                    }
                    .padding(.horizontal, 18)
                }
                .onAppear { proxy.scrollTo(board.rows.count - 1, anchor: .bottom) }
                .onChange(of: board.rows.count) { count in proxy.scrollTo(count - 1, anchor: .bottom) }
            }
            .frame(maxHeight: .infinity)
            if let clock = shotClock { PolysciasShotClockDock(model: clock) }
        }
        .frame(maxHeight: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        .accessibilityIdentifier("polyscias.score.threeCushion")
    }

    private func threeCushionRow(_ p1: String, _ inning: String, _ p2: String, current: Bool, header: Bool) -> some View {
        HStack(spacing: 0) {
            Text(p1).frame(maxWidth: .infinity)
            Text(inning)
                .font(.system(size: header ? 13 : 15, weight: header ? .bold : .medium))
                .frame(width: 34, height: 34)
                .overlay(Circle().stroke(current ? PolysciasTheme.ink : Color.clear, lineWidth: 2))
                .frame(width: 54)
            Text(p2).frame(maxWidth: .infinity)
        }
        .font(.system(size: header ? 13 : 15, weight: header ? .bold : .regular))
        .foregroundColor(PolysciasTheme.ink)
        .lineLimit(1)
        .frame(minHeight: 43)
        .overlay(Rectangle().fill(PolysciasTheme.line).frame(height: 1), alignment: .bottom)
        .accessibilityElement(children: .combine)
    }

    // MARK: Dock

    private var dock: some View {
        VStack(spacing: 10) {
            if !payload.balls.isEmpty {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 10) {
                    ForEach(payload.balls) { ball in
                        Button { onBall(ball.number) } label: {
                            PolysciasBallView(number: ball.number, diameter: 46, colorHex: color(ball.number), used: ball.used)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PolysciasPressStyle())
                        .disabled(ball.disabled)
                        .opacity(ball.disabled && !ball.used ? 0.45 : 1)
                        .accessibilityLabel(ball.accessibility)
                        .accessibilityIdentifier("polyscias.score.ball.\(ball.number)")
                    }
                }
                .padding(.horizontal, 6)
            }
            HStack(spacing: 8) {
                ForEach(payload.actions) { action in
                    Button { onAction(action.id) } label: {
                        VStack(spacing: 4) {
                            if let strong = action.strong, !strong.isEmpty {
                                Text(strong)
                                    .font(.system(size: 22, weight: .heavy))
                                    .lineLimit(1)
                                    .accessibilityHidden(true)
                            } else {
                                Image(systemName: icon(action.id))
                                    .font(.system(size: 18, weight: .semibold))
                                    .accessibilityHidden(true)
                            }
                            Text(action.label)
                                .font(.system(size: action.strong?.isEmpty == false ? 9 : 11, weight: .heavy))
                                .lineLimit(action.strong?.isEmpty == false ? 2 : 1)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, 4)
                        .foregroundColor(action.id == "proFoulBtn" ? Color(red: 200 / 255, green: 40 / 255, blue: 40 / 255) : PolysciasTheme.ink)
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PolysciasPressStyle())
                    .disabled(action.disabled)
                    .opacity(action.disabled ? 0.45 : 1)
                    .accessibilityLabel(action.accessibility)
                    .accessibilityIdentifier("polyscias.score.action.\(action.id)")
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 8)
        .background(PolysciasTheme.background)
    }

    private func icon(_ id: String) -> String {
        switch id {
        case "proSafetyBtn": return "shield"
        case "proFoulBtn": return "exclamationmark.triangle"
        case "proSwitchBtn", "threeCushionSwitchV1": return "arrow.left.arrow.right"
        case "proUndoBtn", "threeCushionUndoV1": return "arrow.uturn.backward"
        case "proPushOutBtnV730": return "arrow.up.forward"
        case "jpaDeadBtnV1": return "circle.slash"
        case "threeCushionAddV1": return "plus.circle"
        default: return "circle"
        }
    }

    // MARK: Break result sheet

    private func breakSheet(_ prompt: PolysciasScorePayload.BreakPrompt) -> some View {
        ZStack {
            Color(red: 120 / 255, green: 120 / 255, blue: 118 / 255).opacity(0.42).ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button { onBreak("back", nil) } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(PolysciasTheme.ink)
                            .frame(width: 44, height: 44)
                            .background(Color.white)
                            .clipShape(Circle())
                            .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                    }
                    .buttonStyle(PolysciasPressStyle())
                    .accessibilityLabel(prompt.backAccessibility)
                    .accessibilityIdentifier("polyscias.break.back")
                    Spacer()
                }
                Text(prompt.lead)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(PolysciasTheme.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 2)
                breakPlayers(prompt).padding(.top, 20)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(prompt.balls) { ball in
                        Button { onBreak("ball", ball.number) } label: {
                            PolysciasBallView(number: ball.number, diameter: 44, colorHex: color(ball.number), selected: ball.selected)
                                .overlay(Circle().stroke(ball.selected ? PolysciasTheme.ink : Color.clear, lineWidth: 2.5).padding(-3))
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PolysciasPressStyle())
                        .disabled(ball.disabled)
                        .accessibilityLabel("\(ball.number)")
                        .accessibilityAddTraits(ball.selected ? .isSelected : [])
                        .accessibilityIdentifier("polyscias.break.ball.\(ball.number)")
                    }
                }
                .padding(.top, 16)
                Button { onBreak("scratch", nil) } label: {
                    VStack(spacing: 4) {
                        Circle()
                            .strokeBorder(PolysciasTheme.ink, style: StrokeStyle(lineWidth: 1.4, dash: [2.4, 2.4]))
                            .frame(width: 34, height: 34)
                            .overlay(scratchDots)
                            .background(Circle().fill(prompt.scratchOn ? PolysciasTheme.softFill : Color.white))
                        Text(prompt.scratchLabel)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(PolysciasTheme.ink)
                    }
                    .padding(6)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(prompt.scratchOn ? PolysciasTheme.ink : Color.clear, lineWidth: 2))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PolysciasPressStyle())
                .padding(.top, 14)
                .accessibilityLabel(prompt.scratchLabel)
                .accessibilityAddTraits(prompt.scratchOn ? .isSelected : [])
                .accessibilityIdentifier("polyscias.break.scratch")
                if prompt.pushOutVisible {
                    Button { onBreak("pushout", nil) } label: {
                        Text(prompt.pushOutLabel)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(prompt.pushOutOn ? .white : PolysciasTheme.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(prompt.pushOutOn ? PolysciasTheme.ink : PolysciasTheme.softFill)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(PolysciasPressStyle())
                    .padding(.top, 10)
                    .accessibilityIdentifier("polyscias.break.pushout")
                }
                if let selected = prompt.illegalEight {
                    Button { onBreak("illegal", nil) } label: {
                        Label("入球なし・クッションに届いた的球が4球未満", systemImage: selected ? "checkmark.square.fill" : "square")
                    }
                    .font(.subheadline).accessibilityAddTraits(selected ? .isSelected : [])
                }
                Button { onBreak("save", nil) } label: {
                    Text(prompt.saveLabel)
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(PolysciasTheme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(PolysciasPressStyle())
                .disabled(!prompt.saveEnabled)
                .opacity(prompt.saveEnabled ? 1 : 0.45)
                .padding(.top, 14)
                .accessibilityIdentifier("polyscias.break.save")
            }
            .padding(20)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .shadow(color: .black.opacity(0.12), radius: 20, y: 8)
            .padding(.horizontal, 20)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("polyscias.break")
    }

    private var scratchDots: some View {
        ZStack {
            Circle().fill(PolysciasTheme.ink).frame(width: 3.5, height: 3.5).offset(x: -6, y: -4)
            Circle().fill(PolysciasTheme.ink).frame(width: 3.5, height: 3.5).offset(x: 6, y: -1)
            Circle().fill(PolysciasTheme.ink).frame(width: 3.5, height: 3.5).offset(x: -1, y: 7)
        }
    }

    private func breakPlayers(_ prompt: PolysciasScorePayload.BreakPrompt) -> some View {
        HStack(spacing: 8) {
            ForEach(prompt.players, id: \.slot) { player in
                Button { onBreak("player", player.slot) } label: {
                    HStack(spacing: 8) {
                        PolysciasAvatarView(source: player.avatarSource, size: 28)
                        Text(player.name)
                            .font(.system(size: 13, weight: .heavy))
                            .foregroundColor(player.selected ? PolysciasTheme.ink : PolysciasTheme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(player.selected ? accentTint : Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(player.selected ? accent : PolysciasTheme.cardLine, lineWidth: player.selected ? 2 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityLabel(player.name)
                .accessibilityAddTraits(player.selected ? [.isSelected, .isButton] : [.isButton])
                .accessibilityIdentifier("polyscias.break.player.\(player.slot)")
            }
        }
        .overlay {
            Image(systemName: prompt.breaker == 2 ? "arrow.right" : "arrow.left")
                .font(.system(size: 12, weight: .heavy))
                .foregroundColor(accent)
                .frame(width: 26, height: 26)
                .background(Color.white)
                .clipShape(Circle())
                .overlay(Circle().stroke(PolysciasTheme.cardLine, lineWidth: 1))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Pocket history (SCORE-PO-REVIEW-20261130-2358 items 4-6)

/// One item of a pocket history column: a pocketed or dead ball, a symbol (B, /, s, F, "2 Fouls", ...) or the next-input dot.
enum PolysciasPocketItem: Equatable { case ball(Int), dead(Int), symbol(String), nextInput }

/// One inning row: left player | inning | right player.
struct PolysciasPocketRow: Equatable {
    var rack: Int
    var label: String
    var p1: [PolysciasPocketItem]
    var p2: [PolysciasPocketItem]
    var active: Bool
}

/// Where the next pocketed ball will be written (display only; never part of the record, score or history data).
struct PolysciasNextInput: Equatable {
    var newRow: Bool
    var side: Int
    var rack: Int
    var label: String
}

struct PolysciasPocketWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The pocket history rows in the game screen's style, shared by the score board and the match detail: the rack number centred between two
/// lines; each row left player | inning | right player; both columns start at their own left edge and run in recorded order (B, balls, /,
/// ...); a long column wraps onto further lines that also start at the left edge (the line breaks use the items' fixed widths, iOS 15).
struct PolysciasPocketHistoryRows: View {
    let rows: [PolysciasPocketRow]
    let ballColors: [String: String]
    /// The rows' full width (the card's inner width); 0 until it is measured (then each column stays on one line).
    let width: CGFloat
    var rackAccessibility: (Int) -> String = { "Rack \($0)" }

    static let ballDiameter: CGFloat = 22
    static let itemSpacing: CGFloat = 3
    static let lineSpacing: CGFloat = 3
    static let rowPadding: CGFloat = 10
    static let columnSpacing: CGFloat = 6
    static let labelWidth: CGFloat = 28
    /// The next-input dot takes a whole ball slot (22 pt, the 8 pt circle centred in it), so it wraps exactly where the next ball will and
    /// its centre is that ball's centre (a 10 pt slot stayed on a line that the next 22 pt ball would leave: 5 balls in 135 pt).
    static let dotSlot: CGFloat = ballDiameter

    var body: some View {
        let column = Self.columnWidth(width)
        ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
            if index == 0 || rows[index - 1].rack != row.rack {
                divider(row.rack)
            }
            rowView(row, column: column).id(index)
        }
    }

    /// Each column's width: (rows width - 2 x 10 row padding - 2 x 6 spacing - 28 inning) / 2, 1 pt narrower for rounding.
    static func columnWidth(_ width: CGFloat) -> CGFloat {
        guard width > 0 else { return .infinity }
        return max(ballDiameter, floor((width - 2 * rowPadding - 2 * columnSpacing - labelWidth) / 2) - 1)
    }

    /// The items of one column split into lines no wider than `maxWidth` (an item wider than a line gets a line of its own).
    static func lines(_ items: [PolysciasPocketItem], maxWidth: CGFloat) -> [[PolysciasPocketItem]] {
        var out: [[PolysciasPocketItem]] = []
        var line: [PolysciasPocketItem] = []
        var used: CGFloat = 0
        for item in items {
            let w = itemWidth(item)
            if !line.isEmpty && used + itemSpacing + w > maxWidth { out.append(line); line = []; used = 0 }
            used = line.isEmpty ? w : used + itemSpacing + w
            line.append(item)
        }
        if !line.isEmpty { out.append(line) }
        return out
    }

    static func itemWidth(_ item: PolysciasPocketItem) -> CGFloat {
        switch item {
        case .ball, .dead: return ballDiameter
        case .nextInput: return dotSlot
        case .symbol(let s):
            if s == "/" { return textWidth("/", size: 14, weight: .bold) }
            return max(20, textWidth(s == "S" ? "s" : s, size: s.count > 1 ? 10 : 12, weight: .heavy) + (s.count > 1 ? 10 : 0))
        }
    }

    static func textWidth(_ text: String, size: CGFloat, weight: UIFont.Weight) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: UIFont.systemFont(ofSize: size, weight: weight)]).width)
    }

    private func divider(_ rack: Int) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color(red: 0.74, green: 0.62, blue: 0.55)).frame(height: 1)
            Text(verbatim: "Rack \(rack)").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary)
            Rectangle().fill(Color(red: 0.74, green: 0.62, blue: 0.55)).frame(height: 1)
        }
        .padding(.horizontal, Self.rowPadding)
        .padding(.vertical, 7)
        .accessibilityLabel(rackAccessibility(rack))
    }

    private func rowView(_ row: PolysciasPocketRow, column: CGFloat) -> some View {
        HStack(alignment: .center, spacing: Self.columnSpacing) {
            cell(row.p1, column: column).frame(maxWidth: .infinity, alignment: .leading)
            Text(row.label)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: Self.labelWidth)
            cell(row.p2, column: column).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 5)
        .background(GeometryReader { geometry in
            Path { path in
                let x = geometry.size.width / 2
                let y = geometry.size.height / 2
                path.move(to: CGPoint(x: x, y: 0))
                path.addLine(to: CGPoint(x: x, y: max(0, y - 9)))
                path.move(to: CGPoint(x: x, y: min(geometry.size.height, y + 9)))
                path.addLine(to: CGPoint(x: x, y: geometry.size.height))
            }
            .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .accessibilityHidden(true)
        })
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 1)
        }
        .padding(.horizontal, Self.rowPadding)
        .background(row.active ? Color(red: 250 / 255, green: 250 / 255, blue: 246 / 255) : Color.clear)
    }

    private func cell(_ items: [PolysciasPocketItem], column: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: Self.lineSpacing) {
            ForEach(Array(Self.lines(items, maxWidth: column).enumerated()), id: \.offset) { _, line in
                HStack(spacing: Self.itemSpacing) {
                    ForEach(Array(line.enumerated()), id: \.offset) { _, item in itemView(item) }
                }
                .frame(minHeight: 24)
            }
        }
        .frame(minHeight: 24)
    }

    @ViewBuilder
    private func itemView(_ item: PolysciasPocketItem) -> some View {
        switch item {
        case .ball(let n): PolysciasBallView(number: n, diameter: Self.ballDiameter, colorHex: ballColors[String(n)])
        case .dead(let n): PolysciasBallView(number: n, diameter: Self.ballDiameter, colorHex: ballColors[String(n)], dead: true)
        case .symbol(let s): Self.symbolView(s)
        case .nextInput: PolysciasNextInputDot().frame(width: Self.dotSlot, height: Self.ballDiameter)
        }
    }

    /// The game screen's symbols: "/" a muted slash; B / s / F / counts as capsules.
    @ViewBuilder
    static func symbolView(_ value: String) -> some View {
        if value == "/" {
            Text("/").font(.system(size: 14, weight: .bold)).foregroundColor(PolysciasTheme.muted).accessibilityHidden(true)
        } else {
            let isSafety = value == "S"
            let isBreak = value == "B"
            Text(isSafety ? "s" : value)
                .font(.system(size: value.count > 1 ? 10 : 12, weight: .heavy))
                .foregroundColor(isSafety || isBreak ? PolysciasTheme.ink : Color(red: 200 / 255, green: 40 / 255, blue: 40 / 255))
                .padding(.horizontal, value.count > 1 ? 5 : 0)
                .frame(minWidth: 20, minHeight: 20)
                .background(isSafety ? PolysciasTheme.softFill : isBreak ? Color(red: 255 / 255, green: 244 / 255, blue: 214 / 255) : Color(red: 253 / 255, green: 234 / 255, blue: 234 / 255))
                .clipShape(Capsule())
        }
    }
}

/// SCORE-PO-REVIEW-20261130-2358 item 6: the small pale blue dot at the next input position. It slowly fades between 35 % and 90 % (one
/// cycle in 2 s) and never disappears; with Reduce Motion it stays still. Decorative (not data), hidden from VoiceOver.
struct PolysciasNextInputDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    static let color = Color(red: 110 / 255, green: 165 / 255, blue: 235 / 255)
    static let period = 2.0

    var body: some View {
        Group {
            if reduceMotion {
                dot(0.8)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 20, paused: false)) { context in
                    let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: Self.period) / Self.period
                    dot(0.625 + 0.275 * cos(phase * 2 * .pi))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func dot(_ opacity: Double) -> some View {
        Circle().fill(Self.color).frame(width: 8, height: 8).opacity(opacity)
    }
}
