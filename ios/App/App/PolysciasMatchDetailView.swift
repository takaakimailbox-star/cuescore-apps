import SwiftUI

// Polyscias full-native Gate3 G3B (2026-11-26): the match detail screen (history "open" and the result screen), drawn from
// PolysciasMatchDetail.Model (checked against the public openMatchDetailV1 DOM: 156 views / 5,778 values). Layout follows the public CSS
// (index.html 24579-25145): #f6f6f4 page, 50 pt header with a #dededb line and 20 pt title, 13 pt date line, 52 pt game icon, 44 pt avatars,
// 25 pt scores (loser #777775 / 450), race tag, white cards (radius 14, #e2e2df), summary rows (14 pt values / 10.5 pt labels, 29 pt, #ececea
// lines), the 680 x 205 progress chart (winner #171717 / other #30302e, player 2 dashed 8 6, #e3e3e0 grid, 11 / 10 pt labels), game history
// (rack dividers, 36 pt rows, 28 pt inning column, 20 pt balls), red bordered delete (46 pt), result footer (56 pt black + two 14 pt).
// Gate3 (2026-11-27): the Match Sharing button (.match-detail-share-v1: right of the header, 66 pt, QR glyph 20 pt + 13 pt label) when the
// record can be shared; the scroll position comes back after the QR screen and VoiceOver focus returns to the button (focusShareAction).

struct PolysciasMatchDetailView: View {
    let model: PolysciasMatchDetail.Model
    let ballColors: [String: String]
    var onBack: () -> Void = {}
    var onDelete: () -> Void = {}
    var onFooter: (String) -> Void = { _ in }
    var share: (label: String, accessibility: String)? = nil
    var onShare: () -> Void = {}
    var savedOffset: CGFloat = 0
    var onScroll: (CGFloat) -> Void = { _ in }
    var focusShare = false
    @AccessibilityFocusState private var shareFocused: Bool
    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    private let muted = Color(red: 119 / 255, green: 119 / 255, blue: 117 / 255)
    private let line = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)
    @State private var summaryWidth: CGFloat = 0
    /// SCORE-PO-REVIEW-20261130-2358 item 5: the game history card's width (the shared rows wrap long columns within it).
    @State private var historyWidth: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(model.title).font(.system(size: 20, weight: .bold)).foregroundColor(ink).accessibilityAddTraits(.isHeader)
                HStack {
                    if let back = model.backAccessibility {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundColor(ink).frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(back).accessibilityIdentifier("polyscias.detail.back")
                    }
                    Spacer()
                }
                .padding(.leading, 10)
                if let share {
                    HStack {
                        Spacer()
                        Button(action: onShare) {
                            HStack(spacing: 3) {
                                PolysciasQRGlyph().fill(ink).frame(width: 20, height: 20)
                                Text(share.label).font(.system(size: 13, weight: .bold)).foregroundColor(ink)
                            }
                            .padding(.horizontal, 6).frame(minWidth: 66, minHeight: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(share.accessibility).accessibilityIdentifier("polyscias.detail.share")
                        .accessibilityFocused($shareFocused)
                    }
                    .padding(.trailing, 8)
                }
            }
            .frame(height: 50)
            .background(Color.white.opacity(0.96))
            .overlay(Rectangle().fill(line).frame(height: 1), alignment: .bottom)
            PolysciasRestorableScroll(key: "detail", saved: savedOffset, onScroll: onScroll) {
                VStack(spacing: 8) {
                    basic
                    summaryCard
                    if let chart = model.chart { chartCard(chart) }
                    if !model.history.isEmpty { historyCard }
                    if let delete = model.deleteLabel {
                        VStack(spacing: 8) {
                            Button(action: onDelete) {
                                Text(delete).font(.system(size: 15, weight: .bold)).foregroundColor(Color(red: 180 / 255, green: 35 / 255, blue: 28 / 255))
                                    .frame(maxWidth: .infinity, minHeight: 46).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color(red: 201 / 255, green: 42 / 255, blue: 42 / 255), lineWidth: 1))
                            }
                            .accessibilityIdentifier("polyscias.detail.delete")
                            if let note = model.deleteNote { Text(note).font(.system(size: 12)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 115 / 255)).multilineTextAlignment(.center) }
                        }
                        .padding(.top, 24).padding(.horizontal, 4).padding(.bottom, 8)
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, model.resultMode ? 18 : 24)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            .accessibilityLabel(model.scrollAccessibility)
            if model.resultMode, model.footer.count == 3 {
                VStack(spacing: 8) {
                    Button { onFooter("return") } label: {
                        Label(model.footer[0], systemImage: "arrow.left").font(.system(size: 18, weight: .heavy)).foregroundColor(.white)
                            .frame(maxWidth: .infinity, minHeight: 56).background(ink).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .accessibilityIdentifier("polyscias.result.return")
                    HStack(spacing: 8) {
                        footerButton(model.footer[1], "house", "home")
                        footerButton(model.footer[2], "arrow.clockwise", "rematch")
                    }
                }
                .padding(.top, 10).padding(.horizontal, 12).padding(.bottom, 10)
                .background(Color.white.opacity(0.97))
                .overlay(Rectangle().fill(line).frame(height: 1), alignment: .top)
            }
        }
        .background(Color(red: 246 / 255, green: 246 / 255, blue: 244 / 255).ignoresSafeArea())
        .onAppear { if focusShare && share != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { shareFocused = true } } }
        .accessibilityIdentifier(model.resultMode ? "polyscias.result" : "polyscias.detail")
    }

    private func footerButton(_ title: String, _ icon: String, _ action: String) -> some View {
        Button { onFooter(action) } label: {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .heavy)).foregroundColor(ink).frame(maxWidth: .infinity, minHeight: 56)
                .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(line, lineWidth: 1))
        }
        .accessibilityIdentifier("polyscias.result.\(action)")
    }

    // MARK: Basic

    private var basic: some View {
        VStack(spacing: 0) {
            Text("\(model.date) \(model.time)").font(.system(size: 13, weight: .semibold)).foregroundColor(muted).frame(maxWidth: 330, alignment: .leading)
            PolysciasRemoteSVGIcon(source: model.gameIcon, size: 52).padding(.top, 6).padding(.bottom, 2).accessibilityLabel(model.gameIconAlt)
            ZStack(alignment: .top) {
                HStack(alignment: .center, spacing: 7) {
                    player(model.p1)
                    score(model.p1)
                    Text(model.jpa ? "" : model.middle).font(.system(size: 18, weight: .semibold)).foregroundColor(Color(red: 48 / 255, green: 48 / 255, blue: 46 / 255)).frame(width: 14)
                    score(model.p2)
                    player(model.p2)
                }
                .padding(.top, model.jpa ? 38 : 0)
                if model.jpa {
                    Text(model.middle).font(.system(size: 16, weight: .heavy)).foregroundColor(model.middleAccessibility == nil || model.middle == "—" ? muted : ink)
                        .frame(width: 84, height: 30).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(line, lineWidth: 1))
                        .accessibilityLabel(model.middleAccessibility ?? model.middle)
                }
            }
            .padding(.top, 5)
            ForEach(model.conditions, id: \.self) { Text($0).font(.system(size: 13, weight: .semibold)).foregroundColor(muted).padding(.top, 4) }
        }
        .padding(8)
    }

    private func player(_ side: PolysciasMatchDetail.Side) -> some View {
        VStack(spacing: 4) {
            PolysciasAvatarView(source: side.avatar, size: 44).overlay(Circle().stroke(line, lineWidth: 1)).accessibilityLabel(side.avatarAlt)
            VStack(spacing: 2) {
                Text(side.name).font(.system(size: 15, weight: .bold)).foregroundColor(ink).lineLimit(1)
                if let skill = side.skill { Text(skill).font(.system(size: 11, weight: .semibold)).foregroundColor(muted) }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func score(_ side: PolysciasMatchDetail.Side) -> some View {
        Text(side.score).font(.system(size: 25, weight: side.cls == "loser" ? .regular : .heavy)).foregroundColor(side.cls == "loser" ? muted : ink).frame(minWidth: 30)
    }

    // MARK: Summary

    // Columns 1fr / 1.18fr / 1fr (public grid), sized from the measured row width (iOS 15: no Layout protocol).
    private var summaryCard: some View {
        let unit = summaryWidth / 3.18
        return VStack(spacing: 0) {
            ForEach(Array(model.summary.enumerated()), id: \.offset) { index, row in
                HStack(spacing: 0) {
                    summaryValue(row.left, winner: row.leftWinner).frame(width: summaryWidth > 0 ? unit : nil).frame(maxWidth: summaryWidth > 0 ? nil : .infinity)
                    Text(row.label).font(.system(size: 10.5, weight: .semibold)).foregroundColor(Color(red: 125 / 255, green: 125 / 255, blue: 121 / 255))
                        .multilineTextAlignment(.center).frame(width: summaryWidth > 0 ? unit * 1.18 : nil).frame(maxWidth: summaryWidth > 0 ? nil : .infinity)
                    summaryValue(row.right, winner: row.rightWinner).frame(width: summaryWidth > 0 ? unit : nil).frame(maxWidth: summaryWidth > 0 ? nil : .infinity)
                }
                .frame(maxWidth: .infinity, minHeight: 29)
                .overlay(index == 0 ? nil : Rectangle().fill(Color(red: 236 / 255, green: 236 / 255, blue: 234 / 255)).frame(height: 1), alignment: .top)
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity)
        .background(GeometryReader { geo in Color.clear.preference(key: PolysciasSummaryWidthKey.self, value: geo.size.width) })
        .onPreferenceChange(PolysciasSummaryWidthKey.self) { summaryWidth = $0 }
        .padding(.vertical, 5).padding(.horizontal, 14)
        .modifier(PolysciasDetailCard())
    }

    private func summaryValue(_ text: String, winner: Bool) -> some View {
        Text(text).font(.system(size: 14, weight: .bold)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
    }

    // MARK: Chart

    private func chartCard(_ chart: PolysciasMatchDetail.Chart) -> some View {
        let p1Color = model.winner == 1 ? ink : Color(red: 48 / 255, green: 48 / 255, blue: 46 / 255)
        let p2Color = model.winner == 2 ? ink : Color(red: 48 / 255, green: 48 / 255, blue: 46 / 255)
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top) {
                Text(model.chartTitle).font(.system(size: 17, weight: .heavy)).foregroundColor(ink)
                Spacer()
                HStack(spacing: 10) {
                    legend(model.legend[0], p1Color, dashed: false)
                    legend(model.legend[1], p2Color, dashed: true)
                }
            }
            GeometryReader { geo in
                let scale = geo.size.width / PolysciasMatchDetail.chartWidth
                ZStack(alignment: .topLeading) {
                    ForEach(Array(chart.grid.enumerated()), id: \.offset) { _, g in
                        let y = (Double(g.y) ?? 0) * scale
                        Path { p in p.move(to: CGPoint(x: PolysciasMatchDetail.chartLeft * scale, y: y)); p.addLine(to: CGPoint(x: (PolysciasMatchDetail.chartWidth - PolysciasMatchDetail.chartRight) * scale, y: y)) }
                            .stroke(Color(red: 227 / 255, green: 227 / 255, blue: 224 / 255), lineWidth: 1)
                        Text(g.label).font(.system(size: 11 * scale)).foregroundColor(muted)
                            .position(x: (PolysciasMatchDetail.chartLeft - 9) * scale - 8 * scale, y: y)
                    }
                    path(chart.p1Points, scale).stroke(p1Color, style: StrokeStyle(lineWidth: 3 * scale, lineCap: .round, lineJoin: .round))
                    path(chart.p2Points, scale).stroke(p2Color, style: StrokeStyle(lineWidth: 3 * scale, lineCap: .round, lineJoin: .round, dash: [8 * scale, 6 * scale]))
                    ForEach(Array(chart.xLabels.enumerated()), id: \.offset) { _, x in
                        Text(x.text).font(.system(size: 10 * scale)).foregroundColor(muted).position(x: (Double(x.x) ?? 0) * scale, y: (PolysciasMatchDetail.chartHeight - 18) * scale)
                    }
                    Text(chart.axis).font(.system(size: 10 * scale)).foregroundColor(muted).position(x: PolysciasMatchDetail.chartWidth / 2 * scale, y: (PolysciasMatchDetail.chartHeight - 6) * scale)
                }
            }
            .aspectRatio(PolysciasMatchDetail.chartWidth / PolysciasMatchDetail.chartHeight, contentMode: .fit)
            .accessibilityElement(children: .ignore).accessibilityLabel(chart.aria)
        }
        .padding(.top, 11).padding(.horizontal, 10).padding(.bottom, 5)
        .modifier(PolysciasDetailCard())
    }

    private func legend(_ name: String, _ color: Color, dashed: Bool) -> some View {
        HStack(spacing: 4) {
            Path { p in p.move(to: CGPoint(x: 0, y: 1)); p.addLine(to: CGPoint(x: 14, y: 1)) }
                .stroke(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [3, 2] : [])).frame(width: 14, height: 2)
            Text(name).font(.system(size: 9, weight: .semibold)).foregroundColor(Color(red: 104 / 255, green: 104 / 255, blue: 101 / 255)).lineLimit(1)
        }
    }

    private func path(_ points: [(x: Double, y: Double)], _ scale: Double) -> Path {
        Path { p in
            for (i, pt) in points.enumerated() {
                let c = CGPoint(x: pt.x * scale, y: pt.y * scale)
                if i == 0 { p.move(to: c) } else { p.addLine(to: c) }
            }
        }
    }

    // MARK: Game history

    /// SCORE-PO-REVIEW-20261130-2358 item 5: the game history in the game screen's style (PolysciasPocketHistoryRows): left player | inning |
    /// right player, the rack number centred between two lines, the game screen's balls / B / slash / spacing, both columns starting at their
    /// left edge (long ones wrap, also from the left). The rows and their order are the record's (historyRowsV1) unchanged; no next-input dot.
    private var historyCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.historyTitle).font(.system(size: 17, weight: .heavy)).foregroundColor(ink).padding(.top, 4).padding(.bottom, 6).padding(.horizontal, 10)
            PolysciasPocketHistoryRows(rows: model.history.map { row in
                                           PolysciasPocketRow(rack: row.rack, label: row.label, p1: row.p1.map(Self.pocketItem), p2: row.p2.map(Self.pocketItem), active: false)
                                       },
                                       ballColors: ballColors, width: historyWidth,
                                       rackAccessibility: { model.rackAccessibility[$0] ?? "Rack \($0)" })
        }
        .padding(.top, 5).padding(.bottom, 8)
        .modifier(PolysciasDetailCard())
        .background(GeometryReader { geo in Color.clear.preference(key: PolysciasPocketWidthKey.self, value: geo.size.width) })
        .onPreferenceChange(PolysciasPocketWidthKey.self) { historyWidth = $0 }
    }

    static func pocketItem(_ item: PolysciasMatchDetail.Item) -> PolysciasPocketItem {
        switch item {
        case .ball(let n): return .ball(n)
        case .dead(let n): return .dead(n)
        case .symbol(let s): return .symbol(s)
        }
    }
}

struct PolysciasSummaryWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PolysciasDetailCard: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color(red: 226 / 255, green: 226 / 255, blue: 223 / 255), lineWidth: 1))
            .shadow(color: .black.opacity(0.035), radius: 7, y: 3)
    }
}

/// The game icon of the public screen (`assets/icons/games/*.svg`) shown with the existing discipline icon view.
struct PolysciasRemoteSVGIcon: View {
    let source: String
    let size: CGFloat
    var body: some View {
        let id: String = {
            if source.contains("jpa") { return "jpa9" }
            if source.contains("8ball") { return "8ball" }
            if source.contains("10ball") { return "10ball" }
            if source.contains("9ball") { return "9ball" }
            if source.contains("14-1") { return "straightPool" }
            if source.contains("3cushion") { return "threeCushion" }
            return "rotation"
        }()
        PolysciasDisciplineIcon(discipline: id, size: size)
    }
}
