import SwiftUI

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

    var body: some View {
        VStack(spacing: 0) {
            header
            scoreboard
                .padding(.horizontal, 12)
                .padding(.top, 6)
            if let status = payload.status {
                statusRow(status).padding(.horizontal, 12).padding(.top, 8)
            }
            logView
                .padding(.horizontal, 12)
                .padding(.top, 8)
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
                .foregroundColor(Color(red: 214 / 255, green: 160 / 255, blue: 0))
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
            Text("\(player.goalLabel) \(player.goal)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(PolysciasTheme.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, minHeight: 112)
        .background(player.active ? Color(red: 255 / 255, green: 250 / 255, blue: 234 / 255) : Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(player.active ? PolysciasTheme.gold : PolysciasTheme.cardLine, lineWidth: player.active ? 2 : 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.name), \(player.score), \(player.goalLabel) \(player.goal)")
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

    private var logView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(payload.log.enumerated()), id: \.offset) { index, row in
                        if index == 0 || payload.log[index - 1].rack != row.rack {
                            rackDivider(row.rack)
                        }
                        logRow(row).id(index)
                    }
                }
                .padding(.vertical, 4)
            }
            .onAppear { proxy.scrollTo(payload.log.count - 1, anchor: .bottom) }
            .onChange(of: payload.log.count) { count in proxy.scrollTo(count - 1, anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        .accessibilityIdentifier("polyscias.score.log")
    }

    private func rackDivider(_ rack: Int) -> some View {
        HStack(spacing: 8) {
            Rectangle().fill(PolysciasTheme.line).frame(height: 1)
            Text("\(rack)").font(.system(size: 10, weight: .heavy)).foregroundColor(PolysciasTheme.muted)
            Rectangle().fill(PolysciasTheme.line).frame(height: 1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityLabel("Rack \(rack)")
    }

    private func logRow(_ row: PolysciasScorePayload.LogRow) -> some View {
        HStack(spacing: 6) {
            logCell(row.p1).frame(maxWidth: .infinity, alignment: .trailing)
            Text(row.label)
                .font(.system(size: 10, weight: .heavy))
                .foregroundColor(PolysciasTheme.muted)
                .frame(minWidth: 28)
            logCell(row.p2).frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 3)
        .background(row.active ? Color(red: 250 / 255, green: 250 / 255, blue: 246 / 255) : Color.clear)
    }

    private func logCell(_ items: [PolysciasScorePayload.LogItem]) -> some View {
        HStack(spacing: 3) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                switch item.kind {
                case "ball", "dead":
                    PolysciasBallView(number: item.number ?? 1, diameter: 22, colorHex: color(item.number ?? 1), dead: item.kind == "dead")
                default:
                    symbol(item.symbol ?? "")
                }
            }
        }
        .frame(minHeight: 24)
    }

    @ViewBuilder
    private func symbol(_ value: String) -> some View {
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
                            Image(systemName: icon(action.id))
                                .font(.system(size: 18, weight: .semibold))
                                .accessibilityHidden(true)
                            Text(action.label)
                                .font(.system(size: 11, weight: .heavy))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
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
                    .background(player.selected ? Color(red: 255 / 255, green: 250 / 255, blue: 234 / 255) : Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(player.selected ? PolysciasTheme.gold : PolysciasTheme.cardLine, lineWidth: player.selected ? 2 : 1))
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
                .foregroundColor(Color(red: 214 / 255, green: 160 / 255, blue: 0))
                .frame(width: 26, height: 26)
                .background(Color.white)
                .clipShape(Circle())
                .overlay(Circle().stroke(PolysciasTheme.cardLine, lineWidth: 1))
                .accessibilityHidden(true)
        }
    }
}
