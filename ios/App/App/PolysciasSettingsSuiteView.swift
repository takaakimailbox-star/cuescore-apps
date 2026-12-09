import SwiftUI
import UniformTypeIdentifiers

// Polyscias full-native Gate3 G3C (2026-11-26): the Settings suite views of the public Build99 (index.html Settings Suite v2.0 27049-27344 +
// settings-suite CSS; accent = foundation ink): Backup (export + share sheet), Restore (file picker, summary, merge / replace, start), Delete data
// (three confirmed actions), Language (auto / ja / en / zh-Hans with the guard), About (logo + version), Terms / Privacy / Support (the official
// Markdown documents rendered natively, official-document.js rules).

private let suiteInk = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
private let suiteLine = Color(red: 222 / 255, green: 221 / 255, blue: 217 / 255)
private let suiteMuted = Color(red: 119 / 255, green: 119 / 255, blue: 115 / 255)

struct PolysciasSettingsSuiteView: View {
    @ObservedObject var flow: PolysciasNativeFlowModel
    let target: String
    @State private var picking = false
    @State private var languageChoice = "auto"

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    content
                }
                .padding(.top, 15).padding(.horizontal, 10).padding(.bottom, 28)
                .frame(maxWidth: 620).frame(maxWidth: .infinity)
            }
            PolysciasTabBar(labels: flow.homeModel.snapshot.labels, selected: "settings", onTab: { flow.closeSettingsTarget(); flow.tab($0) })
        }
        .background(Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255).ignoresSafeArea())
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json], allowsMultipleSelection: false) { result in
            if case .success(let urls) = result, let url = urls.first { flow.restorePicked(url) }
        }
        .sheet(isPresented: Binding(get: { flow.shareURL != nil }, set: { if !$0 { flow.shareURL = nil } })) {
            if let url = flow.shareURL { PolysciasShareSheet(items: [url], subject: flow.t("p3.be9b322f")) }
        }
        .onAppear { languageChoice = flow.languagePreference }
        .accessibilityIdentifier("polyscias.settings.suite.\(target)")
    }

    private var title: String {
        switch target {
        case "export": return flow.t("p3.1659ebb8")
        case "restore": return flow.t("p3.c47168d6")
        case "delete": return flow.t("p3.3050c748")
        default: return flow.t("settings.language.title")
        }
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button { flow.closeSettingsTarget() } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .bold)).foregroundColor(suiteInk).frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
            }
            .accessibilityLabel(flow.t("settings.suite.backToSettings")).accessibilityIdentifier("polyscias.suite.back")
            .frame(minWidth: 70, alignment: .leading)
            Text(title).font(.system(size: 22, weight: .bold)).foregroundColor(suiteInk).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Color.clear.frame(minWidth: 70, maxHeight: 1)
        }
        .frame(minHeight: 52).padding(.bottom, 18)
    }

    @ViewBuilder private var content: some View {
        switch target {
        case "export": exportView
        case "restore": restoreView
        case "delete": deleteView
        default: languageView
        }
    }

    private func intro(_ text: String) -> some View {
        Text(text).font(.system(size: 14)).foregroundColor(Color(red: 41 / 255, green: 41 / 255, blue: 39 / 255)).lineSpacing(5).padding(.horizontal, 10).padding(.bottom, 20)
    }
    private func card<C: View>(warning: Bool = false, @ViewBuilder _ inside: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 0) { inside() }
            .padding(17).frame(maxWidth: .infinity, alignment: .leading)
            .background(warning ? Color(red: 1, green: 250 / 255, blue: 250 / 255) : Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(warning ? Color(red: 239 / 255, green: 207 / 255, blue: 207 / 255) : suiteLine, lineWidth: 1))
            .padding(.bottom, 14)
    }
    private func iconTitle(_ symbol: String, _ title: String, _ body: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).font(.system(size: 24)).foregroundColor(suiteInk).frame(width: 56, height: 56).background(Color(red: 241 / 255, green: 241 / 255, blue: 239 / 255)).clipShape(Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 18, weight: .bold)).foregroundColor(suiteInk)
                Text(body).font(.system(size: 13)).foregroundColor(Color(red: 68 / 255, green: 68 / 255, blue: 64 / 255)).lineSpacing(3)
            }
        }
        .padding(.bottom, 13)
    }
    private func primary(_ title: String, symbol: String? = nil, id: String, disabled: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) { if let symbol { Image(systemName: symbol) }; Text(title) }
                .font(.system(size: 15, weight: .bold)).foregroundColor(.white).frame(maxWidth: .infinity, minHeight: 48)
                .background(suiteInk).clipShape(RoundedRectangle(cornerRadius: 10)).opacity(disabled ? 0.45 : 1).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(disabled).accessibilityIdentifier(id)
    }
    private func danger(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .bold)).foregroundColor(Color(red: 201 / 255, green: 42 / 255, blue: 42 / 255)).frame(maxWidth: .infinity, minHeight: 48)
                .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color(red: 201 / 255, green: 42 / 255, blue: 42 / 255), lineWidth: 1)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
    private func note(_ text: String) -> some View { Text(text).font(.system(size: 11)).foregroundColor(suiteMuted).padding(.top, 10) }
    private func row(_ label: String, _ value: String) -> some View {
        HStack { Text(label).font(.system(size: 13)).foregroundColor(suiteInk); Spacer(); Text(value).font(.system(size: 13, weight: .bold)).foregroundColor(suiteInk) }.padding(.vertical, 6)
    }

    private var exportView: some View {
        let counts = flow.exportCounts()
        return VStack(alignment: .leading, spacing: 0) {
            intro(flow.t("p3.86331ecd") + "\n" + flow.t("p3.ab5745e2"))
            card {
                iconTitle("doc.text", flow.t("p3.4562ebea"), flow.t("p3.23437994"))
                primary(flow.t("p3.366605a5", ["upload": ""]), symbol: "square.and.arrow.up", id: "polyscias.suite.export") { flow.settingsExport() }
                Text(flow.t("p3.12ae7237")).font(.system(size: 16, weight: .bold)).foregroundColor(suiteInk).padding(.top, 14).padding(.bottom, 6)
                row(flow.t("p3.ab1545d7"), counts.players)
                row(flow.t("p3.aa1fa7ae"), counts.records)
                note(flow.t("p3.7e89921d"))
            }
            card {
                Text(flow.t("p3.e2434a72")).font(.system(size: 16, weight: .bold)).foregroundColor(suiteInk).padding(.bottom, 8)
                ForEach(["p3.9abedc34", "p3.ac748865"], id: \.self) { Text("• " + flow.t($0)).font(.system(size: 11)).foregroundColor(Color(red: 85 / 255, green: 85 / 255, blue: 85 / 255)).lineSpacing(3) }
            }
        }
    }

    private var restoreView: some View {
        VStack(alignment: .leading, spacing: 0) {
            intro(flow.t("p3.831c53b7"))
            card {
                iconTitle("folder", flow.t("p3.e9e723b1"), flow.t("p3.52b441eb"))
                primary(flow.t("p3.8bff5e08", ["folder": ""]), symbol: "folder", id: "polyscias.suite.selectBackup") { picking = true }
            }
            if let selection = flow.restoreSelection {
                card {
                    Text(flow.t("p3.ef75fc8a")).font(.system(size: 16, weight: .bold)).foregroundColor(suiteInk).padding(.bottom, 12)
                    ForEach(Array(selection.rows.enumerated()), id: \.offset) { _, r in row(r.0, r.1) }
                }
                card {
                    Text(flow.t("p3.d2559142")).font(.system(size: 16, weight: .bold)).foregroundColor(suiteInk).padding(.bottom, 4)
                    radio("merge", flow.t("p3.c96126ad"), flow.t("p3.fa759e17"), selected: flow.restoreMode == "merge") { flow.restoreMode = "merge" }
                    radio("replace", flow.t("p3.cb46402e"), flow.t("p3.4b8bd47e"), selected: flow.restoreMode == "replace") { flow.restoreMode = "replace" }
                    primary(flow.t("p3.9d3bd301"), id: "polyscias.suite.restoreStart") { flow.restoreStart() }
                    note(flow.t("p3.2ccf9e18"))
                }
            }
        }
    }

    private func radio(_ value: String, _ title: String, _ sub: String?, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle").foregroundColor(suiteInk).font(.system(size: 18))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .bold)).foregroundColor(suiteInk)
                    if let sub { Text(sub).font(.system(size: 11)).foregroundColor(suiteMuted).lineSpacing(2) }
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 11).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("polyscias.suite.radio.\(value)")
    }

    private var deleteView: some View {
        VStack(alignment: .leading, spacing: 0) {
            intro(flow.t("p3.62843461"))
            ForEach([("p3.b728c0ea", "p3.7b860f19", "p3.3e3ac7ee", PolysciasBackup.DeleteKind.records), ("p3.fe24b10b", "p3.76a4dad6", "p3.4c8d72ea", .players),
                     ("p3.b497435d", "p3.9d1ab1f8", "p3.c0cd73a6", .all)], id: \.2) { item in
                card(warning: true) {
                    Text(flow.t(item.0)).font(.system(size: 16, weight: .bold)).foregroundColor(Color(red: 199 / 255, green: 44 / 255, blue: 44 / 255)).padding(.bottom, 6)
                    Text(flow.t(item.1)).font(.system(size: 13)).foregroundColor(Color(red: 68 / 255, green: 68 / 255, blue: 64 / 255)).lineSpacing(3).padding(.bottom, 12)
                    danger(flow.t(item.2), id: "polyscias.suite.delete.\(item.3.rawValue)") { flow.settingsDelete(item.3) }
                }
            }
            note(flow.t("p3.7566a4d6")).padding(.horizontal, 10)
        }
    }

    private var languageView: some View {
        let verdict = PolysciasLanguage.evaluate(flow.languageGuardState)
        let allowed = verdict == .allowed
        return VStack(alignment: .leading, spacing: 0) {
            intro(flow.t("settings.language.intro"))
            card {
                radio("auto", flow.t("settings.language.option.auto"), flow.t("settings.language.option.auto.sub"), selected: languageChoice == "auto") { if allowed { languageChoice = "auto" } }
                ForEach(PolysciasLanguage.supported, id: \.self) { code in
                    radio(code, PolysciasLanguage.names[code] ?? code, nil, selected: languageChoice == code) { if allowed { languageChoice = code } }
                }
                primary(flow.t("settings.language.apply"), id: "polyscias.suite.languageApply", disabled: !allowed) { flow.languageApply(languageChoice) }
                note(allowed ? flow.languageStatus : (PolysciasLanguage.messageKey(verdict).map { flow.t($0) } ?? "")).accessibilityIdentifier("polyscias.suite.languageStatus")
            }
            .opacity(allowed ? 1 : 0.9)
        }
    }
}

struct PolysciasShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    let subject: String
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: items, applicationActivities: nil)
        controller.setValue(subject, forKey: "subject")
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// About Polyscias (the public about dialog: logo, "Version 1.4", close p3.3da5c185).
struct PolysciasAboutView: View {
    let closeLabel: String
    let onClose: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea().onTapGesture(perform: onClose)
            VStack(spacing: 14) {
                HStack(spacing: 8) {
                    Image("PolysciasAppMark").resizable().scaledToFit().frame(width: 34, height: 34)
                    Text("Polyscias").font(.system(size: 26, weight: .heavy)).foregroundColor(suiteInk)
                }
                .accessibilityElement(children: .ignore).accessibilityLabel("Polyscias")
                Text("Version \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? PolysciasBackup.appVersion)").font(.system(size: 14)).foregroundColor(suiteMuted)
                Button(action: onClose) { Text(closeLabel).font(.system(size: 15, weight: .bold)).foregroundColor(.white).frame(maxWidth: .infinity, minHeight: 44).background(suiteInk).clipShape(RoundedRectangle(cornerRadius: 10)) }
                    .buttonStyle(.plain).accessibilityIdentifier("polyscias.about.close")
            }
            .padding(22).frame(maxWidth: 300).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .accessibilityAddTraits(.isModal)
        }
        .accessibilityIdentifier("polyscias.about")
    }
}

/// Terms of Use / Privacy Policy / Support: the bundled official Markdown, rendered with the official-document.js rules.
/// Gate4 Review04: laid out like the public pages at phone width (official-pages.css, the max-width 620 px rules) and, for the non-Japanese note,
/// the index.html legal overlay CSS (.cue-legal-note-v1). The document text and the parser are unchanged.
struct PolysciasLegalView: View {
    @State var page: String   // "terms" | "privacy" | "support"
    let note: String?
    let onClose: () -> Void
    static let files = ["terms": "CueScore_Terms_of_Use_v1.0_Official", "privacy": "CueScore_Privacy_Policy_v1.0_Official", "support": "CueScore_Support_v1.0_Official"]

    // official-pages.css colours (--ink is suiteInk).
    private static let cssMuted = Color(red: 104 / 255, green: 104 / 255, blue: 104 / 255)     // --muted #686868
    private static let cssLine = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)      // --line #dededb
    private static let cssGround = Color(red: 247 / 255, green: 247 / 255, blue: 244 / 255)    // --ground #f7f7f4
    private static let linkBlue = Color(red: 23 / 255, green: 94 / 255, blue: 155 / 255)       // .official-document-v2 a #175e9b
    private static let codeFill = Color(red: 240 / 255, green: 240 / 255, blue: 237 / 255)     // .official-document-v2 code #f0f0ed
    private static let noteFill = Color(red: 244 / 255, green: 244 / 255, blue: 242 / 255)     // .cue-legal-note-v1 #f4f4f2
    private static let noteInk = Color(red: 85 / 255, green: 85 / 255, blue: 83 / 255)         // .cue-legal-note-v1 #555553
    private static let topID = "polyscias.legal.top"

    private var blocks: [PolysciasOfficialDocument.Block]? {
        guard let name = Self.files[page], let url = Bundle.main.url(forResource: name, withExtension: "md", subdirectory: "public/docs/official/app-store-v1.0/public"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return PolysciasOfficialDocument.parse(text)
    }

    var body: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if let note { noteBanner(note) }
                // The public header pads its top by env(safe-area-inset-top). Under the note it still does (the page is an iframe below the note):
                // the old public 375 pt image has the back row centred at 93 pt = 49.2 pt note + 20 pt + 24 pt.
                header(top: note == nil ? 0 : geo.safeAreaInsets.top)
                document(blocks)
            }
            .background(Self.cssGround.ignoresSafeArea())
            .accessibilityIdentifier("polyscias.legal.\(page)")
        }
    }

    /// .cue-legal-note-v1: padding safe-area + 6 px / 14 px / 6 px, 12 px text at line-height 1.35, centred, 1 px bottom border.
    private func noteBanner(_ text: String) -> some View {
        cssText(Text(text), size: 12, lineHeight: 1.35, color: Self.noteInk)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 1)
            .background(Self.noteFill.ignoresSafeArea(edges: .top))
            .overlay(Rectangle().fill(Self.cssLine).frame(height: 1), alignment: .bottom)
    }

    /// .site-header at 620 px or less: two rows, 12 px sides, 10 px bottom padding, white, 1 px bottom border.
    /// Row 1 (48 px): back (min 48 × 48, padding 0 10 0 6, 24 px chevron, 2 px gap, 16 px weight 650) and the brand (22 px weight 800, one line).
    /// Row 2, 6 px below: Privacy / Terms / Support right-aligned, 14 px weight 650, 12 px apart, muted; the current page is ink, underlined 5 px below the baseline.
    /// Each link keeps a real 44 × 44 frame centred on its words (the words' line box is 23.1 px), so its frame starts 43.1 pt down and ends at the
    /// header's 87.1 pt content height (48 + 6 + 23.1 + 10) instead of making the header taller. Only Terms (about 41 pt) is padded to 44, so the links
    /// sit 10.5 pt apart to keep about 12 pt between the words.
    private func header(top: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 10) {
                Button(action: onClose) {
                    HStack(spacing: 2) {
                        Path { p in p.move(to: CGPoint(x: 15, y: 4)); p.addLine(to: CGPoint(x: 7, y: 12)); p.addLine(to: CGPoint(x: 15, y: 20)) }
                            .stroke(style: StrokeStyle(lineWidth: 2.25, lineCap: .round, lineJoin: .round))
                            .frame(width: 24, height: 24)
                        Text("戻る").font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(suiteInk)
                    .padding(.leading, 6).padding(.trailing, 10)
                    .frame(minWidth: 48, minHeight: 48).contentShape(Rectangle())
                }
                .accessibilityLabel("Polysciasへ戻る").accessibilityIdentifier("polyscias.legal.back")
                Text("Polyscias").font(.system(size: 22, weight: .heavy)).foregroundColor(suiteInk).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(height: 48)
            HStack(spacing: 10.5) {
                Spacer(minLength: 0)
                ForEach([("privacy", "Privacy"), ("terms", "Terms"), ("support", "Support")], id: \.0) { item in
                    Button { page = item.0 } label: {
                        Text(item.1).font(.system(size: 14, weight: .semibold)).lineLimit(1).fixedSize()
                            .overlay(alignment: .bottom) { if page == item.0 { Rectangle().frame(height: 1).offset(y: 2.6) } }
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .foregroundColor(page == item.0 ? suiteInk : Self.cssMuted)
                    .accessibilityAddTraits(page == item.0 ? [.isSelected] : [])
                }
            }
            .padding(.top, 43.1)
        }
        .padding(.horizontal, 12).padding(.top, top).padding(.bottom, 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.ignoresSafeArea(edges: .top))
        .overlay(Rectangle().fill(Self.cssLine).frame(height: 1), alignment: .bottom)
    }

    /// .legal-scroll-v2 > .document + .footer: a white card 12 px from each side, 16 px below the header and 48 px above the footer, 1 px border,
    /// radius 18, padding 24 px / 20 px, shadow 0 12 px 40 px rgba(0, 0, 0, 0.05); the footer is centred muted 16 px text, 40 px from the bottom.
    private func document(_ blocks: [PolysciasOfficialDocument.Block]?) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 0).id(Self.topID)
                    VStack(alignment: .leading, spacing: 0) {
                        if let blocks {
                            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                                blockView(block).padding(.top, index == 0 ? Self.margins(block).top : max(Self.margins(blocks[index - 1]).bottom, Self.margins(block).top))
                            }
                        } else {
                            cssText(Text("公式文書を読み込めませんでした。しばらくしてから再度お試しください。"), size: 16, lineHeight: 1.65)
                        }
                    }
                    // 1 pt border + 24 / 20 px padding; the last block's bottom margin stays inside the card, as in CSS.
                    .padding(.horizontal, 21).padding(.top, 25).padding(.bottom, 25 + (blocks?.last.map { Self.margins($0).bottom } ?? 16))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 18).fill(Color.white).shadow(color: Color.black.opacity(0.05), radius: 20, x: 0, y: 12))
                    .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Self.cssLine, lineWidth: 1))
                    .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 48)
                    cssText(Text("© 2026 Polyscias."), size: 16, lineHeight: 1.65, color: Self.cssMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.bottom, 40)
                }
            }
            .id(page)   // a page change starts at the top, like loading the public page
            .environment(\.openURL, OpenURLAction { openLink($0, proxy) })
        }
    }

    /// The official pages the Markdown links to (the public site's support.html / privacy.html / terms.html) show these same bundled documents
    /// (docs/official/app-store-v1.0/public is byte-identical to the bundled copy), so they open here. Exact host and path only.
    static func internalPage(for url: URL) -> String? {
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "takaakimailbox-star.github.io", url.port == nil, url.user == nil, url.query == nil else { return nil }
        return ["/cuescore-apps/support.html": "support", "/cuescore-apps/privacy.html": "privacy", "/cuescore-apps/terms.html": "terms"][url.path]
    }

    /// The Markdown links keep their URL (official-document.js keeps href). An official page opens here (the same page scrolls to the top);
    /// any other http / https / mailto link goes to the system's ordinary openURL; anything else is dropped.
    private func openLink(_ url: URL, _ proxy: ScrollViewProxy) -> OpenURLAction.Result {
        if let target = Self.internalPage(for: url) {
            if target == page { proxy.scrollTo(Self.topID, anchor: .top) } else { page = target }
            return .handled
        }
        guard let scheme = url.scheme?.lowercased(), ["http", "https", "mailto"].contains(scheme) else { return .discarded }
        return .systemAction
    }

    /// .official-document-v2 vertical margins (top, bottom) in px; adjacent margins collapse to the larger one, as in CSS.
    /// h4–h6 are not used by the official documents; they get the browser default 1.33 em.
    private static func margins(_ block: PolysciasOfficialDocument.Block) -> (top: CGFloat, bottom: CGFloat) {
        switch block {
        case .heading(let level, _): return level == 1 ? (0, 24) : level == 2 ? (36, 12) : level == 3 ? (26, 8) : (21.28, 21.28)
        case .rule: return (32, 32)
        case .list: return (0, 20)
        case .paragraph: return (0, 16)
        }
    }
    /// h1 32 px / 1.2, h2 22 px / 1.35, h3 19 px / 1.45 (clamp() minimums at 620 px or less); h4–h6 16 px / 1.65.
    private static func headingSize(_ level: Int) -> CGFloat { level == 1 ? 32 : level == 2 ? 22 : level == 3 ? 19 : 16 }
    private static func headingLineHeight(_ level: Int) -> CGFloat { level == 1 ? 1.2 : level == 2 ? 1.35 : level == 3 ? 1.45 : 1.65 }

    /// CSS line boxes: SwiftUI's lineSpacing only goes between lines, so half of the extra leading also goes above and below the block.
    private func cssText(_ text: Text, size: CGFloat, weight: Font.Weight = .regular, lineHeight: CGFloat, color: Color = suiteInk) -> some View {
        let leading = max(0, size * lineHeight - UIFont.systemFont(ofSize: size).lineHeight)
        return text.font(.system(size: size, weight: weight)).foregroundColor(color).tint(Self.linkBlue).lineSpacing(leading)
            .padding(.vertical, leading / 2).fixedSize(horizontal: false, vertical: true)
    }

    /// appendInlineMarkdown: text, **strong** (bold), `code` (0.92 em monospaced on #f0f0ed) and [label](url) as a real link (#175e9b, underlined).
    private func text(_ inline: [PolysciasOfficialDocument.Inline], size: CGFloat) -> Text {
        var out = AttributedString()
        for item in inline {
            switch item {
            case .text(let s): out.append(AttributedString(s))
            case .strong(let s):
                var run = AttributedString(s)
                run.inlinePresentationIntent = .stronglyEmphasized
                out.append(run)
            case .code(let s):
                var run = AttributedString(s)
                run.font = Font.system(size: size * 0.92, design: .monospaced)
                run.backgroundColor = Self.codeFill
                out.append(run)
            case .link(let label, let url):
                var run = AttributedString(label)
                run.link = URL(string: url)   // the parser already limits it to http / https / mailto (safeURL)
                run.foregroundColor = Self.linkBlue
                run.underlineStyle = Text.LineStyle.single
                out.append(run)
            }
        }
        return Text(out)
    }

    @ViewBuilder private func blockView(_ block: PolysciasOfficialDocument.Block) -> some View {
        switch block {
        case .heading(let level, let inline):
            cssText(text(inline, size: Self.headingSize(level)), size: Self.headingSize(level), weight: .bold, lineHeight: Self.headingLineHeight(level))
                .accessibilityAddTraits(.isHeader)
        case .rule: Rectangle().fill(Self.cssLine).frame(height: 1).frame(maxWidth: .infinity)
        case .list(let items):
            // ul: 1.4 em (22.4 px) indent, disc markers (about 5 px, centred on the first line), 5 px between items.
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 0) {
                        Circle().fill(suiteInk).frame(width: 5, height: 5).padding(.leading, 5.5).frame(width: 22.4, height: 26.4, alignment: .leading)
                        cssText(text(item, size: 16), size: 16, lineHeight: 1.65)
                    }
                }
            }
        case .paragraph(let inline): cssText(text(inline, size: 16), size: 16, lineHeight: 1.65)
        }
    }
}
