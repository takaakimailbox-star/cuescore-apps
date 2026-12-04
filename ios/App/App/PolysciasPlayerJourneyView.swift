import SwiftUI

// Polyscias full-native Gate3 G3B (2026-11-26): the screens the player hub opens, drawn from PolysciasPlayerJourney models (checked against the
// public DOM: 372 views / 4,173 values). Layout per the public CSS: journey overlay #f7f7f5, header 58 | title 21 pt | 58 with a 48 pt back,
// summary bar (52 pt, 3 columns), month headings, 56 pt match cards (all-matches / opponent variants), opponent rows (66 pt), and the trend page
// (white 58 pt header, #f4f4f1 page, cards with a 24 pt latest value and the 620 x 190 cumulative chart; a point tap shows "date　value").
// The journey and trend pages cover the tab bar, as the public fixed overlays do.

private let journeyInk = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
private let journeyMuted = Color(red: 102 / 255, green: 102 / 255, blue: 102 / 255)
private let journeyLine = Color(red: 229 / 255, green: 229 / 255, blue: 226 / 255)
private let journeyPage = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)

private struct JourneyHeader: View {
    let title: String
    let backLabel: String
    let onBack: () -> Void
    var body: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.system(size: 22, weight: .regular)).foregroundColor(journeyInk).frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel(backLabel).accessibilityIdentifier("polyscias.journey.back")
            .frame(width: 58, alignment: .leading)
            Text(title).font(.system(size: 21, weight: .bold)).foregroundColor(journeyInk).lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Color.clear.frame(width: 58, height: 1)
        }
        .padding(.horizontal, 12).frame(minHeight: 64).background(journeyPage)
    }
}

struct PolysciasJourneyHistoryView: View {
    let model: PolysciasPlayerJourney.HistoryModel
    let opponentFixed: Bool
    var onBack: () -> Void = {}
    var onRow: (String) -> Void = { _ in }
    var saved: CGFloat = 0
    var onScroll: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            JourneyHeader(title: model.title, backLabel: model.back, onBack: onBack)
            PolysciasRestorableScroll(key: "page", saved: saved, onScroll: onScroll) {
                VStack(alignment: .leading, spacing: 12) {
                    summary.padding(.bottom, opponentFixed ? 20 : 0)
                    if let empty = model.empty {
                        Text(empty).font(.system(size: 13)).foregroundColor(journeyMuted).frame(maxWidth: .infinity).padding(.vertical, 24)
                            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(journeyLine, lineWidth: 1))
                    }
                    ForEach(Array(model.groups.enumerated()), id: \.offset) { index, group in
                        Text(group.month).font(.system(size: 20, weight: .bold)).foregroundColor(journeyInk).padding(.top, index == 0 ? 0 : 20).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 8) {
                            ForEach(Array(group.rows.enumerated()), id: \.offset) { _, row in rowView(row) }
                        }
                    }
                }
                .padding(.top, opponentFixed ? 20 : 8).padding(.horizontal, opponentFixed ? 16 : 14).padding(.bottom, 28)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
        }
        .background(journeyPage.ignoresSafeArea())
        .accessibilityIdentifier("polyscias.journey.history")
    }

    private var summary: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.summary.enumerated()), id: \.offset) { index, item in
                VStack(spacing: 0) {
                    Text(item.label).font(.system(size: 12, weight: .semibold)).foregroundColor(journeyMuted)
                    Text(item.value).font(.system(size: 18, weight: .bold)).foregroundColor(journeyInk).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(index == 0 ? nil : Rectangle().fill(journeyLine).frame(width: 1), alignment: .leading)
                .accessibilityElement(children: .ignore).accessibilityLabel(item.aria)
            }
        }
        .frame(height: 52)
        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(journeyLine, lineWidth: 1))
        .accessibilityElement(children: .contain).accessibilityLabel(model.summaryAria)
    }

    private func rowView(_ row: PolysciasPlayerJourney.HistoryRow) -> some View {
        let win = !row.loss
        let green = Color(red: 30 / 255, green: 142 / 255, blue: 62 / 255), red = Color(red: 217 / 255, green: 48 / 255, blue: 37 / 255)
        return Button { onRow(row.id) } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(row.date).font(.system(size: 12)).foregroundColor(Color(red: 95 / 255, green: 99 / 255, blue: 104 / 255)).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(row.result).font(.system(size: 9, weight: .heavy)).foregroundColor(win ? green : red).padding(.horizontal, 7).frame(height: 16)
                            .background(opponentFixed ? Color.white : (win ? Color(red: 230 / 255, green: 244 / 255, blue: 234 / 255) : Color(red: 253 / 255, green: 231 / 255, blue: 233 / 255)))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(opponentFixed ? RoundedRectangle(cornerRadius: 8).stroke(win ? green : red, lineWidth: 1) : nil)
                    }
                    .frame(height: 16)
                    HStack(spacing: 8) {
                        if let avatar = row.avatar { PolysciasAvatarView(source: avatar.src, size: 28).clipShape(Circle()).accessibilityHidden(true) }
                        if let opponent = row.opponent { Text(opponent).font(.system(size: 14, weight: .bold)).foregroundColor(journeyInk).lineLimit(1).truncationMode(.tail) }
                        PolysciasRemoteSVGIcon(source: row.icon, size: 22).accessibilityHidden(true)
                        Text(row.race).font(.system(size: 12)).foregroundColor(journeyMuted).lineLimit(1)
                        Spacer(minLength: 4)
                        HStack(spacing: 4) {
                            Text(row.scores.first?.text ?? "").foregroundColor(row.scores.first?.cls == "winner" ? journeyInk : Color(red: 150 / 255, green: 150 / 255, blue: 147 / 255))
                            Text("−").font(.system(size: 20, weight: .regular)).foregroundColor(Color(red: 95 / 255, green: 99 / 255, blue: 104 / 255))
                            Text(row.scores.last?.text ?? "").foregroundColor(row.scores.last?.cls == "winner" ? journeyInk : Color(red: 150 / 255, green: 150 / 255, blue: 147 / 255))
                        }
                        .font(.system(size: 20, weight: .heavy)).monospacedDigit().frame(minWidth: 54, alignment: .trailing)
                    }
                    .frame(height: 28)
                }
                Text("›").font(.system(size: 22)).foregroundColor(Color(red: 137 / 255, green: 137 / 255, blue: 133 / 255)).frame(width: 10)
            }
            .padding(.vertical, 5).padding(.horizontal, 16).frame(height: 56)
            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(journeyLine, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore).accessibilityLabel(row.aria).accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("polyscias.journey.row.\(row.id)")
    }
}

struct PolysciasJourneyRivalsView: View {
    let model: PolysciasPlayerJourney.RivalsModel
    var onBack: () -> Void = {}
    var onRow: (String) -> Void = { _ in }
    var saved: CGFloat = 0
    var onScroll: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            JourneyHeader(title: model.title, backLabel: model.back, onBack: onBack)
            PolysciasRestorableScroll(key: "page", saved: saved, onScroll: onScroll) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        PolysciasAvatarView(source: model.avatar.src, size: 36).clipShape(Circle())
                        Text(model.name).font(.system(size: 22, weight: .bold)).foregroundColor(journeyInk).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: 4)
                        HStack(spacing: 7) {
                            PolysciasRemoteSVGIcon(source: model.icon, size: 28)
                            Text(model.discipline).font(.system(size: 16, weight: .semibold)).foregroundColor(journeyInk).lineLimit(1).frame(maxWidth: 112, alignment: .leading)
                        }
                    }
                    .frame(height: 52).padding(.bottom, 20)
                    .accessibilityElement(children: .ignore).accessibilityLabel(model.contextAria)
                    Text(model.heading).font(.system(size: 20, weight: .bold)).foregroundColor(journeyInk).accessibilityAddTraits(.isHeader)
                    if let empty = model.empty {
                        Text(empty).font(.system(size: 13)).foregroundColor(journeyMuted).frame(maxWidth: .infinity).padding(.vertical, 24)
                            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(journeyLine, lineWidth: 1))
                    }
                    VStack(spacing: 8) {
                        ForEach(Array(model.rows.enumerated()), id: \.offset) { _, row in
                            Button { onRow(row.key) } label: {
                                HStack(spacing: 9) {
                                    PolysciasAvatarView(source: row.avatar.src, size: 42).clipShape(Circle()).frame(width: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(row.name).font(.system(size: 16, weight: .bold)).foregroundColor(journeyInk).lineLimit(1)
                                        HStack(spacing: 8) { ForEach(row.meta, id: \.self) { Text($0).font(.system(size: 11)).foregroundColor(journeyMuted) } }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(row.rateLabel).font(.system(size: 10)).foregroundColor(journeyMuted)
                                        Text(row.rate).font(.system(size: 17, weight: .bold)).foregroundColor(journeyInk)
                                    }
                                    Text("›").font(.system(size: 22)).foregroundColor(Color(red: 137 / 255, green: 137 / 255, blue: 133 / 255)).frame(width: 12)
                                }
                                .padding(.vertical, 8).padding(.horizontal, 11).frame(minHeight: 66)
                                .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(journeyLine, lineWidth: 1))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityElement(children: .ignore).accessibilityLabel(row.aria).accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("polyscias.journey.rival.\(row.key)")
                        }
                    }
                }
                .padding(.top, 8).padding(.horizontal, 14).padding(.bottom, 28)
                .frame(maxWidth: 720).frame(maxWidth: .infinity)
            }
        }
        .background(journeyPage.ignoresSafeArea())
        .accessibilityIdentifier("polyscias.journey.rivals")
    }
}

struct PolysciasTrendsView: View {
    let model: PolysciasPlayerJourney.TrendsModel
    var onBack: () -> Void = {}
    var saved: CGFloat = 0
    var onScroll: (CGFloat) -> Void = { _ in }
    @State private var callouts: [String: String] = [:]

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left").font(.system(size: 22)).foregroundColor(journeyInk).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel(model.back).accessibilityIdentifier("polyscias.trends.back")
                    .frame(width: 48)
                    Text(model.title).font(.system(size: 18, weight: .bold)).foregroundColor(journeyInk).lineLimit(1).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                    Color.clear.frame(width: 48, height: 1)
                }
                .frame(minHeight: 58).background(Color.white)
                .overlay(Rectangle().fill(Color(red: 222 / 255, green: 222 / 255, blue: 217 / 255)).frame(height: 1), alignment: .bottom)
                PolysciasRestorableScroll(key: "page", saved: saved, onScroll: onScroll) {
                    VStack(spacing: 10) {
                        ForEach(Array(model.cards.enumerated()), id: \.offset) { _, card in cardView(card) }
                    }
                    // Gate4 Review05: .pd12-trends-scroll padding 10 px 12 px 18 px, with 10 px sides at 390 px or less (ui-revision-v12.css);
                    // the last card's 10 px bottom margin stays above the 18 px bottom padding.
                    .padding(.top, 10).padding(.horizontal, geo.size.width <= 390 ? 10 : 12).padding(.bottom, 28)
                    .frame(maxWidth: 720).frame(maxWidth: .infinity)
                }
            }
            .background(Color(red: 244 / 255, green: 244 / 255, blue: 241 / 255).ignoresSafeArea())
            .accessibilityIdentifier("polyscias.trends")
        }
    }

    private func cardView(_ card: PolysciasPlayerJourney.TrendCard) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 12) {
                // Gate4 Review05: .pd12-trend-card h2 17 px; small 11 px #777, 3 px below.
                VStack(alignment: .leading, spacing: 3) {
                    Text(card.label).font(.system(size: 17, weight: .bold)).foregroundColor(journeyInk).accessibilityAddTraits(.isHeader)
                    Text(card.small).font(.system(size: 11)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255))
                }
                Spacer()
                Text(card.latest).font(.system(size: 24, weight: .bold)).foregroundColor(journeyInk).lineLimit(1)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
            if let chart = card.chart { chartView(chart, key: card.key) }
            else if let empty = card.empty { Text(empty).font(.system(size: 12)).foregroundColor(journeyMuted).frame(maxWidth: .infinity).padding(28) }
            if let callout = callouts[card.key] {
                Text(callout).font(.system(size: 12, weight: .bold)).foregroundColor(.white).padding(.vertical, 6).padding(.horizontal, 10)
                    .background(journeyInk).clipShape(RoundedRectangle(cornerRadius: 9)).frame(maxWidth: .infinity).padding(.top, 4)
            }
        }
        .padding(.top, 12).padding(.horizontal, 10).padding(.bottom, 10)
        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(red: 226 / 255, green: 226 / 255, blue: 221 / 255), lineWidth: 1))
    }

    /// Tap width of a point: 30 pt, but never wider than the gap to its neighbour, so a tap opens the point under it (Codex Continue Review14).
    private func hitWidth(_ chart: PolysciasPlayerJourney.TrendChart, _ s: Double) -> CGFloat {
        guard chart.pointValues.count > 1 else { return 30 }
        let gap = abs(chart.pointValues[1].x - chart.pointValues[0].x) * s
        return CGFloat(min(30, max(4, gap)))
    }

    /// Gate4 Review05: the public `.pd12-chart-scroll .analysis-b4-chart` is 154 px tall, and its 620 × 190 SVG keeps the default
    /// preserveAspectRatio (xMidYMid meet): one scale s = min(width / 620, 154 / 190), drawing centred in the box (at 375 pt: s ≈ 0.537,
    /// a 102 pt drawing with 26 pt above and below). Everything inside the SVG scales with it, as in the public CSS final cascade
    /// (ui-revision-v12.css): grid 1, axis 1.2, line 3, point r 5 with stroke 3, labels 11 px weight 750 in #242424.
    /// Coordinates, labels and values are the unchanged Core chart model; the tap width stays hitWidth (never wider than the neighbour gap).
    private func chartView(_ chart: PolysciasPlayerJourney.TrendChart, key: String) -> some View {
        GeometryReader { geo in
            let w = PolysciasPlayerJourney.chartWidth, h = PolysciasPlayerJourney.chartHeight
            let s = min(Double(geo.size.width) / w, Double(geo.size.height) / h)
            let dx = (Double(geo.size.width) - w * s) / 2, dy = (Double(geo.size.height) - h * s) / 2
            ZStack(alignment: .topLeading) {
                ForEach(Array(chart.gridValues.enumerated()), id: \.offset) { _, y in
                    Path { p in p.move(to: CGPoint(x: dx + 48 * s, y: dy + y * s)); p.addLine(to: CGPoint(x: dx + (w - 48) * s, y: dy + y * s)) }
                        .stroke(Color(red: 212 / 255, green: 212 / 255, blue: 207 / 255), lineWidth: 1 * s)
                }
                ForEach(Array(chart.yLabels.enumerated()), id: \.offset) { _, label in
                    Text(label.text).font(.system(size: 11 * s, weight: .bold)).foregroundColor(Color(red: 36 / 255, green: 36 / 255, blue: 36 / 255))
                        .fixedSize().frame(width: 40 * s, alignment: .trailing).position(x: dx + 20 * s, y: dy + ((Double(label.y) ?? 0) - 4) * s)
                }
                Path { p in
                    p.move(to: CGPoint(x: dx + 48 * s, y: dy + 16 * s)); p.addLine(to: CGPoint(x: dx + 48 * s, y: dy + (h - 38) * s))
                    p.addLine(to: CGPoint(x: dx + (w - 48) * s, y: dy + (h - 38) * s))
                }
                .stroke(Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255), lineWidth: 1.2 * s)
                ForEach(Array(chart.lineValues.enumerated()), id: \.offset) { _, line in
                    Path { p in for (i, pt) in line.enumerated() { let c = CGPoint(x: dx + pt.x * s, y: dy + pt.y * s); if i == 0 { p.move(to: c) } else { p.addLine(to: c) } } }
                        .stroke(journeyInk, style: StrokeStyle(lineWidth: 3 * s, lineCap: .round, lineJoin: .round))
                }
                ForEach(Array(chart.points.enumerated()), id: \.offset) { index, point in
                    let pv = chart.pointValues[index]
                    Button { callouts[key] = "\(point.date)\u{3000}\(point.value)" } label: {
                        Circle().fill(Color.white).overlay(Circle().stroke(journeyInk, lineWidth: 3 * s)).frame(width: 10 * s, height: 10 * s)
                            .frame(width: hitWidth(chart, s), height: 30).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .position(x: dx + pv.x * s, y: dy + pv.y * s)
                    .accessibilityLabel(point.aria)
                }
                ForEach(Array(chart.xLabels.enumerated()), id: \.offset) { _, label in
                    Text(label.text).font(.system(size: 11 * s, weight: .bold)).foregroundColor(Color(red: 36 / 255, green: 36 / 255, blue: 36 / 255)).fixedSize()
                        .position(x: dx + (Double(label.x) ?? 0) * s, y: dy + (h - 14) * s)
                }
            }
        }
        .frame(height: 154)
        .accessibilityElement(children: .contain).accessibilityLabel(chart.aria)
    }
}
