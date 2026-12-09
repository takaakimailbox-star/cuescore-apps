import PhotosUI
import StoreKit
import SwiftUI

// Polyscias full-native Gate3 G3A (2026-11-26): the Players / History / Settings tabs and the player editor, driven by the native store.
// Payloads keep the shape the existing SwiftUI screens read (the Gate1 bridge built them from the Web page); values come from
// PolysciasPlayerLibrary / PolysciasMatchRecord / PolysciasRecordSummaries and the shipped catalogs.
// Public sources: playersPayload / historyPayload / settingsPayload of the Gate1 bridge, renderPlayerLibrary, openPlayerEditor 11567,
// savePlayerEditor 11626, showPlayerEditorConfirmationV2 11878, deletePlayerByIdV1 11734 + showPlayerDeleteConfirmationV1 11689,
// ensurePlayerAvatarChooserV5 / compressPlayerPhotoV5 11928-11998, monetization-v1.js (planViewState, Pro badges on Backup / Restore).
// G3A does not yet connect: player detail (open), match detail (history open), Match Sharing receive, paywall / purchase / restore,
// Backup / Restore / delete-all data, language switch, About / terms / privacy pages (G3B / G3C).

/// `showPlayerDeleteNoticeV1(kind, title, message)`: top card, ✓ (#248A3D) or ! (#B25000), × 44 pt; success closes after 1.2 s.
struct PolysciasDeleteNotice: Equatable { var blocked: Bool; var title: String; var message: String }

struct PolysciasDeleteNoticeView: View {
    let notice: PolysciasDeleteNotice
    let closeLabel: String
    let onClose: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(notice.blocked ? "!" : "✓").font(.system(size: 14, weight: .black))
                .foregroundColor(notice.blocked ? Color(red: 178 / 255, green: 80 / 255, blue: 0) : Color(red: 36 / 255, green: 138 / 255, blue: 61 / 255))
                .frame(width: 24, height: 24).overlay(Circle().stroke(notice.blocked ? Color(red: 178 / 255, green: 80 / 255, blue: 0) : Color(red: 36 / 255, green: 138 / 255, blue: 61 / 255), lineWidth: 2))
                .padding(.top, 1).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(notice.title).font(.system(size: 16, weight: .heavy)).foregroundColor(Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255))
                Text(notice.message).font(.system(size: 13, weight: .semibold)).foregroundColor(Color(red: 99 / 255, green: 99 / 255, blue: 102 / 255))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onClose) { Text("×").font(.system(size: 22)).foregroundColor(Color(red: 99 / 255, green: 99 / 255, blue: 102 / 255)).frame(width: 44, height: 44) }
                .padding(.top, -9).accessibilityLabel(closeLabel)
        }
        .padding(.top, 13).padding(.bottom, 13).padding(.leading, 14).padding(.trailing, 8)
        .frame(maxWidth: 358, minHeight: 72, alignment: .topLeading)
        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255), lineWidth: 1))
        .shadow(color: .black.opacity(0.14), radius: 14, y: 10)
        .padding(.horizontal, 16).padding(.top, 14)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(notice.blocked ? [] : .updatesFrequently)
        .onAppear { if !notice.blocked { DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { onClose() } } }
    }
}

/// `showPlayerDeleteConfirmationV1(player)`: dimmed layer with a 320 pt card (20 pt title, 15 pt body, two 48 pt buttons, delete in red).
struct PolysciasPlayerDeleteConfirmView: View {
    let title: String, message: String, cancel: String, destructive: String
    let onCancel: () -> Void, onConfirm: () -> Void
    var body: some View {
        ZStack {
            Color.black.opacity(0.34).ignoresSafeArea().onTapGesture(perform: onCancel)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 20, weight: .heavy)).foregroundColor(Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255)).accessibilityAddTraits(.isHeader)
                Text(message).font(.system(size: 15)).foregroundColor(Color(red: 99 / 255, green: 99 / 255, blue: 102 / 255)).padding(.top, 12).padding(.bottom, 20)
                HStack(spacing: 10) {
                    Button(action: onCancel) { cardButton(cancel, color: Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255), border: Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255)) }
                        .accessibilityIdentifier("polyscias.delete.cancel")
                    Button(action: onConfirm) { cardButton(destructive, color: Color(red: 215 / 255, green: 0, blue: 21 / 255), border: Color(red: 215 / 255, green: 0, blue: 21 / 255)) }
                        .accessibilityIdentifier("polyscias.delete.confirm")
                }
            }
            .padding(.top, 22).padding(.horizontal, 20).padding(.bottom, 18)
            .frame(maxWidth: 320)
            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255), lineWidth: 1))
            .shadow(color: .black.opacity(0.22), radius: 27, y: 22)
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
        }
    }
    private func cardButton(_ text: String, color: Color, border: Color) -> some View {
        Text(text).font(.system(size: 16, weight: .bold)).foregroundColor(color).frame(maxWidth: .infinity, minHeight: 48)
            .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(border, lineWidth: 1))
    }
}

/// StoreKit 2 entitlement owner (G3C): the same product ID and outcomes as Build99 monetization-v1.js + CueScoreStoreKitPlugin.
/// refresh: verified current entitlement + product; status "ready" when the product loaded or Pro is verified (planViewState free / pro),
/// otherwise unknown (the plan action stays disabled). purchase: success only for a verified, unrevoked transaction of the product (finished);
/// cancelled / pending / failure as the public screen shows them. restore: AppStore.sync, then the verified entitlement (success / notFound),
/// a thrown sync = failure. Transaction.updates are finished and re-read. Local StoreKit testing uses the project's Polyscias.storekit only.
@MainActor
final class PolysciasEntitlement: ObservableObject {
    static let proProductID = "com.takaakimailboxstar.cuescoreapps.pro"
    enum Status: Equatable { case unknown, free, pro }
    enum ProductState: Equatable { case loading, ready(price: String), unavailable }
    enum PurchaseOutcome: Equatable { case success, cancelled, pending, failure }
    enum RestoreOutcome: Equatable { case success, notFound, failure }
    @Published private(set) var status: Status = .unknown
    @Published private(set) var productState: ProductState = .loading
    var isPro: Bool { status == .pro }
    private var product: Product?
    private var updates: Task<Void, Never>?
    private var serial = 0

    func startListening() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await update in Transaction.updates {
                if case .verified(let transaction) = update, transaction.productID == Self.proProductID { await transaction.finish() }
                await self?.refresh()
            }
        }
    }

    private func verifiedEntitlement() async -> Bool {
        var verified = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result, transaction.productID == Self.proProductID, transaction.revocationDate == nil { verified = true }
        }
        return verified
    }

    /// `refresh({freshProduct})`.
    func refresh(freshProduct: Bool = false) async {
        serial += 1
        let request = serial
        if freshProduct { product = nil; productState = .loading }
        let pro = await verifiedEntitlement()
        var loaded: Product?
        if let products = try? await Product.products(for: [Self.proProductID]) { loaded = products.first { $0.id == Self.proProductID } }
        guard request == serial else { return }
        if let loaded { product = loaded }
        productState = product.map { .ready(price: $0.displayPrice) } ?? .unavailable
        status = pro ? .pro : (product != nil ? .free : .unknown)
    }

    func purchase() async -> PurchaseOutcome {
        guard let product else { return .failure }
        do {
            switch try await product.purchase() {
            case .success(let result):
                guard case .verified(let transaction) = result, transaction.productID == Self.proProductID else { return .failure }
                await transaction.finish()
                guard transaction.revocationDate == nil else { return .failure }
                status = .pro
                return .success
            case .userCancelled: return .cancelled
            case .pending: return .pending
            @unknown default: return .failure
            }
        } catch { return .failure }
    }

    func restore() async -> RestoreOutcome {
        do { try await AppStore.sync() } catch { return .failure }
        let pro = await verifiedEntitlement()
        if pro { status = .pro; return .success }
        return .notFound
    }
}

extension PolysciasNativeFlowModel {
    typealias JV = PolysciasJSONValue

    // MARK: Data

    func libraryPlayers() -> [JV] { (try? PolysciasPlayerLibrary.read(session.store)) ?? [] }

    func playerModels(_ players: [JV]) -> [PolysciasPlayer] {
        players.compactMap { p in
            let avatarJSON = PolysciasPlayerLibrary.normalizeAvatar(p["avatar"])
            guard let data = try? JSONEncoder().encode(JV.object(["id": .string(PolysciasThreeCushion.jsString(p["id"] ?? .null)), "name": .string(PolysciasThreeCushion.jsString(p["name"] ?? .null)),
                                                               "isPrimary": p["isPrimary"] == .bool(true) ? .bool(true) : .null,
                                                               "memo": .string(PolysciasThreeCushion.jsStringOrEmpty(p["memo"])), "avatar": avatarJSON])) else { return nil }
            return try? JSONDecoder().decode(PolysciasPlayer.self, from: data)
        }
    }

    func recordSummaries(withDate: Bool) -> [PolysciasRecordSummary] {
        let raw = (try? session.store.value(forKey: PolysciasNativeMatchSession.historyKey)) ?? nil
        let records = (try? PolysciasMatchRecord.readHistory(raw)) ?? []
        return records.map { PolysciasRecordSummaries.summary($0, withDate: withDate, language: language) }
    }

    // MARK: Payloads

    func playersPayload() -> PolysciasPlayersPayload {
        let players = libraryPlayers()
        let labels = PolysciasPlayersPayload.Labels(
            title: t("player.title"), searchPlaceholder: t("player.search.management"), count: t("player.count", ["count": String(players.count)]),
            addAccessibility: t("player.add.aria"), primaryBadge: t("player.badge.primary"), emptyLine1: t("player.empty.line1"), emptyLine2: t("player.empty.line2"),
            emptyNoMatch: t("player.empty.noMatch"), rowInfoAccessibility: t("player.row.infoAria", ["name": "\u{1}"]), rowEditAccessibility: t("player.row.editAria", ["name": "\u{1}"]))
        return PolysciasPlayersPayload(isPro: entitlement.isPro, players: playerModels(players), records: recordSummaries(withDate: false), labels: labels)
    }

    func historyPayload() -> PolysciasHistoryPayload {
        let all = recordSummaries(withDate: true)
        let eligible = PolysciasRecordPolicy.eligibleRecords(all, isPro: entitlement.isPro)
        let filtered = PolysciasHistoryList.filtered(eligible, discipline: historyDiscipline)
        let hidden = entitlement.isPro ? 0 : max(0, all.count - eligible.count)   // CueScoreMatchSharingUiV1.hiddenPastCount
        let labels = PolysciasHistoryPayload.Labels(
            title: t("p3.3c64e363"), receive: t("p3.e6ee8921"), receiveAccessibility: t("p3.5b044f8c"), filterAccessibility: t("p3.58008e3c"), all: t("p3.c15ccc4d"),
            count: t("p3.d8d0de1a", ["length": String(filtered.count), "count": String(filtered.count)]), emptyLine1: t("p3.a86a66a4"), emptyLine2: t("p3.f5844caf"),
            emptyForFilter: t("p3.801b2484"), loadMoreTemplate: t("p3.28c2efa1", ["min": "\u{1}"]),
            hiddenPastTitle: hidden > 0 ? t("p3.190c8bee", ["hiddenPastCountV1": String(hidden), "count": String(hidden)]) : nil,
            hiddenPastBody: hidden > 0 ? t("p3.f4e7bca8") + "\n" + t("p3.cde99374") : nil, hiddenPastAction: hidden > 0 ? t("p3.8efce958") : nil,
            hiddenPastAccessibility: hidden > 0 ? t("p3.23ecc146", ["hiddenPastCountV1": String(hidden), "count": String(hidden)]) : nil)
        return PolysciasHistoryPayload(isPro: entitlement.isPro, selectedDiscipline: historyDiscipline, receiveVisible: !((try? session.store.isDemoMode()) ?? true), hiddenPastCount: hidden,
                                       players: playerModels(libraryPlayers()), records: all, labels: labels)
    }

    func settingsPayload() -> PolysciasSettingsPayload {
        let plan: PolysciasSettingsPayload.Plan
        switch entitlement.status {
        case .pro: plan = .init(sectionTitle: t("p3.8eec3c60"), accessibility: t("p3.6c5da7f9"), label: "Polyscias Pro ✓", status: "pro", actionLabel: t("p3.704b63dc"), actionEnabled: true)
        case .free: plan = .init(sectionTitle: t("p3.8eec3c60"), accessibility: t("p3.6c5da7f9"), label: "Polyscias Free", status: "free", actionLabel: t("p3.a6e5bbef"), actionEnabled: true)
        case .unknown: plan = .init(sectionTitle: t("p3.8eec3c60"), accessibility: t("p3.6c5da7f9"), label: t("p3.bae748a1"), status: "unknown", actionLabel: t("p3.4de0ba27"), actionEnabled: false)
        }
        let badge: String? = entitlement.isPro ? nil : "🔒 Pro"
        let rows: [PolysciasSettingsPayload.DataRow] = [
            .init(action: "export", title: t("settings.row.backup.title"), subtitle: t("settings.row.backup.sub"), proBadge: badge, disabled: false),
            .init(action: "restore", title: t("settings.row.restore.title"), subtitle: t("settings.row.restore.sub"), proBadge: badge, disabled: false),
            .init(action: "delete", title: t("settings.row.delete.title"), subtitle: t("settings.row.delete.sub"), proBadge: nil, disabled: false)
        ]
        let info: [PolysciasSettingsPayload.InfoRow] = [
            .init(kind: "language", title: t("settings.language.row.title")), .init(kind: "about", title: "About Polyscias"),
            .init(kind: "terms", title: t("settings.legal.terms")), .init(kind: "privacy", title: t("settings.legal.privacy"))
        ]
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        return PolysciasSettingsPayload(title: t("settings.title"), plan: plan, dataTitle: t("settings.section.data"), dataRows: rows,
                                        infoTitle: t("settings.section.appInfo"), infoRows: info, legalNote: language != "ja" ? t("p3.61b05c7d") : nil,
                                        copyright: "© \(year) Polyscias")
    }

    /// The in-progress match the player delete check looks at (live, or the saved one: deletePlayerByIdV1).
    var inProgressStateForDelete: [String: JV]? {
        if let s = session.snapshot, s["gameEnded"] != .bool(true), s["currentGameRecordSaved"] != .bool(true) { return s }
        return nil
    }
}

// MARK: - Player editor

@MainActor
final class PolysciasPlayerEditorModel: ObservableObject {
    typealias JV = PolysciasJSONValue
    let flow: PolysciasNativeFlowModel
    let editingId: String?
    @Published var name: String
    @Published var memo: String
    @Published var isPrimary: Bool
    @Published var avatar: JV
    @Published var confirming = false
    @Published var toast: PolysciasToastPayload?
    @Published var deleteConfirm = false
    @Published var notice: PolysciasDeleteNotice?
    @Published var chooserOpen = false

    init(flow: PolysciasNativeFlowModel, editingId: String?) {
        self.flow = flow; self.editingId = editingId
        let players = flow.libraryPlayers()
        let player = editingId.flatMap { id in players.first { $0["id"] == .string(id) } }
        name = String(String.UnicodeScalarView(PolysciasThreeCushion.jsStringOrEmpty(player?["name"]).unicodeScalars.prefix(PolysciasPlayerLibrary.nameMaxLength)))
        memo = PolysciasPlayerLibrary.sliceUTF16(PolysciasThreeCushion.jsStringOrEmpty(player?["memo"]), 100)
        isPrimary = player.map { $0["isPrimary"] == .bool(true) } ?? players.isEmpty      // openPlayerEditor: a first player is main by default
        avatar = PolysciasPlayerLibrary.normalizeAvatar(player?["avatar"])
    }

    var isEditing: Bool { editingId != nil }
    func t(_ key: String, _ params: [String: String] = [:]) -> String { flow.t(key, params) }

    /// `savePlayerEditor()`; a new player is shown for confirmation first (showPlayerEditorConfirmationV2).
    func save(confirmed: Bool = false) {
        // Codex G3 Review02: an unreadable library is not "empty" - nothing is written over it (the raw bytes stay) and the failure is shown.
        guard let players = try? PolysciasPlayerLibrary.read(flow.session.store) else { toast = .init(title: t("p3.90bcbaef"), message: flow.saveFailureText); return }
        switch PolysciasPlayerLibrary.check(rawName: name, memo: memo, avatar: avatar, isPrimary: isPrimary, players: players, editingId: editingId) {
        case .refused(let titleKey, let messageKey, let trimmed):
            if let trimmed { name = trimmed }
            toast = .init(title: t(titleKey), message: t(messageKey))
        case .ok(let draft):
            if !isEditing && !confirmed {
                // Codex Review06: the name field's keyboard must not stay over the confirmation layer.
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                confirming = true
                return
            }
            confirming = false
            let now = (Date().timeIntervalSince1970 * 1000).rounded(.down)
            let result = PolysciasPlayerLibrary.apply(draft, to: players, editingId: editingId, nowMillis: now, newId: { UUID().uuidString.lowercased() })
            do {
                try PolysciasPlayerLibrary.write(result.players, to: flow.session.store)
                flow.playersChanged()
                flow.closeEditor()
            } catch {
                toast = .init(title: t("p3.90bcbaef"), message: flow.saveFailureText)
            }
        }
    }

    var draftForConfirmation: PolysciasPlayerLibrary.Draft? {
        if case .ok(let draft) = PolysciasPlayerLibrary.check(rawName: name, memo: memo, avatar: avatar, isPrimary: isPrimary, players: flow.libraryPlayers(), editingId: editingId) { return draft }
        return nil
    }

    /// `deletePlayerByIdV1(id)`: refused for an in-progress participant, otherwise confirmed first.
    func requestDelete() {
        guard let id = editingId else { return }
        if let state = flow.inProgressStateForDelete,
           [1, 2].contains(where: { PolysciasThreeCushion.jsStringOrEmpty(state["selectedRegisteredPlayer"]?[String($0)]) == id }) {
            notice = .init(blocked: true, title: t("p3.f9cddea0"), message: t("p3.c45de2f4")); return
        }
        deleteConfirm = true
    }

    func confirmDelete() {
        guard let id = editingId else { return }
        let now = Date()
        do {
            switch try PolysciasPlayerLibrary.delete(id: id, store: flow.session.store, inProgressState: flow.inProgressStateForDelete,
                                                     nowMillis: (now.timeIntervalSince1970 * 1000).rounded(.down), nowISO: PolysciasClock.isoString(now)) {
            case .deleted:
                flow.playerDeleted(id)
                flow.closeEditor()
                flow.deleteNotice = .init(blocked: false, title: t("p3.54c30950"), message: t("p3.2d2f1589"))
            case .blockedInProgress: notice = .init(blocked: true, title: t("p3.f9cddea0"), message: t("p3.c45de2f4"))
            case .notFound: flow.closeEditor()
            }
        } catch {
            toast = .init(title: t("p3.f9cddea0"), message: flow.saveFailureText)
        }
    }

    /// `compressPlayerPhotoV5(file)`: centre square, 320 x 320 on #f2f2f0, JPEG 0.78, as a data URL.
    /// SCORE-PO-REVIEW-20261130-2358 item 7: the photo becomes the chooser's draft only (returned, not applied); the editor's avatar changes
    /// when 決定 is tapped. A cancelled pick (byteCount < 0) or a failure returns nil and leaves the draft and the avatar as they were.
    func photoDraft(_ image: UIImage?, byteCount: Int) -> JV? {
        if byteCount < 0 { return nil }
        guard let image else { toast = .init(title: t("p3.c36afc86"), message: t("p3.b00fc19a")); return nil }
        if byteCount > 15 * 1024 * 1024 { toast = .init(title: t("p3.c36afc86"), message: t("p3.1d1c11b6")); return nil }
        let side = min(image.size.width, image.size.height)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 320), format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true; return f }())
        let output = renderer.image { context in
            UIColor(red: 242 / 255, green: 242 / 255, blue: 240 / 255, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 320))
            let scale = 320 / side
            image.draw(in: CGRect(x: -(image.size.width - side) / 2 * scale, y: -(image.size.height - side) / 2 * scale,
                                  width: image.size.width * scale, height: image.size.height * scale))
        }
        guard let jpeg = output.jpegData(compressionQuality: 0.78) else { toast = .init(title: t("p3.c36afc86"), message: t("p3.3ec781d5")); return nil }
        return .object(["type": .string("photo"), "dataUrl": .string("data:image/jpeg;base64," + jpeg.base64EncodedString())])
    }
}

/// The public player editor dialog (`.player-editor-modal-v1`, index.html 27360-27470 + 8520-8545): full screen #f7f7f5; header 72 | title | 72,
/// >= 58 pt, #dededb line, "‹ 戻る" 15 pt bold, title 23 pt; centred 82 pt avatar with 15 pt label / 11 pt hint; 13 pt bold labels; name 42 pt
/// field (radius 10, #d8d8d4, placeholder p3.d29ade81, maxlength 20); memo 82 pt with the count bottom right; main player row with a 20 pt
/// checkbox; delete (edit only) red bordered 44 pt; footer of Cancel / Save (46 pt, radius 10) on white with a #ecece9 top line.
struct PolysciasPlayerEditorView: View {
    @ObservedObject var model: PolysciasPlayerEditorModel
    @State private var photoPicker = false
    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    private let fieldLine = Color(red: 216 / 255, green: 216 / 255, blue: 212 / 255)

    /// playerAvatarHtmlV2 alt: the preset's label, p3.663327e2 for a photo, p3.19246c63 for the default.
    private var avatarAlt: String {
        if model.avatar["type"] == .string("photo") { return model.t("p3.663327e2") }
        if case .string(let id)? = model.avatar["id"], model.avatar["type"] == .string("preset") {
            return PolysciasPlayerLibrary.presetLabel(id, language: model.flow.language) { model.t($0, $1) }
        }
        return model.t("p3.19246c63")
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Text(model.isEditing ? model.t("p3.eb76e466") : model.t("p3.35fbdeb5")).font(.system(size: 23, weight: .bold)).foregroundColor(ink)
                    .accessibilityAddTraits(.isHeader)
                HStack {
                    Button { model.flow.closeEditor() } label: {
                        Text(model.t("p3.a081a194")).font(.system(size: 15, weight: .bold)).foregroundColor(ink).frame(width: 64, height: 44, alignment: .leading)
                    }
                    .accessibilityLabel(model.t("p3.60a1005b")).accessibilityIdentifier("polyscias.editor.back")
                    Spacer()
                }
                .padding(.horizontal, 10)
            }
            .frame(minHeight: 58).padding(.top, 8).padding(.bottom, 4)
            .overlay(Rectangle().fill(Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)).frame(height: 1), alignment: .bottom)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button { model.chooserOpen = true } label: {
                        VStack(spacing: 3) {
                            PolysciasAvatarView(source: PolysciasPlayerLibrary.avatarSource(model.avatar), size: 82).accessibilityLabel(avatarAlt)
                            Text(model.t("p3.5b359027")).font(.system(size: 15, weight: .bold)).foregroundColor(ink)
                            Text(model.t("p3.5b5d5f0d")).font(.system(size: 11)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(.bottom, 9)
                    .accessibilityLabel(model.t("p3.544bf584")).accessibilityIdentifier("polyscias.editor.avatar")
                    label(model.t("p3.7fd2a878"))
                    TextField(model.t("p3.d29ade81"), text: Binding(get: { model.name }, set: { model.name = String(decoding: Array($0.utf16.prefix(20)), as: UTF16.self) }))
                        .font(.system(size: 16)).foregroundColor(ink).padding(.horizontal, 13).frame(height: 42)
                        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(fieldLine, lineWidth: 1))
                        .accessibilityLabel(model.t("p3.7fd2a878")).accessibilityIdentifier("polyscias.editor.name")
                    label(model.t("p3.0e19f752"))
                    ZStack(alignment: .bottomTrailing) {
                        ZStack(alignment: .topLeading) {
                            TextEditor(text: Binding(get: { model.memo }, set: { model.memo = PolysciasPlayerLibrary.sliceUTF16($0, 100) }))
                                .font(.system(size: 16)).frame(height: 82).padding(.horizontal, 10).padding(.bottom, 16)
                                .accessibilityLabel(model.t("p3.0e19f752")).accessibilityIdentifier("polyscias.editor.memo")
                            if model.memo.isEmpty {
                                Text(model.t("p3.d67e3e96")).font(.system(size: 14)).foregroundColor(Color(red: 160 / 255, green: 160 / 255, blue: 156 / 255))
                                    .padding(.horizontal, 14).padding(.top, 9).allowsHitTesting(false).accessibilityHidden(true)
                            }
                        }
                        Text("\(model.memo.utf16.count)/100").font(.system(size: 12)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255))
                            .padding(.trailing, 12).padding(.bottom, 9)
                    }
                    .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(fieldLine, lineWidth: 1))
                    Button { model.isPrimary.toggle() } label: {
                        HStack(spacing: 16) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.t("p3.5570a36d")).font(.system(size: 13, weight: .semibold)).foregroundColor(Color(red: 85 / 255, green: 85 / 255, blue: 83 / 255))
                                Text(model.t("p3.3ba995e7")).font(.system(size: 10)).foregroundColor(Color(red: 136 / 255, green: 136 / 255, blue: 132 / 255))
                            }
                            Spacer()
                            Image(systemName: model.isPrimary ? "checkmark.square.fill" : "square").font(.system(size: 20)).foregroundColor(ink)
                        }
                        .padding(.vertical, 6).padding(.horizontal, 2)
                    }
                    .padding(.top, 3)
                    .accessibilityAddTraits(model.isPrimary ? .isSelected : []).accessibilityIdentifier("polyscias.editor.primary")
                    if model.isEditing {
                        Button { model.requestDelete() } label: {
                            Text(model.t("p3.a7a9b095")).font(.system(size: 16, weight: .bold)).foregroundColor(Color(red: 201 / 255, green: 42 / 255, blue: 42 / 255))
                                .frame(maxWidth: .infinity, minHeight: 44).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(red: 201 / 255, green: 42 / 255, blue: 42 / 255), lineWidth: 1))
                        }
                        .padding(.top, 18).accessibilityIdentifier("polyscias.editor.delete")
                    }
                }
                .padding(.horizontal, 18).padding(.top, 14).padding(.bottom, 8)
                .frame(maxWidth: 430)
                .frame(maxWidth: .infinity)
            }
            HStack(spacing: 10) {
                Button { model.flow.closeEditor() } label: {
                    Text(model.t("p3.269b0f92")).font(.system(size: 16, weight: .bold)).foregroundColor(ink).frame(maxWidth: .infinity, minHeight: 46)
                        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(ink, lineWidth: 1))
                }
                .accessibilityIdentifier("polyscias.editor.cancel")
                Button { model.save() } label: {
                    Text(model.isEditing ? model.t("p3.125337ad") : model.t("p3.d60a44f6")).font(.system(size: 16, weight: .bold)).foregroundColor(.white)
                        .frame(maxWidth: .infinity, minHeight: 46).background(ink).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .accessibilityIdentifier("polyscias.editor.save")
            }
            .padding(.top, 10).padding(.horizontal, 18).padding(.bottom, 14)
            .background(Color.white)
            .overlay(Rectangle().fill(Color(red: 236 / 255, green: 236 / 255, blue: 233 / 255)).frame(height: 1), alignment: .top)
        }
        .background(Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255).ignoresSafeArea())
        .overlay(alignment: .top) { if let toast = model.toast { PolysciasToastView(toast: toast).padding(.top, 18).onTapGesture { model.toast = nil } } }
        .overlay { if model.confirming { PolysciasPlayerConfirmView(model: model).transition(.opacity) } }   // full-screen layer over the editor (not a sheet)
        .sheet(isPresented: $model.chooserOpen) { PolysciasAvatarChooserView(model: model, photoPicker: $photoPicker) }
        .overlay {
            if model.deleteConfirm {
                PolysciasPlayerDeleteConfirmView(title: model.t("p3.248748e1", ["name": PolysciasThreeCushion.jsStringOrEmpty(model.flow.libraryPlayers().first { $0["id"] == model.editingId.map { .string($0) } }?["name"])]),
                                                 message: model.t("p3.1467c102"), cancel: model.t("p3.269b0f92"), destructive: model.t("p3.5cbdf1fd"),
                                                 onCancel: { model.deleteConfirm = false }, onConfirm: { model.deleteConfirm = false; model.confirmDelete() })
            }
        }
        .overlay(alignment: .top) { if let notice = model.notice { PolysciasDeleteNoticeView(notice: notice, closeLabel: model.t("p3.43e98a67")) { model.notice = nil } } }
        .onChange(of: model.toast) { value in
            guard value != nil else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { model.toast = nil }
        }
        .accessibilityIdentifier("polyscias.editor")
    }

    private func label(_ text: String) -> some View {
        Text(text).font(.system(size: 13, weight: .heavy)).foregroundColor(Color(red: 41 / 255, green: 41 / 255, blue: 39 / 255)).padding(.top, 8).padding(.bottom, 4)
    }
}

/// `showPlayerEditorConfirmationV2(player)` with the public `.player-editor-confirm-v2` layout (index.html 28115): a full-screen white layer
/// over the editor; header >= 58 pt with a bottom line and 44 x 44 back "‹"; scrolling body (22 / 18 padding) with a 150 pt avatar, the
/// 17 pt heading and left-aligned sections (13 pt #555 label, 19 pt value / 16 pt memo with 1.6 line height, 18 pt gaps, #e8e8e5 lines);
/// white footer with two >= 52 pt bordered buttons (radius 10, 16 pt bold), the first black with white text.
struct PolysciasPlayerConfirmView: View {
    @ObservedObject var model: PolysciasPlayerEditorModel
    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)

    var body: some View {
        let draft = model.draftForConfirmation
        VStack(spacing: 0) {
            ZStack {
                Text(model.t("p3.c649806a")).font(.system(size: 17, weight: .bold)).foregroundColor(ink)
                HStack {
                    Button { model.confirming = false } label: { Text("‹").font(.system(size: 30)).foregroundColor(ink).frame(width: 44, height: 44) }
                        .accessibilityLabel(model.t("p3.60a1005b")).accessibilityIdentifier("polyscias.editor.confirm.back")
                    Spacer()
                }
            }
            .frame(minHeight: 58)
            .overlay(Rectangle().fill(Color(red: 230 / 255, green: 230 / 255, blue: 226 / 255)).frame(height: 1), alignment: .bottom)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    PolysciasAvatarView(source: PolysciasPlayerLibrary.avatarSource(model.avatar), size: 150)
                        .frame(maxWidth: .infinity).accessibilityLabel(model.t("p3.5b359027"))
                    Text(model.t("p3.5b359027")).font(.system(size: 17, weight: .bold)).foregroundColor(ink)
                        .frame(maxWidth: .infinity).padding(.top, 12).padding(.bottom, 30)
                    section(model.t("p3.d54d12f9")) { Text(draft?.name ?? model.name).font(.system(size: 19, weight: .bold)) }
                    section(model.t("p3.0e19f752")) {
                        Text((draft?.memo ?? "").isEmpty ? model.t("p3.b4d6ff45") : (draft?.memo ?? "")).font(.system(size: 16)).lineSpacing(16 * 0.6 - 2)
                    }
                    section(model.t("p3.af7f8f12")) { Text(model.isPrimary ? model.t("p3.ecae0550") : model.t("p3.fdfc2c70")).font(.system(size: 19, weight: .bold)) }
                }
                .foregroundColor(ink)
                .padding(.vertical, 22).padding(.horizontal, 18)
            }
            VStack(spacing: 9) {
                button(model.t("p3.14216ea0"), primary: true, id: "polyscias.editor.confirm.save") { model.save(confirmed: true) }
                button(model.t("p3.269b0f92"), primary: false, id: "polyscias.editor.confirm.cancel") { model.confirming = false; model.flow.closeEditor() }
            }
            .padding(.top, 12).padding(.horizontal, 14).padding(.bottom, 14)
            .background(Color.white)
        }
        .background(Color.white.ignoresSafeArea())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.t("p3.56462710"))
        .accessibilityIdentifier("polyscias.editor.confirm")
    }

    private func section<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 13)).foregroundColor(Color(red: 85 / 255, green: 85 / 255, blue: 85 / 255))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.bottom, 18)
        .overlay(Rectangle().fill(Color(red: 232 / 255, green: 232 / 255, blue: 229 / 255)).frame(height: 1), alignment: .bottom)
        .padding(.bottom, 18)
    }

    private func button(_ title: String, primary: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 16, weight: .bold)).foregroundColor(primary ? .white : ink)
                .frame(maxWidth: .infinity, minHeight: 52)
                .background(primary ? ink : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(primary ? ink : Color(red: 201 / 255, green: 201 / 255, blue: 197 / 255), lineWidth: 1))
        }
        .accessibilityIdentifier(id)
    }
}

/// `ensurePlayerAvatarChooserV5()`: five preset groups, default, photo, apply.
/// SCORE-PO-REVIEW-20261130-2358 item 7: above the grid, framed 「写真から選ぶ」 (photo mark) and 「画像なし」 (person mark) tiles; the selected
/// tile, preset or photo shows a deep green frame and a check; one fixed, wide deep green 「決定」 at the bottom applies the draft (also for
/// 画像なし). The draft starts as the editor's avatar; Back and a cancelled or failed photo pick leave the editor's avatar (image / id /
/// photo) and the shown group as they were - a picked photo is only the draft until 決定.
struct PolysciasAvatarChooserView: View {
    @ObservedObject var model: PolysciasPlayerEditorModel
    @Binding var photoPicker: Bool
    @State private var group = 0
    @State private var pending: PolysciasJSONValue = .null
    static let groupKeys = ["p3.c66e98ce", "p3.98ef0953", "p3.09e7384c", "p3.9be4611e", "p3.ebd7df22"]
    static let deepGreen = Color(red: 0x1F / 255, green: 0x5C / 255, blue: 0x3A / 255)   // #1F5C3A
    /// 「画像なし」 has no text in the shipped catalogs: ja / en / zh-Hans (other languages ja, as the catalog fallback).
    static let noImageLabels = ["ja": "画像なし", "en": "No image", "zh-Hans": "无图片"]

    private var noImageLabel: String { Self.noImageLabels[model.flow.language] ?? Self.noImageLabels["ja"] ?? "" }
    private var photoDataURL: String? {
        guard pending["type"] == .string("photo"), case .string(let url)? = pending["dataUrl"] else { return nil }
        return url
    }

    var body: some View {
        VStack(spacing: 12) {
            // Gate4 Review03: Back gets a real 44×44 hit region (it was the 13.7×19.7 glyph). The chevron stays leading-aligned at x16 and the
            // top padding 14 → 3 keeps the chevron and title at the same height (row 21.7 → 44 pt); the trailing spacer matches so the title stays centred.
            HStack {
                Button { model.chooserOpen = false } label: {
                    Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold))
                        .frame(width: 44, height: 44, alignment: .leading).contentShape(Rectangle())
                }.accessibilityLabel(model.t("p3.60a1005b"))
                Spacer(); Text(model.t("p3.544bf584")).font(.system(size: 17, weight: .heavy)); Spacer(); Color.clear.frame(width: 44, height: 1)
            }
            .padding(.horizontal, 16).padding(.top, 3)
            Picker("", selection: $group) { ForEach(0..<5, id: \.self) { Text(model.t(Self.groupKeys[$0])).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, 16)
            HStack(spacing: 10) {
                optionTile(icon: "photo", label: model.t("p3.d7a495e3"), selected: photoDataURL != nil, photo: photoDataURL, id: "polyscias.avatar.photo") {
                    photoPicker = true
                }
                optionTile(icon: "person", label: noImageLabel, selected: pending["type"] == .string("default"), photo: nil, id: "polyscias.avatar.none") {
                    pending = .object(["type": .string("default"), "id": .string(PolysciasPlayerLibrary.defaultAvatarId)])
                }
            }
            .padding(.horizontal, 16)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 12) {
                    ForEach(PolysciasPlayerLibrary.presetCategories[group].ids, id: \.self) { id in
                        let selected = pending["id"] == .string(id) && pending["type"] == .string("preset")
                        let label = PolysciasPlayerLibrary.presetLabel(id, language: model.flow.language) { model.t($0, $1) }
                        Button { pending = .object(["type": .string("preset"), "id": .string(id)]) } label: {
                            VStack(spacing: 4) {
                                PolysciasAvatarView(source: PolysciasPlayerLibrary.presetSources[id], size: 62)
                                    .overlay(Circle().strokeBorder(selected ? Self.deepGreen : Color.clear, lineWidth: 3))
                                    .overlay(alignment: .topTrailing) { if selected { checkBadge.offset(x: 3, y: -3) } }
                                Text(label).font(.system(size: 10, weight: .semibold)).foregroundColor(PolysciasTheme.secondary).lineLimit(1).minimumScaleFactor(0.7)
                            }
                        }
                        .accessibilityLabel(label)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("polyscias.avatar.\(id)")
                    }
                }
                .padding(16)
            }
            Button {
                model.avatar = PolysciasPlayerLibrary.normalizeAvatar(pending)
                model.chooserOpen = false
            } label: {
                Text(model.t("p3.0f8e5b4d"))
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Self.deepGreen)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .contentShape(Rectangle())
            }
            .buttonStyle(PolysciasPressStyle())
            .accessibilityIdentifier("polyscias.avatar.apply")
            .padding(.horizontal, 16).padding(.bottom, 8)
        }
        .onAppear { pending = model.avatar }
        .sheet(isPresented: $photoPicker) {
            PolysciasPhotoPicker { image, bytes in
                photoPicker = false
                if let draft = model.photoDraft(image, byteCount: bytes) { pending = draft }
            }
        }
    }

    private var checkBadge: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 10, weight: .heavy))
            .foregroundColor(.white)
            .frame(width: 20, height: 20)
            .background(Self.deepGreen)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
            .accessibilityHidden(true)
    }

    /// A framed choice above the grid (photo / no image). A picked photo shows as the tile's image.
    private func optionTile(icon: String, label: String, selected: Bool, photo: String?, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let photo {
                    PolysciasAvatarView(source: photo, size: 30)
                } else {
                    Image(systemName: icon).font(.system(size: 17, weight: .semibold)).frame(width: 30, height: 30)
                }
                Text(label).font(.system(size: 14, weight: .bold)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if selected { checkBadge }
            }
            .foregroundColor(PolysciasTheme.ink)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(selected ? Self.deepGreen : PolysciasTheme.cardLine, lineWidth: selected ? 2.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(PolysciasPressStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : [.isButton])
        .accessibilityIdentifier(id)
    }
}

/// PHPicker (iOS 14+) for the photo avatar (the Web screen's file input).
struct PolysciasPhotoPicker: UIViewControllerRepresentable {
    let onPick: (UIImage?, Int) -> Void
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(); config.filter = .images; config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config); picker.delegate = context.coordinator; return picker
    }
    func updateUIViewController(_ controller: PHPickerViewController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(onPick) }
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let onPick: (UIImage?, Int) -> Void
        init(_ onPick: @escaping (UIImage?, Int) -> Void) { self.onPick = onPick }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let provider = results.first?.itemProvider else { onPick(nil, -1); return }   // cancelled: no message
            provider.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in
                DispatchQueue.main.async { self.onPick(data.flatMap(UIImage.init(data:)), data?.count ?? 0) }
            }
        }
    }
}
