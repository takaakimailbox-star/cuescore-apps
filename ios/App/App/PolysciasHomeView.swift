import SwiftUI
import UIKit

struct PolysciasHomeSnapshot: Codable, Equatable {
    struct Labels: Codable, Equatable {
        var home: String
        var players: String
        var history: String
        var settings: String
        var resumeAction: String
        var resumeAccessibilityLabel: String
        var disciplineAccessibility: [String: String]

        static let japanese = Labels(
            home: "ホーム",
            players: "プレーヤー",
            history: "履歴",
            settings: "設定",
            resumeAction: "再開",
            resumeAccessibilityLabel: "中断中の試合を再開",
            disciplineAccessibility: [:]
        )
    }

    var hasInProgressMatch: Bool
    var player1Name: String
    var player2Name: String
    var player1AvatarSource: String?
    var player2AvatarSource: String?
    var inProgressDiscipline: String
    var labels: Labels

    static let empty = PolysciasHomeSnapshot(
        hasInProgressMatch: false,
        player1Name: "Player 1",
        player2Name: "Player 2",
        player1AvatarSource: nil,
        player2AvatarSource: nil,
        inProgressDiscipline: "rotation",
        labels: .japanese
    )
}

@MainActor
final class PolysciasHomeModel: ObservableObject {
    @Published private(set) var snapshot: PolysciasHomeSnapshot = .empty

    func update(_ next: PolysciasHomeSnapshot) {
        snapshot = next
    }
}

struct PolysciasHomeView: View {
    struct Discipline: Identifiable, Equatable {
        let id: String
        let name: String
        let assetName: String
    }

    static let disciplines: [Discipline] = [
        Discipline(id: "9ball", name: "9-Ball", assetName: "PolysciasGame9Ball"),
        Discipline(id: "10ball", name: "10-Ball", assetName: "PolysciasGame10Ball"),
        Discipline(id: "jpa9", name: "JPA 9-Ball", assetName: "PolysciasGameJPA9Ball"),
        Discipline(id: "rotation", name: "Rotation", assetName: "PolysciasGameRotation"),
        Discipline(id: "straightPool", name: "14-1", assetName: "PolysciasGame14_1"),
        Discipline(id: "threeCushion", name: "3 Cushion", assetName: "PolysciasGame3Cushion")
    ]

    @ObservedObject var model: PolysciasHomeModel
    let onDiscipline: (String) -> Void
    let onResume: () -> Void
    let onTab: (String) -> Void

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10)
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Image("PolysciasWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 204, height: 52)
                        .accessibilityLabel("Polyscias")
                        .accessibilityAddTraits(.isHeader)
                        .padding(.top, 28)

                    if model.snapshot.hasInProgressMatch {
                        resumeCard
                            .padding(.top, 20)
                    }

                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(Self.disciplines) { discipline in
                            disciplineTile(discipline)
                        }
                    }
                    .padding(.top, model.snapshot.hasInProgressMatch ? 20 : 36)
                    .padding(.bottom, 24)
                }
                .padding(.horizontal, 18)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .accessibilityIdentifier("polyscias.home.scroll")

            bottomNavigation
        }
        .background(Color.polysciasBackground.ignoresSafeArea())
        .tint(.primary)
        .accessibilityIdentifier("polyscias.home")
    }

    private var resumeCard: some View {
        Button(action: onResume) {
            HStack(spacing: 7) {
                Image(inProgressAssetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                    .frame(width: 44, height: 38)

                HStack(spacing: 5) {
                    playerSummary(
                        name: model.snapshot.player1Name,
                        avatarSource: model.snapshot.player1AvatarSource
                    )
                    Text("vs")
                        .font(.caption2)
                        .foregroundStyle(Color.polysciasMuted)
                        .accessibilityHidden(true)
                    playerSummary(
                        name: model.snapshot.player2Name,
                        avatarSource: model.snapshot.player2AvatarSource
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .lineLimit(1)

                HStack(spacing: 3) {
                    Text(model.snapshot.labels.resumeAction)
                    Image(systemName: "chevron.right")
                }
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.primary)
                .fixedSize()
                .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 15, style: .continuous)
                    .stroke(Color.polysciasLine, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.045), radius: 9, y: 4)
            .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(PolysciasHomeButtonStyle())
        .accessibilityLabel(model.snapshot.labels.resumeAccessibilityLabel)
        .accessibilityIdentifier("polyscias.home.resume")
    }

    private func playerSummary(name: String, avatarSource: String?) -> some View {
        HStack(spacing: 5) {
            Group {
                if let image = UIImage.polysciasWebAsset(avatarSource) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "person.fill")
                        .resizable()
                        .scaledToFit()
                        .padding(6)
                        .foregroundStyle(Color.primary)
                        .background(Color.polysciasSoft)
                }
            }
            .frame(width: 24, height: 24)
            .clipShape(Circle())
            .accessibilityHidden(true)

            Text(name)
                .font(.caption)
                .foregroundStyle(Color.polysciasStrong)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(minWidth: 29, alignment: .leading)
    }

    private func disciplineTile(_ discipline: Discipline) -> some View {
        Button {
            onDiscipline(discipline.id)
        } label: {
            HStack(spacing: 12) {
                Image(discipline.assetName)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 46, height: 46)
                    .accessibilityHidden(true)

                Text(discipline.name)
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 72)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(Color.polysciasTileLine, lineWidth: 1)
            }
            .shadow(color: .black.opacity(0.04), radius: 7, y: 3)
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(PolysciasHomeButtonStyle())
        .accessibilityLabel(
            model.snapshot.labels.disciplineAccessibility[discipline.id] ?? discipline.name
        )
        .accessibilityHint(Text(""))
        .accessibilityIdentifier("polyscias.home.discipline.\(discipline.id)")
    }

    private var bottomNavigation: some View {
        HStack(spacing: 0) {
            navigationItem(
                key: "home",
                label: model.snapshot.labels.home,
                asset: "PolysciasNavHome",
                isSelected: true
            )
            navigationItem(
                key: "player",
                label: model.snapshot.labels.players,
                asset: "PolysciasNavPlayer",
                isSelected: false
            )
            navigationItem(
                key: "history",
                label: model.snapshot.labels.history,
                asset: "PolysciasNavHistory",
                isSelected: false
            )
            navigationItem(
                key: "settings",
                label: model.snapshot.labels.settings,
                asset: "PolysciasNavSettings",
                isSelected: false
            )
        }
        .frame(minHeight: 68)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(Color.polysciasLine)
                .frame(height: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("polyscias.home.tabs")
    }

    private func navigationItem(key: String, label: String, asset: String, isSelected: Bool) -> some View {
        Button {
            if key != "home" {
                onTab(key)
            }
        } label: {
            VStack(spacing: 3) {
                Image(asset)
                    .renderingMode(key == "home" ? .original : .template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 25, height: 25)
                    .foregroundStyle(isSelected ? Color.primary : Color.polysciasNavigationMuted)
                    .opacity(key == "home" || isSelected ? 1 : 0.7)

                Text(label)
                    .font(.caption2.weight(isSelected ? .bold : .medium))
                    .foregroundStyle(isSelected ? Color.primary : Color.polysciasNavigationMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PolysciasHomeButtonStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
        .accessibilityIdentifier("polyscias.home.tab.\(key)")
    }

    private var inProgressAssetName: String {
        Self.disciplines.first(where: { $0.id == model.snapshot.inProgressDiscipline })?.assetName
            ?? "PolysciasGameRotation"
    }
}

private struct PolysciasHomeButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.82 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private extension Color {
    static let polysciasBackground = Color(red: 248 / 255, green: 248 / 255, blue: 247 / 255)
    static let polysciasLine = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)
    static let polysciasTileLine = Color(red: 239 / 255, green: 239 / 255, blue: 237 / 255)
    static let polysciasSoft = Color(red: 238 / 255, green: 238 / 255, blue: 235 / 255)
    static let polysciasMuted = Color(red: 138 / 255, green: 138 / 255, blue: 135 / 255)
    static let polysciasStrong = Color(red: 79 / 255, green: 79 / 255, blue: 76 / 255)
    static let polysciasNavigationMuted = Color(red: 150 / 255, green: 150 / 255, blue: 147 / 255)
}

extension UIImage {
    static func polysciasWebAsset(_ source: String?) -> UIImage? {
        guard var source, !source.isEmpty else { return nil }

        if source.hasPrefix("data:image/"), let comma = source.firstIndex(of: ",") {
            let encoded = String(source[source.index(after: comma)...])
            guard let data = Data(base64Encoded: encoded) else { return nil }
            return UIImage(data: data)
        }

        if let url = URL(string: source), url.scheme != nil {
            guard url.scheme == "capacitor" || url.isFileURL else { return nil }
            source = url.path
        }

        source = source.removingPercentEncoding ?? source
        source = source.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let relative = source.hasPrefix("public/") ? source : "public/\(source)"
        let extensionName = (relative as NSString).pathExtension
        let pathWithoutExtension = (relative as NSString).deletingPathExtension

        guard let path = Bundle.main.path(
            forResource: pathWithoutExtension,
            ofType: extensionName.isEmpty ? nil : extensionName
        ) else { return nil }
        return UIImage(contentsOfFile: path)
    }
}
