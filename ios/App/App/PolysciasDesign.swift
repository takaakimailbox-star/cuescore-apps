import SwiftUI
import UIKit

/// Shared visual tokens taken from the shipped Web CSS (navigation-shell-phase1.css, settings,
/// history and setup styles) so that dedicated SwiftUI screens match the adopted design.
enum PolysciasTheme {
    static let background = Color(red: 248 / 255, green: 248 / 255, blue: 247 / 255)
    static let surface = Color.white
    static let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)            // #171717
    static let strong = Color(red: 51 / 255, green: 51 / 255, blue: 51 / 255)
    static let secondary = Color(red: 102 / 255, green: 102 / 255, blue: 102 / 255)   // #666
    static let muted = Color(red: 150 / 255, green: 150 / 255, blue: 147 / 255)       // #969693
    static let placeholder = Color(red: 150 / 255, green: 150 / 255, blue: 146 / 255) // #969692
    static let line = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)        // #dededb
    static let cardLine = Color(red: 228 / 255, green: 228 / 255, blue: 224 / 255)
    static let softFill = Color(red: 238 / 255, green: 238 / 255, blue: 235 / 255)    // #eeeeeb
    static let chipSelectedFill = Color(red: 244 / 255, green: 244 / 255, blue: 242 / 255)
    static let chevron = Color(red: 139 / 255, green: 69 / 255, blue: 19 / 255)       // settings chevron (brown)
    static let pressed = Color(red: 238 / 255, green: 238 / 255, blue: 236 / 255)
    static let tabBar = Color(red: 250 / 255, green: 250 / 255, blue: 248 / 255).opacity(0.96)
    static let gold = Color(red: 244 / 255, green: 180 / 255, blue: 0)
    static let winner = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    static let loser = Color(red: 150 / 255, green: 150 / 255, blue: 147 / 255)
}

/// Asset name for a discipline icon (adopted Home icons, shared by every screen).
func polysciasDisciplineAsset(_ id: String) -> String {
    switch id {
    case "8ball": return "PolysciasGame8Ball"
    case "9ball": return "PolysciasGame9Ball"
    case "10ball": return "PolysciasGame10Ball"
    case "jpa9": return "PolysciasGameJPA9Ball"
    case "straightPool": return "PolysciasGame14_1"
    case "threeCushion": return "PolysciasGame3Cushion"
    default: return "PolysciasGameRotation"
    }
}

// MARK: - Press feedback

struct PolysciasPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var pressedOpacity: Double = 0.82

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? pressedOpacity : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - Bottom navigation (same tokens as the Web tab bar and the PASS Home screen)

struct PolysciasTabBar: View {
    let labels: PolysciasHomeSnapshot.Labels
    let selected: String
    let onTab: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            item("home", labels.home, "PolysciasNavHome")
            item("player", labels.players, "PolysciasNavPlayer")
            item("history", labels.history, "PolysciasNavHistory")
            item("settings", labels.settings, "PolysciasNavSettings")
        }
        .padding(.horizontal, 6)
        .padding(.top, 5)
        .frame(minHeight: 68, alignment: .top)
        .background(PolysciasTheme.tabBar.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(PolysciasTheme.line).frame(height: 1)
        }
        .shadow(color: .black.opacity(0.035), radius: 9, y: -5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("polyscias.tabs")
    }

    private func item(_ key: String, _ label: String, _ asset: String) -> some View {
        let isSelected = key == selected
        return Button {
            onTab(key)
        } label: {
            VStack(spacing: 3) {
                Group {
                    if key == "home" {
                        Image(asset)
                            .resizable()
                            .renderingMode(.original)
                            .scaledToFit()
                            .opacity(isSelected ? 1 : 0.42)
                    } else {
                        Image(asset)
                            .resizable()
                            .renderingMode(.template)
                            .scaledToFit()
                            .foregroundColor(isSelected ? PolysciasTheme.ink : PolysciasTheme.muted)
                    }
                }
                .frame(width: 25, height: 25)
                .accessibilityHidden(true)

                Text(label)
                    .font(.system(size: 10, weight: isSelected ? .heavy : .semibold))
                    .foregroundColor(isSelected ? PolysciasTheme.ink : PolysciasTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(PolysciasPressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
        .accessibilityIdentifier("polyscias.tab.\(key)")
    }
}

// MARK: - Images from the bundled Web assets (avatars, data-URL photos)

final class PolysciasImageCache {
    static let shared = PolysciasImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(_ source: String?) -> UIImage? {
        guard let source, !source.isEmpty else { return nil }
        let key = source as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = UIImage.polysciasWebAsset(source) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }
}

struct PolysciasAvatarView: View {
    let source: String?
    var size: CGFloat
    var background: Color = PolysciasTheme.softFill

    var body: some View {
        Group {
            if let image = PolysciasImageCache.shared.image(source) ?? PolysciasImageCache.shared.image(PolysciasAvatar.defaultSource) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                Image(systemName: "person.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.25)
                    .foregroundColor(PolysciasTheme.ink)
            }
        }
        .frame(width: size, height: size)
        .background(background)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

// MARK: - Official ball icon (CueScore BallIcon v2.0: ring color, number, marks for 9-15)

struct PolysciasBallView: View {
    let number: Int
    var diameter: CGFloat
    var colorHex: String?
    var used: Bool = false
    var selected: Bool = false
    var dead: Bool = false

    static let colors: [Int: String] = [
        1: "#F4B400", 2: "#0057B8", 3: "#E53935", 4: "#EC4899", 5: "#FB8C00",
        6: "#43A047", 7: "#8D5E34", 8: "#111111", 9: "#F4B400", 10: "#0057B8",
        11: "#E53935", 12: "#EC4899", 13: "#FB8C00", 14: "#43A047", 15: "#8D5E34"
    ]

    var body: some View {
        let ring = Color(hex: colorHex ?? Self.colors[number] ?? "#111111")
        let line = max(1.6, diameter * 0.055)
        ZStack {
            Circle().fill(selected ? ring.opacity(0.14) : Color.white)
            Circle().strokeBorder(ring, lineWidth: line)
            if number >= 9 {
                HStack(spacing: 0) {
                    Capsule().fill(ring).frame(width: diameter * 0.15, height: line * 1.05)
                    Spacer(minLength: 0)
                    Capsule().fill(ring).frame(width: diameter * 0.15, height: line * 1.05)
                }
                .padding(.horizontal, diameter * 0.06)
            }
            Text("\(number)")
                .font(.system(size: diameter * (number >= 10 ? 0.36 : 0.42), weight: .heavy, design: .rounded))
                .foregroundColor(PolysciasTheme.ink)
                .minimumScaleFactor(0.6)
            if dead {
                Rectangle()
                    .fill(PolysciasTheme.ink)
                    .frame(width: diameter * 0.9, height: max(1.5, diameter * 0.06))
                    .rotationEffect(.degrees(-45))
            }
        }
        .frame(width: diameter, height: diameter)
        .opacity(used ? 0.24 : 1)
    }
}

// MARK: - Toast (same position, color and timing class as the Web `.toast`)

struct PolysciasToastView: View {
    let toast: PolysciasToastPayload

    var body: some View {
        VStack(spacing: 2) {
            Text(toast.title)
                .font(.system(size: 15, weight: .bold))
                .lineLimit(1)
            if !toast.message.isEmpty {
                Text(toast.message)
                    .font(.system(size: 13, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 22)
        .padding(.vertical, 11)
        .background(Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255).opacity(0.96))
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
        .padding(.horizontal, 24)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
        .accessibilityIdentifier("polyscias.toast")
    }
}

extension Color {
    init(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: text).scanHexInt64(&value)
        if text.count == 3 {
            let r = Double((value >> 8) & 0xF) / 15, g = Double((value >> 4) & 0xF) / 15, b = Double(value & 0xF) / 15
            self.init(red: r, green: g, blue: b)
        } else {
            self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
        }
    }
}

// MARK: - Chevrons and badges

struct PolysciasChevron: View {
    var color: Color = PolysciasTheme.chevron
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(color)
            .accessibilityHidden(true)
    }
}

struct PolysciasProBadge: View {
    let label: String
    var body: some View {
        // The engine's badge text already carries its lock glyph (e.g. "🔒 Pro"), rendered as-is.
        Text(label)
            .font(.system(size: 11, weight: .bold))
            .foregroundColor(PolysciasTheme.strong)
            .lineLimit(1)
            .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color(red: 247 / 255, green: 245 / 255, blue: 238 / 255))
        .overlay(Capsule().stroke(Color(red: 214 / 255, green: 208 / 255, blue: 190 / 255), lineWidth: 1))
        .clipShape(Capsule())
    }
}

// MARK: - Discipline icon (native drawing of assets/icons/games/*.svg)
//
// The bundled SVGs set `font-weight="800"`; the asset-catalog SVG renderer ignores it and draws
// thin numerals, while the shipped Web screens draw them heavy. Non-Home screens therefore draw the
// same geometry natively (viewBox 100: ring r=43 / stroke 5, dashes, text baseline and size from the
// SVG). Home also uses this drawing so its numerals match the other dedicated SwiftUI screens.
struct PolysciasDisciplineIcon: View {
    let discipline: String
    var size: CGFloat

    private struct Spec {
        let ring: String
        let dashes: (CGFloat, CGFloat, CGFloat)?   // (left start, right start, length)
        let text: String
        let fontSize: CGFloat
        let baseline: CGFloat
        let jpa: Bool
    }

    private var spec: Spec {
        switch discipline {
        case "8ball": return Spec(ring: "#111111", dashes: nil, text: "8", fontSize: 44, baseline: 64, jpa: false)
        case "9ball": return Spec(ring: "#F4B400", dashes: (17, 70, 13), text: "9", fontSize: 44, baseline: 64, jpa: false)
        case "10ball": return Spec(ring: "#0057B8", dashes: (13, 75, 12), text: "10", fontSize: 35, baseline: 62, jpa: false)
        case "jpa9": return Spec(ring: "#F4B400", dashes: (17, 70, 13), text: "9", fontSize: 44, baseline: 64, jpa: true)
        case "straightPool": return Spec(ring: "#0A7D2C", dashes: nil, text: "14-1", fontSize: 30, baseline: 60, jpa: false)
        case "threeCushion": return Spec(ring: "#6F6F6F", dashes: nil, text: "3C", fontSize: 34, baseline: 62, jpa: false)
        default: return Spec(ring: "#9A3F0A", dashes: nil, text: "R", fontSize: 44, baseline: 64, jpa: false)
        }
    }

    var body: some View {
        let s = spec
        let unit = size / 100
        ZStack(alignment: .topLeading) {
            Circle()
                .fill(Color.white)
                .overlay(Circle().stroke(Color(hex: s.ring), lineWidth: 5 * unit))
                .frame(width: 86 * unit, height: 86 * unit)
                .position(x: 50 * unit, y: 50 * unit)
            if let dashes = s.dashes {
                Rectangle().fill(Color(hex: s.ring))
                    .frame(width: dashes.2 * unit, height: 6 * unit)
                    .position(x: (dashes.0 + dashes.2 / 2) * unit, y: 50 * unit)
                Rectangle().fill(Color(hex: s.ring))
                    .frame(width: dashes.2 * unit, height: 6 * unit)
                    .position(x: (dashes.1 + dashes.2 / 2) * unit, y: 50 * unit)
            }
            glyph(s.text, fontSize: s.fontSize, baseline: s.baseline, unit: unit)
            if s.jpa {
                RoundedRectangle(cornerRadius: 2 * unit)
                    .fill(Color.white)
                    .frame(width: 64 * unit, height: 31 * unit)
                    .position(x: 50 * unit, y: 16.5 * unit)
                glyph("JPA", fontSize: 29, baseline: 30, unit: unit)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    /// Places `text` so that its baseline sits at `baseline` (SVG units), horizontally centred.
    private func glyph(_ text: String, fontSize: CGFloat, baseline: CGFloat, unit: CGFloat) -> some View {
        let points = fontSize * unit
        let font = UIFont.systemFont(ofSize: points, weight: .heavy)
        // Centre of the text frame relative to the baseline (frame height = lineHeight, baseline at ascender).
        let frameCenterFromBaseline = font.lineHeight / 2 - font.ascender
        return Text(text)
            .font(.system(size: points, weight: .heavy))
            .foregroundColor(Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255))
            .fixedSize()
            .position(x: 50 * unit, y: baseline * unit + frameCenterFromBaseline)
    }
}
