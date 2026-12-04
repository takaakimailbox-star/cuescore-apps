import SwiftUI

// Polyscias full-native Gate3 G3C (2026-11-26): the CueScore Pro screen (monetization-v1.js overlay + monetization-v1.css): white 58 pt header with
// a 44 pt back, logo mark 52 pt, title 27 pt, lead, five value rows (39 pt, green check), price (product state), "Pro active", one-time note,
// 44 pt black purchase (hidden for Pro, disabled until the product is ready or while busy, spinner when busy), 44 pt restore, status line
// (source text on open, progress / success / error messages). The same product ID and outcomes as Build99 (PolysciasEntitlement).

struct PolysciasLogoMark: Shape {
    // CueScore_LogoMark_Black.svg (viewBox 100): M76.8 25.5 A36 36 0 1 0 77.5 73.7 L66.7 63.3 A21 21 0 1 1 66.2 36.1 Z + circle r 10.5.
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 100
        func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.minX + x * s, y: rect.minY + y * s) }
        func angle(_ x: Double, _ y: Double) -> Angle { .radians(atan2(y - 50, x - 50)) }
        var path = Path()
        path.move(to: p(76.8, 25.5))
        path.addArc(center: p(50, 50), radius: 36 * s, startAngle: angle(76.8, 25.5), endAngle: angle(77.5, 73.7), clockwise: true)
        path.addLine(to: p(66.7, 63.3))
        path.addArc(center: p(50, 50), radius: 21 * s, startAngle: angle(66.7, 63.3), endAngle: angle(66.2, 36.1), clockwise: false)
        path.closeSubpath()
        path.addEllipse(in: CGRect(x: rect.minX + 39.5 * s, y: rect.minY + 39.5 * s, width: 21 * s, height: 21 * s))
        return path
    }
}

struct PolysciasProScreenState: Equatable {
    enum Kind: Equatable { case plain, success, error }
    var source: String
    var status: String
    var kind: Kind = .plain
    var busy = false
}

struct PolysciasProView: View {
    @ObservedObject var entitlement: PolysciasEntitlement
    let state: PolysciasProScreenState
    let t: (String) -> String
    var onBack: () -> Void = {}
    var onBuy: () -> Void = {}
    var onRestore: () -> Void = {}
    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    private let green = Color(red: 34 / 255, green: 130 / 255, blue: 58 / 255)

    var body: some View {
        let pro = entitlement.isPro
        let priceText: String = {
            switch entitlement.productState {
            case .loading: return t("p3.df5559ee")
            case .ready(let price): return price
            case .unavailable: return t("p3.665739dc")
            }
        }()
        let canPurchase: Bool = { if case .ready = entitlement.productState { return !state.busy }; return false }()
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button(action: onBack) { Image(systemName: "chevron.left").font(.system(size: 22, weight: .light)).foregroundColor(ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(t("p3.60a1005b")).accessibilityIdentifier("polyscias.pro.back").frame(width: 52)
                Text("CueScore Pro").font(.system(size: 20, weight: .bold)).foregroundColor(ink).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
                Color.clear.frame(width: 52, height: 1)
            }
            .padding(.horizontal, 12).frame(minHeight: 58).background(Color.white)
            .overlay(Rectangle().fill(Color(red: 226 / 255, green: 225 / 255, blue: 221 / 255)).frame(height: 1), alignment: .bottom)
            ScrollView {
                VStack(spacing: 0) {
                    PolysciasLogoMark().fill(Color(red: 17 / 255, green: 17 / 255, blue: 17 / 255)).frame(width: 52, height: 52).padding(.bottom, 7).accessibilityHidden(true)
                    Text("CueScore Pro").font(.system(size: 27, weight: .bold)).kerning(-0.95).foregroundColor(ink)
                    Text(t("p3.28ada19f") + "\n" + t("p3.e5acda29")).font(.system(size: 15, weight: .semibold)).foregroundColor(Color(red: 73 / 255, green: 73 / 255, blue: 69 / 255))
                        .multilineTextAlignment(.center).lineSpacing(5).padding(.top, 7)
                    VStack(spacing: 0) {
                        ForEach(Array(["p3.b4f9d08d", "p3.d134cd45", "p3.432cc265", "p3.3980bb67", "p3.e29ccd47"].enumerated()), id: \.offset) { index, key in
                            HStack(spacing: 7) {
                                Text("✓").font(.system(size: 13, weight: .black)).foregroundColor(green).frame(width: 23)
                                Text(t(key)).font(.system(size: 13, weight: .semibold)).foregroundColor(ink).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(minHeight: 39)
                            .overlay(index == 0 ? nil : Rectangle().fill(Color(red: 236 / 255, green: 235 / 255, blue: 231 / 255)).frame(height: 1), alignment: .top)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.vertical, 2).padding(.horizontal, 15)
                    .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color(red: 222 / 255, green: 221 / 255, blue: 217 / 255), lineWidth: 1))
                    .padding(.top, 13).padding(.bottom, 10)
                    Text(priceText).font(.system(size: 20, weight: .heavy)).foregroundColor(ink).frame(minHeight: 22).padding(.vertical, 2).accessibilityIdentifier("polyscias.pro.price")
                    if pro { Text(t("p3.410ed456")).font(.system(size: 14, weight: .heavy)).foregroundColor(green).padding(.top, 4).padding(.bottom, 7) }
                    Text(t("p3.41e979ca")).font(.system(size: 12)).foregroundColor(Color(red: 102 / 255, green: 102 / 255, blue: 98 / 255)).multilineTextAlignment(.center).padding(.top, 2).padding(.bottom, 9)
                    if !pro {
                        Button(action: onBuy) {
                            HStack(spacing: 8) {
                                if state.busy { ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .white)).scaleEffect(0.7) }
                                Text(t("p3.80ed095f")).font(.system(size: 15, weight: .bold)).foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(canPurchase ? ink : Color(red: 170 / 255, green: 170 / 255, blue: 170 / 255))
                            .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(!canPurchase)
                        .accessibilityIdentifier("polyscias.pro.buy")
                    }
                    Button(action: onRestore) {
                        Text(t("p3.9f62acda")).font(.system(size: 15, weight: .bold)).foregroundColor(ink).frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Color(red: 207 / 255, green: 207 / 255, blue: 202 / 255), lineWidth: 1))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(state.busy).padding(.top, 7)
                    .accessibilityIdentifier("polyscias.pro.restore")
                    Text(state.status).font(.system(size: 11, weight: state.kind == .success ? .heavy : .regular))
                        .foregroundColor(state.kind == .error ? Color(red: 165 / 255, green: 43 / 255, blue: 37 / 255) : state.kind == .success ? green : Color(red: 102 / 255, green: 102 / 255, blue: 98 / 255))
                        .multilineTextAlignment(.center).lineSpacing(2).frame(maxWidth: .infinity, minHeight: 28).padding(.top, 6).padding(.horizontal, 4)
                        .accessibilityIdentifier("polyscias.pro.status")
                }
                .padding(.top, 14).padding(.horizontal, 20).padding(.bottom, 10)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
        }
        .background(Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255).ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityLabel("CueScore Pro")
        .accessibilityIdentifier("polyscias.pro")
    }
}
