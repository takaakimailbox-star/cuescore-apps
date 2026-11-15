import SwiftUI
import UIKit

struct PolysciasNativeEnvelope: Codable, Equatable {
    var screen: String
    var home: PolysciasHomeSnapshot
    var mirror: PolysciasMirrorSnapshot
}

struct PolysciasMirrorSnapshot: Codable, Equatable {
    struct Option: Codable, Equatable, Identifiable {
        var value: String
        var label: String
        var id: String { value }
    }

    struct Element: Codable, Equatable, Identifiable {
        var id: String
        var kind: String
        var label: String
        var value: String?
        var source: String?
        var inputType: String?
        var minimumValue: Double?
        var maximumValue: Double?
        var stepValue: Double?
        var checked: Bool?
        var disabled: Bool?
        var options: [Option]?
        var x: Double
        var y: Double
        var width: Double
        var height: Double
        var backgroundColor: String
        var foregroundColor: String
        var borderColor: String
        var borderWidth: Double
        var cornerRadius: Double
        var fontSize: Double
        var fontWeight: Double
        var textAlign: String
        var opacity: Double
        var zIndex: Double
        var accessibilityLabel: String?
    }

    var viewportWidth: Double
    var viewportHeight: Double
    var backgroundColor: String
    var elements: [Element]

    static let empty = PolysciasMirrorSnapshot(
        viewportWidth: 390,
        viewportHeight: 844,
        backgroundColor: "rgb(248, 248, 247)",
        elements: []
    )
}

@MainActor
final class PolysciasNativeAppModel: ObservableObject {
    @Published private(set) var screen = "home"
    @Published private(set) var mirror: PolysciasMirrorSnapshot = .empty

    func update(_ envelope: PolysciasNativeEnvelope) {
        screen = envelope.screen
        mirror = envelope.mirror
    }
}

struct PolysciasNativeRootView: View {
    @ObservedObject var model: PolysciasNativeAppModel
    @ObservedObject var homeModel: PolysciasHomeModel
    let onDiscipline: (String) -> Void
    let onResume: () -> Void
    let onTab: (String) -> Void
    let onElementAction: (String, String?) -> Void
    let onScroll: (Double) -> Void

    var body: some View {
        Group {
            if model.screen == "home" {
                PolysciasHomeView(
                    model: homeModel,
                    onDiscipline: onDiscipline,
                    onResume: onResume,
                    onTab: onTab
                )
            } else {
                PolysciasNativeScreenView(
                    snapshot: model.mirror,
                    onAction: onElementAction,
                    onScroll: onScroll
                )
            }
        }
        .background(Color(css: model.mirror.backgroundColor).ignoresSafeArea())
        .preferredColorScheme(.light)
        .accessibilityIdentifier("polyscias.native.root.\(model.screen)")
    }
}

struct PolysciasNativeScreenView: View {
    let snapshot: PolysciasMirrorSnapshot
    let onAction: (String, String?) -> Void
    let onScroll: (Double) -> Void

    var body: some View {
        GeometryReader { geometry in
            let scale = geometry.size.width / max(snapshot.viewportWidth, 1)
            ZStack(alignment: .topLeading) {
                Color(css: snapshot.backgroundColor)
                    .ignoresSafeArea()

                ForEach(snapshot.elements) { element in
                    PolysciasMirrorElementView(element: element, onAction: onAction)
                        .frame(
                            width: max(element.width * scale, 1),
                            height: max(element.height * scale, 1)
                        )
                        .position(
                            x: (element.x + element.width / 2) * scale,
                            y: (element.y + element.height / 2) * scale
                        )
                        .opacity(element.opacity)
                        .zIndex(element.zIndex)
                        .allowsHitTesting(["button", "input", "select", "checkbox", "range"].contains(element.kind))
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
            .contentShape(Rectangle())
            .simultaneousGesture(
                DragGesture(minimumDistance: 18)
                    .onEnded { gesture in
                        guard abs(gesture.translation.height) > abs(gesture.translation.width) else { return }
                        onScroll(-gesture.translation.height / max(scale, 0.01))
                    }
            )
        }
        .ignoresSafeArea()
        .accessibilityIdentifier("polyscias.native.compatibility-screen")
    }
}

private struct PolysciasMirrorElementView: View {
    let element: PolysciasMirrorSnapshot.Element
    let onAction: (String, String?) -> Void
    @State private var draftValue: String
    @State private var sliderValue: Double

    init(element: PolysciasMirrorSnapshot.Element, onAction: @escaping (String, String?) -> Void) {
        self.element = element
        self.onAction = onAction
        _draftValue = State(initialValue: element.value ?? "")
        _sliderValue = State(initialValue: Double(element.value ?? "") ?? 0)
    }

    var body: some View {
        Group {
            switch element.kind {
            case "box":
                roundedBackground
            case "image":
                image
            case "button":
                button
            case "input":
                input
            case "select":
                select
            case "checkbox":
                checkbox
            case "range":
                range
            case "text":
                label
            default:
                label
            }
        }
        .accessibilityIdentifier(
            element.kind == "text" || element.kind == "box"
                ? ""
                : "polyscias.native.element.\(element.id)"
        )
        .onChange(of: element.value) { next in
            draftValue = next ?? ""
            sliderValue = Double(next ?? "") ?? sliderValue
        }
    }

    private var roundedBackground: some View {
        RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous)
            .fill(Color(css: element.backgroundColor))
            .overlay {
                RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous)
                    .stroke(Color(css: element.borderColor), lineWidth: element.borderWidth)
            }
            .accessibilityHidden(true)
    }

    private var label: some View {
        Text(element.label)
            .font(.system(size: max(element.fontSize, 8), weight: fontWeight))
            .foregroundColor(Color(css: element.foregroundColor))
            .multilineTextAlignment(textAlignment)
            .lineLimit(nil)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
            .accessibilityLabel(element.accessibilityLabel ?? element.label)
    }

    @ViewBuilder
    private var image: some View {
        if let assetName = nativeNavigationAssetName {
            Image(assetName)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
                .foregroundColor(Color(css: element.foregroundColor))
                .accessibilityLabel(element.accessibilityLabel ?? element.label)
        } else if let symbolName = nativeSystemSymbolName {
            Image(systemName: symbolName)
                .resizable()
                .scaledToFit()
                .foregroundColor(Color(css: element.foregroundColor))
                .accessibilityLabel(element.accessibilityLabel ?? element.label)
        } else if let picture = UIImage.polysciasWebAsset(element.source) {
            Image(uiImage: picture)
                .resizable()
                .scaledToFit()
                .accessibilityLabel(element.accessibilityLabel ?? element.label)
        } else {
            Color.clear.accessibilityHidden(true)
        }
    }

    private var nativeNavigationAssetName: String? {
        guard element.source?.hasPrefix("data:image/svg+xml") == true else { return nil }
        let label = element.accessibilityLabel ?? ""
        if label.contains("ホーム") || label.localizedCaseInsensitiveContains("home") {
            return "PolysciasNavHome"
        }
        if label.contains("プレーヤー") || label.localizedCaseInsensitiveContains("player") {
            return "PolysciasNavPlayer"
        }
        if label.contains("履歴") || label.localizedCaseInsensitiveContains("history") {
            return "PolysciasNavHistory"
        }
        if label.contains("設定") || label.localizedCaseInsensitiveContains("settings") {
            return "PolysciasNavSettings"
        }
        return nil
    }

    private var nativeSystemSymbolName: String? {
        guard element.source?.hasPrefix("data:image/svg+xml") == true else { return nil }
        let label = element.accessibilityLabel ?? ""
        if label.contains("新規プレーヤー") || label.localizedCaseInsensitiveContains("new player") {
            return "plus"
        }
        if label.contains("編集") || label.localizedCaseInsensitiveContains("edit") {
            return "pencil"
        }
        if label.contains("戻る") || label.localizedCaseInsensitiveContains("back") {
            return "chevron.left"
        }
        return nil
    }

    private var button: some View {
        Button {
            onAction(element.id, nil)
        } label: {
            Text(element.label)
                .font(.system(size: max(element.fontSize, 10), weight: fontWeight))
                .foregroundColor(Color(css: element.foregroundColor))
                .multilineTextAlignment(textAlignment)
                .minimumScaleFactor(0.68)
                .lineLimit(3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: frameAlignment)
                .padding(.horizontal, min(8, max(0, element.width * 0.03)))
                .background(Color(css: element.backgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous)
                        .stroke(Color(css: element.borderColor), lineWidth: element.borderWidth)
                }
        }
        .buttonStyle(.plain)
        .disabled(element.disabled == true)
        .accessibilityLabel(element.accessibilityLabel ?? element.label)
    }

    @ViewBuilder
    private var input: some View {
        if element.inputType == "number" {
            TextField(element.label, text: $draftValue)
                .keyboardType(.numberPad)
                .onChange(of: draftValue) { next in
                    guard next != element.value else { return }
                    onAction(element.id, next)
                }
                .polysciasInputStyle(element)
        } else if element.inputType == "textarea" {
            TextEditor(text: $draftValue)
                .onChange(of: draftValue) { next in
                    guard next != element.value else { return }
                    onAction(element.id, next)
                }
                .polysciasInputStyle(element)
        } else {
            TextField(element.label, text: $draftValue)
                .onChange(of: draftValue) { next in
                    guard next != element.value else { return }
                    onAction(element.id, next)
                }
                .polysciasInputStyle(element)
        }
    }

    private var select: some View {
        Menu {
            ForEach(element.options ?? []) { option in
                Button(option.label) { onAction(element.id, option.value) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(selectedOptionLabel)
                    .lineLimit(2)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
            }
            .font(.system(size: max(element.fontSize, 10), weight: fontWeight))
            .foregroundColor(Color(css: element.foregroundColor))
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(css: element.backgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous)
                    .stroke(Color(css: element.borderColor), lineWidth: max(element.borderWidth, 1))
            }
        }
        .disabled(element.disabled == true)
        .accessibilityLabel(element.accessibilityLabel ?? element.label)
    }

    private var checkbox: some View {
        Button {
            let nextValue = element.inputType == "radio"
                ? "true"
                : (element.checked == true) ? "false" : "true"
            onAction(element.id, nextValue)
        } label: {
            Image(systemName: element.checked == true ? "checkmark.square.fill" : "square")
                .resizable()
                .scaledToFit()
                .foregroundColor(Color(css: element.foregroundColor))
                .padding(2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(element.accessibilityLabel ?? element.label)
        .accessibilityValue(element.checked == true ? "On" : "Off")
    }

    private var range: some View {
        let lower = element.minimumValue ?? 0
        let upper = max(lower + 0.0001, element.maximumValue ?? max(1, sliderValue * 2 + 1))
        return Slider(value: $sliderValue, in: lower...upper, step: max(element.stepValue ?? 1, 0.0001)) { editing in
            if !editing { onAction(element.id, String(sliderValue)) }
        }
        .tint(Color(css: element.foregroundColor))
        .accessibilityLabel(element.accessibilityLabel ?? element.label)
    }

    private var selectedOptionLabel: String {
        element.options?.first(where: { $0.value == element.value })?.label
            ?? element.label
    }

    private var fontWeight: Font.Weight {
        switch element.fontWeight {
        case 700...: return .bold
        case 600..<700: return .semibold
        case 500..<600: return .medium
        case ..<300: return .light
        default: return .regular
        }
    }

    private var textAlignment: TextAlignment {
        switch element.textAlign {
        case "center": return .center
        case "right", "end": return .trailing
        default: return .leading
        }
    }

    private var frameAlignment: Alignment {
        switch element.textAlign {
        case "center": return .center
        case "right", "end": return .trailing
        default: return .leading
        }
    }
}

private extension View {
    func polysciasInputStyle(_ element: PolysciasMirrorSnapshot.Element) -> some View {
        self
            .font(.system(size: max(element.fontSize, 11)))
            .foregroundColor(Color(css: element.foregroundColor))
            .padding(.horizontal, 8)
            .background(Color(css: element.backgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: element.cornerRadius, style: .continuous)
                    .stroke(Color(css: element.borderColor), lineWidth: max(element.borderWidth, 1))
            }
            .accessibilityLabel(element.accessibilityLabel ?? element.label)
    }
}

extension Color {
    init(css: String) {
        if css.hasPrefix("color(srgb ") {
            let values = css
                .replacingOccurrences(of: "color(srgb ", with: "")
                .replacingOccurrences(of: ")", with: "")
                .split(separator: " ")
                .compactMap { Double($0) }
            if values.count >= 3 {
                self.init(
                    red: min(max(values[0], 0), 1),
                    green: min(max(values[1], 0), 1),
                    blue: min(max(values[2], 0), 1),
                    opacity: values.count > 3 ? min(max(values[3], 0), 1) : 1
                )
                return
            }
        }
        let numbers = css
            .replacingOccurrences(of: "rgba(", with: "")
            .replacingOccurrences(of: "rgb(", with: "")
            .replacingOccurrences(of: ")", with: "")
            .split(separator: ",")
            .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
        if numbers.count >= 3 {
            self.init(
                red: min(max(numbers[0] / 255, 0), 1),
                green: min(max(numbers[1] / 255, 0), 1),
                blue: min(max(numbers[2] / 255, 0), 1),
                opacity: numbers.count > 3 ? min(max(numbers[3], 0), 1) : 1
            )
        } else {
            self = .clear
        }
    }
}
