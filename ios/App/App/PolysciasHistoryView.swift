import SwiftUI

/// Dedicated SwiftUI History tab. Free/Pro eligibility, discipline filtering, order, race labels
/// and player identity are computed in Swift (PolysciasCore, parity-tested). The match detail,
/// QR receive and Pro paywall stay on the existing Web screens.
struct PolysciasHistoryView: View {
    let payload: PolysciasHistoryPayload
    let records: [PolysciasRecordSummary]
    let tabLabels: PolysciasHomeSnapshot.Labels
    let onTab: (String) -> Void
    let onFilter: (String) -> Void
    let onOpen: (String) -> Void
    let onReceive: () -> Void
    let onProLimit: () -> Void

    @State private var renderLimit = 100
    private static let batch = 100

    private var visibleRecords: [PolysciasRecordSummary] {
        let eligible = PolysciasRecordPolicy.eligibleRecords(records, isPro: payload.isPro)
        return PolysciasHistoryList.filtered(eligible, discipline: payload.selectedDiscipline)
    }

    var body: some View {
        let list = visibleRecords
        VStack(spacing: 0) {
            header
            disciplineChips
                .padding(.horizontal, 15)
                .padding(.top, 6)
            HStack {
                Text(payload.labels.count)
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundColor(PolysciasTheme.ink)
                    .accessibilityIdentifier("polyscias.history.count")
                Spacer()
            }
            .padding(.horizontal, 17)
            .padding(.top, 12)
            ScrollView {
                LazyVStack(spacing: 10) {
                    if list.isEmpty {
                        Text(records.isEmpty || PolysciasRecordPolicy.eligibleRecords(records, isPro: payload.isPro).isEmpty
                             ? "\(payload.labels.emptyLine1)\n\(payload.labels.emptyLine2)"
                             : payload.labels.emptyForFilter)
                            .font(.system(size: 15))
                            .foregroundColor(PolysciasTheme.muted)
                            .multilineTextAlignment(.center)
                            .lineSpacing(9)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 56)
                            .accessibilityIdentifier("polyscias.history.empty")
                    } else {
                        ForEach(Array(list.prefix(renderLimit).enumerated()), id: \.offset) { _, record in
                            card(record)
                        }
                        if list.count > renderLimit {
                            Button {
                                renderLimit += Self.batch
                            } label: {
                                Text(polysciasFill(payload.labels.loadMoreTemplate, String(min(Self.batch, list.count - renderLimit))))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(PolysciasTheme.ink)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                                    .background(Color.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.line, lineWidth: 1))
                            }
                            .buttonStyle(PolysciasPressStyle())
                        }
                    }
                    if payload.hiddenPastCount > 0, let title = payload.labels.hiddenPastTitle {
                        hiddenPastNotice(title: title)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("polyscias.history.scroll")
            PolysciasTabBar(labels: tabLabels, selected: "history", onTab: onTab)
        }
        .background(PolysciasTheme.background.ignoresSafeArea())
        .onChange(of: payload.selectedDiscipline) { _ in renderLimit = Self.batch }
        .accessibilityIdentifier("polyscias.history")
    }

    private var header: some View {
        ZStack {
            Text(payload.labels.title)
                .font(.system(size: 18, weight: .heavy))
                .foregroundColor(PolysciasTheme.ink)
                .accessibilityAddTraits(.isHeader)
            if payload.receiveVisible {
                HStack {
                    Spacer()
                    Button(action: onReceive) {
                        HStack(spacing: 5) {
                            Image(systemName: "qrcode")
                                .font(.system(size: 13, weight: .bold))
                            Text(payload.labels.receive)
                                .font(.system(size: 13, weight: .heavy))
                        }
                        .foregroundColor(PolysciasTheme.ink)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PolysciasPressStyle())
                    .accessibilityLabel(payload.labels.receiveAccessibility)
                    .accessibilityIdentifier("polyscias.history.receive")
                }
                .padding(.trailing, 12)
            }
        }
        .frame(height: 52)
        .padding(.top, 6)
    }

    private var disciplineChips: some View {
        let chips: [(id: String, label: String, asset: String?)] =
            [("all", payload.labels.all, nil)] +
            PolysciasDisciplineID.historyOrder.map { ($0.rawValue, $0.displayName, polysciasDisciplineAsset($0.rawValue)) }
        return HStack(spacing: 3) {
            ForEach(chips, id: \.id) { chip in
                let selected = payload.selectedDiscipline == chip.id
                Button {
                    onFilter(chip.id)
                } label: {
                    VStack(spacing: 4) {
                        Group {
                            if chip.asset != nil {
                                PolysciasDisciplineIcon(discipline: chip.id, size: 27)
                            } else {
                                Text("ALL")
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundColor(PolysciasTheme.ink)
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(PolysciasTheme.ink, lineWidth: 2))
                            }
                        }
                        .frame(width: 27, height: 27)
                        .accessibilityHidden(true)
                        Text(chip.label)
                            .font(.system(size: 8.5, weight: .medium))
                            .foregroundColor(PolysciasTheme.strong)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 68)
                    .background(selected ? PolysciasTheme.chipSelectedFill : Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .stroke(selected ? PolysciasTheme.ink : PolysciasTheme.cardLine, lineWidth: selected ? 1.5 : 1)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityLabel(chip.label)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : [.isButton])
                .accessibilityIdentifier("polyscias.history.filter.\(chip.id)")
            }
        }
        .padding(4)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(payload.labels.filterAccessibility)
    }

    private func card(_ record: PolysciasRecordSummary) -> some View {
        let side1 = record.side1, side2 = record.side2
        let winner = record.winnerNumber
        let name1 = PolysciasHistoryList.displayName(side1, fallback: "Player1")
        let name2 = PolysciasHistoryList.displayName(side2, fallback: "Player2")
        let avatar1 = PolysciasPlayerIdentity.registeredProfile(for: side1, players: payload.players)?.avatarSource
        let avatar2 = PolysciasPlayerIdentity.registeredProfile(for: side2, players: payload.players)?.avatarSource
        let score1 = PolysciasHistoryList.score(side1), score2 = PolysciasHistoryList.score(side2)
        let race = PolysciasHistoryList.raceLabel(record)
        return Button {
            onOpen(record.recordIDString)
        } label: {
            // Match Card C (global): row 1 date … discipline + race, row 2 matchup … final score.
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Text(record.dateLabel ?? "--/--/--")
                        .font(.system(size: 12))
                        .foregroundColor(PolysciasTheme.secondary)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    PolysciasDisciplineIcon(discipline: record.discipline.rawValue, size: 18)
                    Text(race)
                        .font(.system(size: 12))
                        .foregroundColor(PolysciasTheme.secondary)
                        .lineLimit(1)
                }
                .padding(.trailing, 18)
                HStack(spacing: 0) {
                    player(name: name1, avatar: avatar1)
                        .frame(width: 104, alignment: .leading)
                    Text("vs")
                        .font(.system(size: 11))
                        .foregroundColor(PolysciasTheme.muted)
                        .frame(width: 28)
                    player(name: name2, avatar: avatar2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 5) {
                        Text(score1)
                            .font(.system(size: 20, weight: winner == 1 ? .heavy : .medium))
                            .foregroundColor(winner == 1 ? PolysciasTheme.winner : PolysciasTheme.loser)
                        Text("–")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(PolysciasTheme.muted)
                        Text(score2)
                            .font(.system(size: 20, weight: winner == 2 ? .heavy : .medium))
                            .foregroundColor(winner == 2 ? PolysciasTheme.winner : PolysciasTheme.loser)
                    }
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    PolysciasChevron(color: PolysciasTheme.strong)
                        .scaleEffect(0.85)
                        .padding(.leading, 8)
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .padding(.vertical, 8)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PolysciasPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.dateLabel ?? ""), \(name1) vs \(name2), \(record.discipline.displayName), \(race), \(score1) − \(score2)")
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("polyscias.history.record.\(record.recordIDString)")
    }

    private func player(name: String, avatar: String?) -> some View {
        HStack(spacing: 5) {
            PolysciasAvatarView(source: avatar, size: 20)
            Text(name)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(PolysciasTheme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func hiddenPastNotice(title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(PolysciasTheme.ink)
            if let body = payload.labels.hiddenPastBody {
                Text(body)
                    .font(.system(size: 12))
                    .foregroundColor(PolysciasTheme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let action = payload.labels.hiddenPastAction {
                Button(action: onProLimit) {
                    Text(action)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(PolysciasTheme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityIdentifier("polyscias.history.proLimit")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(payload.labels.hiddenPastAccessibility ?? title)
    }
}
