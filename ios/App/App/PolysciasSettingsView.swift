import SwiftUI

/// Dedicated SwiftUI Settings tab. Plan state comes from the existing StoreKit 2 entitlement owner
/// (unchanged); every row triggers the existing Web action, so the Pro gate, Backup/Restore,
/// data deletion, language, About and legal pages keep their shipped behavior.
struct PolysciasSettingsView: View {
    let payload: PolysciasSettingsPayload
    let tabLabels: PolysciasHomeSnapshot.Labels
    let onTab: (String) -> Void
    let onAction: (String) -> Void
    var savedOffset: CGFloat = 0
    var onScroll: (CGFloat) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            Text(payload.title)
                .font(.system(size: 24, weight: .heavy))
                .foregroundColor(PolysciasTheme.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .accessibilityAddTraits(.isHeader)
            PolysciasRestorableScroll(key: "settings", saved: savedOffset, onScroll: onScroll) {
                VStack(alignment: .leading, spacing: 0) {
                    sectionTitle(payload.plan.sectionTitle)
                    planCard
                    sectionTitle(payload.dataTitle)
                    dataCard
                    sectionTitle(payload.infoTitle)
                    infoCard
                    Text(payload.copyright)
                        .font(.system(size: 11))
                        .foregroundColor(PolysciasTheme.muted)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 16)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("polyscias.settings.scroll")
            PolysciasTabBar(labels: tabLabels, selected: "settings", onTab: onTab)
        }
        .background(PolysciasTheme.background.ignoresSafeArea())
        .accessibilityIdentifier("polyscias.settings")
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 16, weight: .bold))
            .foregroundColor(PolysciasTheme.ink)
            .padding(.leading, 6)
            .padding(.top, 14)
            .padding(.bottom, 10)
            .accessibilityAddTraits(.isHeader)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color(red: 222 / 255, green: 222 / 255, blue: 217 / 255), lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(Color(red: 232 / 255, green: 232 / 255, blue: 228 / 255)).frame(height: 1)
    }

    private var planCard: some View {
        card {
            Text(payload.plan.label)
                .font(.system(size: 16, weight: .bold))
                .foregroundColor(payload.plan.status == "pro" ? PolysciasTheme.ink : Color(red: 85 / 255, green: 85 / 255, blue: 82 / 255))
                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("polyscias.settings.plan.state")
            divider
            Button {
                onAction("plan")
            } label: {
                HStack {
                    Text(payload.plan.actionLabel)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(PolysciasTheme.ink)
                    Spacer()
                    PolysciasChevron()
                }
                .padding(.horizontal, 16)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .buttonStyle(PolysciasPressStyle())
            .disabled(!payload.plan.actionEnabled)
            .opacity(payload.plan.actionEnabled ? 1 : 0.55)
            .accessibilityIdentifier("polyscias.settings.plan.action")
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(payload.plan.accessibility)
    }

    private var dataCard: some View {
        card {
            ForEach(Array(payload.dataRows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { divider }
                Button {
                    onAction(row.action)
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: icon(for: row.action))
                            .font(.system(size: 18, weight: .regular))
                            .foregroundColor(PolysciasTheme.ink)
                            .frame(width: 38, height: 38)
                            .background(PolysciasTheme.softFill)
                            .clipShape(Circle())
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.title)
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(PolysciasTheme.ink)
                            Text(row.subtitle)
                                .font(.system(size: 11))
                                .foregroundColor(PolysciasTheme.secondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        Spacer(minLength: 2)
                        if let badge = row.proBadge {
                            PolysciasProBadge(label: badge)
                                .padding(.trailing, 6)
                        }
                        PolysciasChevron()
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 62)
                    .contentShape(Rectangle())
                    .opacity(row.disabled ? 0.48 : 1)
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("polyscias.settings.\(row.action)")
            }
        }
    }

    private var infoCard: some View {
        card {
            ForEach(Array(payload.infoRows.enumerated()), id: \.element.id) { index, row in
                if index > 0 { divider }
                Button {
                    onAction(row.kind)
                } label: {
                    HStack {
                        Text(row.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(PolysciasTheme.ink)
                        Spacer()
                        PolysciasChevron()
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityIdentifier("polyscias.settings.\(row.kind)")
            }
            if let note = payload.legalNote {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundColor(PolysciasTheme.secondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func icon(for action: String) -> String {
        switch action {
        case "export": return "doc.text"
        case "restore": return "clock.arrow.circlepath"
        case "delete": return "trash"
        default: return "icloud"
        }
    }
}
