import SwiftUI

/// Dedicated SwiftUI Players tab (management list). Order and search are computed in Swift
/// (PolysciasCore ports, parity-tested against the shipped JavaScript). Opening a player, the
/// editor and the add flow use the existing Web screens (legacy WebView) unchanged.
struct PolysciasPlayersView: View {
    let payload: PolysciasPlayersPayload
    let records: [PolysciasRecordSummary]
    let tabLabels: PolysciasHomeSnapshot.Labels
    let onTab: (String) -> Void
    let onOpen: (String) -> Void
    let onEdit: (String) -> Void
    let onAdd: () -> Void

    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var ordered: [PolysciasPlayer] {
        PolysciasPlayerLibraryOrder.managementOrder(players: payload.players, records: records, isPro: payload.isPro)
    }

    private var visible: [PolysciasPlayer] {
        ordered.filter { PolysciasPlayerLibraryOrder.matchesSearch($0, query: query) }
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    searchField
                        .padding(.top, 12)
                    Text(payload.labels.count)
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(PolysciasTheme.strong)
                        .padding(.leading, 8)
                        .padding(.top, 9)
                        .accessibilityIdentifier("polyscias.players.count")
                    list
                        .padding(.top, 14)
                        .padding(.bottom, 24)
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("polyscias.players.scroll")
            PolysciasTabBar(labels: tabLabels, selected: "player", onTab: onTab)
        }
        .background(PolysciasTheme.background.ignoresSafeArea())
        .accessibilityIdentifier("polyscias.players")
    }

    private var header: some View {
        ZStack {
            Text(payload.labels.title)
                .font(.system(size: 18, weight: .heavy))
                .foregroundColor(PolysciasTheme.ink)
                .accessibilityAddTraits(.isHeader)
            HStack {
                Spacer()
                Button(action: onAdd) {
                    Image(systemName: "plus")
                        .font(.system(size: 25, weight: .light))
                        .foregroundColor(PolysciasTheme.ink)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PolysciasPressStyle())
                .accessibilityLabel(payload.labels.addAccessibility)
                .accessibilityIdentifier("polyscias.players.add")
            }
            .padding(.trailing, 16)
        }
        .frame(height: 48)
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 19, weight: .regular))
                .foregroundColor(PolysciasTheme.secondary)
                .accessibilityHidden(true)
            TextField(payload.labels.searchPlaceholder, text: $query)
                .font(.system(size: 16))
                .foregroundColor(PolysciasTheme.ink)
                .textInputAutocapitalization(.never)
                .disableAutocorrection(true)
                .submitLabel(.search)
                .focused($searchFocused)
                .accessibilityIdentifier("polyscias.players.search")
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(PolysciasTheme.muted)
                        .frame(width: 30, height: 30)
                }
                .accessibilityLabel(Text("Clear"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 43)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(searchFocused ? PolysciasTheme.ink : Color(red: 214 / 255, green: 214 / 255, blue: 210 / 255), lineWidth: searchFocused ? 2 : 1)
        )
    }

    @ViewBuilder
    private var list: some View {
        if visible.isEmpty {
            Text(query.isEmpty ? "\(payload.labels.emptyLine1)\n\(payload.labels.emptyLine2)" : payload.labels.emptyNoMatch)
                .font(.system(size: 15))
                .foregroundColor(PolysciasTheme.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
                .accessibilityIdentifier("polyscias.players.empty")
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(visible.enumerated()), id: \.element.id) { index, player in
                    row(player)
                    if index < visible.count - 1 {
                        Rectangle()
                            .fill(Color(red: 236 / 255, green: 236 / 255, blue: 233 / 255))
                            .frame(height: 1)
                            .padding(.horizontal, 4)
                    }
                }
            }
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(PolysciasTheme.cardLine, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.03), radius: 6, y: 2)
        }
    }

    private func row(_ player: PolysciasPlayer) -> some View {
        HStack(spacing: 0) {
            Button {
                onOpen(player.id)
            } label: {
                HStack(spacing: 11) {
                    PolysciasAvatarView(source: player.avatarSource, size: 38)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(player.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(PolysciasTheme.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if player.isMainPlayer {
                                Text(payload.labels.primaryBadge)
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundColor(PolysciasTheme.strong)
                                    .lineLimit(1)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Color(red: 246 / 255, green: 246 / 255, blue: 244 / 255))
                                    .overlay(Capsule().stroke(Color(red: 168 / 255, green: 168 / 255, blue: 164 / 255), lineWidth: 1))
                                    .clipShape(Capsule())
                                    .fixedSize()
                            }
                        }
                        if let memo = player.memo, !memo.isEmpty {
                            Text(memo)
                                .font(.system(size: 12))
                                .foregroundColor(PolysciasTheme.secondary)
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 12)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(PolysciasPressStyle())
            .accessibilityLabel(polysciasFill(payload.labels.rowInfoAccessibility, player.name))
            .accessibilityIdentifier("polyscias.players.row.\(player.id)")

            Button {
                onEdit(player.id)
            } label: {
                Image(systemName: "pencil")
                    .font(.system(size: 17, weight: .light))
                    .foregroundColor(Color(red: 85 / 255, green: 85 / 255, blue: 82 / 255))
                    .frame(width: 44, height: 56)
                    .padding(.trailing, 4)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PolysciasPressStyle())
            .accessibilityLabel(polysciasFill(payload.labels.rowEditAccessibility, player.name))
            .accessibilityIdentifier("polyscias.players.edit.\(player.id)")
        }
    }
}
