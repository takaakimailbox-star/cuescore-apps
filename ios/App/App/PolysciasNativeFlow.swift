import SwiftUI
import Combine

// Polyscias full-native Gate2 resume (2026-11-25): the native match flow of the app, with the existing SwiftUI screens (Home, match setup,
// score board) and the native session (PolysciasNativeMatchSession). Ported from the public Build99 e755 (index.html):
//   Home: renderInProgressHomeCardV1 / resumeInProgressFromHomeV1 / the in-progress choice (cueInProgressChoiceV1) 13586-13700;
//   setup: renderHomePreference 9154-9210 (per-discipline race values), initializePrimaryMatchSetupV1 11904, swapNewMatchPlayerCardsV1 9049,
//          selectRegisteredPlayer 11787, applyRaceValueV1 16287, final-ui-build18.js refresh() (start condition), match-setup-ux-v1.js setupReason;
//   player selection list: renderPlayerLibrary "selection" mode 17176-17260;
//   result: the result screen's three actions (officialResultReturnGameV1 / officialResultHomeV1 / officialResultRematchV1, leaveResultV5);
//   Back: requestBackToPlayerInfo (confirm p3.3961ce36), handleBreakResultBackV3 and its two confirms.
// Not connected in Gate2 (Gate3): Players / History / Settings tabs, the full result detail (charts, stats, analysis view), the player editor
// and "add player", the shot clock, demo mode. The minimal result screen shows only the title, the final scores and the three actions.

enum PolysciasNativeText {
    static let defaultAvatar = "assets/icons/avatar/default/avatar_default_silhouette.png"
    static let avatarCategories: [(String, [String])] = [
        // SCORE-PO-REVIEW-20261130-2358 item 8: male / female 11...14 added (same ids and files as PolysciasPlayerLibrary.presetCategories).
        ("male", (1...14).map { String(format: "%02d", $0) }), ("female", (1...14).map { String(format: "%02d", $0) }),
        ("animal", (1...10).map { String(format: "%02d", $0) }), ("flower", (1...10).map { String(format: "%02d", $0) }),
        ("ball", ["cue"] + (1...15).map { String(format: "%02d", $0) })
    ]
    static let avatarPresets: [String: String] = {
        var out: [String: String] = [:]
        for (category, numbers) in avatarCategories { for number in numbers { let id = "\(category)_\(number)"; out[id] = "assets/icons/avatar/\(category)/avatar_\(id).png" } }
        return out
    }()

    /// `playerAvatarSourceV2(player)`.
    static func avatarSource(_ player: PolysciasJSONValue?) -> String {
        let avatar = player?["avatar"] ?? player
        if avatar?["type"] == .string("photo"), case .string(let url)? = avatar?["dataUrl"],
           url.range(of: "^data:image/(jpeg|png|webp);base64,", options: .regularExpression) != nil { return url }
        if case .string(let id)? = avatar?["id"], let src = avatarPresets[id] { return src }
        return defaultAvatar
    }

    static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    /// `window.cueDate(date, "ymd-hm")` (local time).
    static func ymdhm(_ date: Date, language: String) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents(in: .current, from: date)
        let y = c.year ?? 0, m = c.month ?? 1, d = c.day ?? 1, hh = String(format: "%02d", c.hour ?? 0), mm = String(format: "%02d", c.minute ?? 0)
        switch language {
        case "en": return "\(months[m - 1]) \(d), \(y) \(hh):\(mm)"
        case "zh-Hans": return "\(y)年\(m)月\(d)日 \(hh):\(mm)"
        default: return "\(y)/\(String(format: "%02d", m))/\(String(format: "%02d", d)) \(hh):\(mm)"
        }
    }
}

@MainActor
final class PolysciasNativeFlowModel: ObservableObject {
    typealias J = PolysciasJSONValue
    enum Screen: Equatable { case home, setup, game, result, players, history, settings, detail, playerHub }

    @Published private(set) var screen: Screen = .home {
        didSet { if oldValue != screen { shotClockScreenChanged(from: oldValue) } }
    }
    /// Polyscias Shot Clock v1 (public shotclock-v1.js): its own key only ("cueScore.shotClock.v1"); never touches match / history / Backup data.
    lazy var shotClock = PolysciasShotClockModel(read: { [unowned self] in self.raw(PolysciasShotClock.key) },
                                                 write: { [unowned self] in try? self.store.setValue($0, forKey: PolysciasShotClock.key) },
                                                 t: { [unowned self] key, params in self.t(key, params) })
    @Published private(set) var setupPayload: PolysciasSetupPayload?
    @Published private(set) var game: PolysciasNativeGameModel?
    @Published private(set) var result: ResultInfo?
    /// Gate3 G3B: the result screen is the match detail in result mode (`openMatchResultDetailV5`).
    @Published private(set) var resultDetail: PolysciasMatchDetail.Model?
    @Published var choiceDiscipline: String?
    @Published var pickerSlot: Int?
    @Published var alertText: String?
    /// Gate3 G3A: tabs, player editor, toast, Pro entitlement (StoreKit 2 read), History discipline filter (not persisted, as recordsDisciplineV2).
    let entitlement = PolysciasEntitlement()
    @Published var historyDiscipline = "all"
    @Published var editor: PolysciasPlayerEditorModel?
    @Published var toast: PolysciasToastPayload?
    @Published var deleteNotice: PolysciasDeleteNotice?
    /// Gate3 G3B: match detail (history open) / result detail.
    @Published private(set) var detailModel: PolysciasMatchDetail.Model?
    @Published var detailDeleteConfirm: String?
    private var detailRecordId: String?
    /// Where the open match detail returns to: History (`.detail` screen) or the player hub (layered over it, so the hub keeps its scroll).
    enum DetailOrigin { case history, hub }
    @Published private(set) var detailOrigin: DetailOrigin = .history
    /// Match Sharing v1: the sender QR screen over the detail, the detail's share button, and the receiver / import layer.
    @Published var shareSender: PolysciasShareSender?
    @Published private(set) var detailShareVisible = false
    @Published private(set) var sharingCovered = false
    var detailScroll: CGFloat = 0
    var focusShareOnReturn = false
    lazy var sharing: PolysciasSharingModel = {
        let m = PolysciasSharingModel(store: session.store, t: { [unowned self] key, params in self.t(key, params) }, language: { [unowned self] in self.language })
        m.isDemo = { [unowned self] in (try? self.session.store.isDemoMode()) ?? true }
        m.onToast = { [unowned self] title, message in self.toast = .init(title: title, message: message) }
        m.onImported = { [unowned self] id in self.openImportedDetailOnce(id) }
        m.onOpenChanged = { [unowned self] open in self.sharingCovered = open }
        return m
    }()
    /// Gate3 G3B: the player hub (navigation-phase2-6.js). Discipline / tab are remembered per player for the app session (playerState Map).
    @Published private(set) var hubModel: PolysciasPlayerHub.Model?
    private(set) var hubPlayerId: String?
    private var hubStates: [String: (discipline: String, tab: String)] = [:]
    /// The Polyscias Pro screen (monetization-v1.js `open(source, {replay})`): personalBest / analysis / opponents / historyLimit / backup /
    /// restore / currentPlan. `replay` runs the gated action after an unlock (close(true)).
    @Published private(set) var proState: PolysciasProScreenState?
    private var proReplay: (() -> Void)?
    var proGateSource: String? { proState?.source }
    private var entitlementWatch: AnyCancellable?
    static let proSourceKeys = ["personalBest": "p3.d134cd45", "analysis": "p3.9c00c951", "opponents": "p3.0214e271", "historyLimit": "p3.8f239252",
                                "backup": "p3.8f38c882", "restore": "p3.c47168d6", "currentPlan": "p3.8eec3c60"]
    @Published private(set) var tabRevision = 0
    /// The alert's OK retries a Return that failed while the result screen is still shown (Codex Review02).
    private var alertRetriesReturn = false
    let homeModel = PolysciasHomeModel()
    let session: PolysciasNativeMatchSession
    let catalog: PolysciasCatalog
    let language: String
    private var store: PolysciasNativeStore { session.store }

    static let disciplineKey = "cueScore.selectedDiscipline.v1"
    static let jpaSkillKey = "cueScore.jpa9.skillLevels.v1"
    static let disciplineNames: [String: String] = ["8ball": "8-Ball", "9ball": "9-Ball", "10ball": "10-Ball", "jpa9": "JPA 9-Ball", "rotation": "Rotation", "straightPool": "14-1", "threeCushion": "3 Cushion"]
    static let gameTypes: [String: String] = ["rotation": "rotation", "8ball": "eightBall", "9ball": "nineBall", "10ball": "tenBall", "jpa9": "jpa9Ball", "straightPool": "straightPool", "threeCushion": "threeCushion"]
    static let homeIds: [String: String] = Dictionary(uniqueKeysWithValues: gameTypes.map { ($0.value, $0.key) })
    static let jpaTargets: [Int: Int] = [1: 14, 2: 19, 3: 25, 4: 31, 5: 38, 6: 46, 7: 55, 8: 65, 9: 75]

    struct Slot { var registeredId: String?; var name = ""; var value = "120"; var data: [String: String] = [:] }
    private var slots = [Slot(), Slot()]
    private(set) var discipline = "rotation"
    /// SCORE-PO-REVIEW-20261130-2358 item 1: nothing stored means "not chosen yet" (the first value is SL 1, the smallest preset); a stored
    /// level is kept as it is (the Build99 key cannot tell an automatic 5 from a chosen 5, so no stored level is reset).
    private var savedJPA9Skills: [J] = [.null, .null]
    /// SCORE-PO-REVIEW-20261130-2358 item 1: the Race to applied per discipline and slot (PolysciasRaceMemory, kept across launches).
    private var savedRaces: [String: [String: Int]] = [:]
    static let jpaInitialSkill = PolysciasRaceMemory.initialValue("jpa9") ?? 1
    /// The in-session field of each discipline's Race to (the public player card's data-* attributes).
    static let raceDataKeys = ["rotation": "rotationRace", "8ball": "eightBallRace", "9ball": "nineBallRace", "10ball": "tenBallRace", "straightPool": "straightPoolTarget", "threeCushion": "threeCushionTarget"]
    private var initialSecondPlayerId: String?

    struct ResultInfo: Equatable {
        var names: [String]; var scores: [String]; var winner: Int; var endedAt: String
    }

    init(session: PolysciasNativeMatchSession, catalog: PolysciasCatalog, language: String) {
        self.session = session; self.catalog = catalog; self.language = language
        session.catalog = catalog
        session.language = language
        loadPreferences()
        renderHomePreference()
        // An entitlement change (purchase, restore, Transaction.updates) re-renders the Pro-dependent screens (monetization subscribe -> decorate).
        entitlementWatch = entitlement.$status.dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self else { return }
            DispatchQueue.main.async { if self.hubPlayerId != nil { self.renderHub(); self.refreshJourney() }; self.tabRevision += 1 }
        }
        entitlement.startListening()
        Task { await entitlement.refresh() }
    }

    // MARK: Polyscias Pro screen

    func openPro(_ source: String, replay: (() -> Void)? = nil) {
        let key = Self.proSourceKeys[source] != nil ? source : "analysis"
        proReplay = replay
        var state = PolysciasProScreenState(source: key, status: t("p3.1e5c15cd", ["x": t(Self.proSourceKeys[key]!)]))
        if entitlement.isPro { state.status = t("p3.410ed456"); state.kind = .success }
        proState = state
        Task {
            await entitlement.refresh(freshProduct: true)
            if entitlement.isPro, var current = proState, !current.busy { current.status = t("p3.410ed456"); current.kind = .success; proState = current }
        }
    }

    func closePro(unlocked: Bool = false) {
        proState = nil
        let replay = proReplay
        proReplay = nil
        if unlocked { replay?() }
        if hubPlayerId != nil { renderHub(); refreshJourney() }
        tabRevision += 1
    }

    func proBuy() {
        guard var state = proState, !state.busy else { return }
        state.busy = true; state.status = t("p3.68efdaf7"); state.kind = .plain; proState = state
        Task {
            let outcome = await entitlement.purchase()
            guard var current = proState else { return }
            switch outcome {
            case .success:
                current.status = t("p3.176e56bb"); current.kind = .success; proState = current
                try? await Task.sleep(nanoseconds: 900_000_000)
                current.busy = false; proState = current
                closePro(unlocked: true)
            case .cancelled: current.busy = false; current.status = ""; current.kind = .plain; proState = current
            case .pending: current.busy = false; current.status = t("p3.868474af"); current.kind = .plain; proState = current
            case .failure: current.busy = false; current.status = t("p3.2ff4da87"); current.kind = .error; proState = current
            }
        }
    }

    func proRestore() {
        guard var state = proState, !state.busy else { return }
        state.busy = true; state.status = t("p3.597497d5"); state.kind = .plain; proState = state
        Task {
            let outcome = await entitlement.restore()
            guard var current = proState else { return }
            current.busy = false
            switch outcome {
            case .success: proState = current; closePro(unlocked: true)
            case .notFound: current.status = t("p3.251e8dad"); current.kind = .plain; proState = current
            case .failure: current.status = t("p3.996af94c"); current.kind = .error; proState = current
            }
        }
    }

    // MARK: Settings actions

    /// Settings rows (index.html 26720-26740 + monetization gate first): plan -> Pro screen (not while unknown); export / restore -> Pro gate for
    /// Free, demo mode alert p3.f3161a06 for Pro in demo; delete; language; about; terms / privacy.
    func settingsAction(_ kind: String) {
        switch kind {
        case "plan":
            if entitlement.status != .unknown { openPro("currentPlan") }
        case "export", "restore":
            let run = { [weak self] in self?.settingsDataAction(kind) }
            if !entitlement.isPro { openPro(kind == "export" ? "backup" : "restore", replay: { run() }); return }
            run()
        default:
            settingsTarget = kind
        }
    }

    private func settingsDataAction(_ kind: String) {
        guard let demo = try? session.store.isDemoMode() else { alertText = saveFailureText; return }   // unreadable mode: no action
        if demo { alertText = t("p3.a97a7afa"); return }   // the settings-suite capture handler (index 27337) runs before 26731
        settingsTarget = kind
    }

    /// The Settings sub-screen requested (export / restore / delete / language / about / terms / privacy).
    @Published var settingsTarget: String?

    // MARK: Settings suite (Gate3 G3C): confirm / alert-then / reload, export share, restore selection, delete, language

    struct ConfirmRequest: Identifiable { let id = UUID(); let message: String; let onOK: () -> Void; var onCancel: () -> Void = {} }
    @Published var confirmRequest: ConfirmRequest?
    /// Runs after the alert is dismissed (the public app reloads after a restore / language change).
    private var alertThen: (() -> Void)?
    /// Rebuilds the flow from the store (the public `location.reload()`), set by the launch model.
    var onReload: (() -> Void)?
    @Published var shareURL: URL?
    struct RestoreSelection { let fileName: String; let backup: J; let rows: [(String, String)] }
    @Published private(set) var restoreSelection: RestoreSelection?
    @Published var restoreMode = "merge"
    @Published var languageStatus = ""

    func closeSettingsTarget() { settingsTarget = nil; restoreSelection = nil; restoreMode = "merge"; languageStatus = ""; tabRevision += 1 }

    func exportCounts() -> (players: String, records: String) {
        let players = ((try? PolysciasBackup.readArray(store, PolysciasBackup.playerKey)) ?? []).count, records = ((try? PolysciasBackup.readArray(store, PolysciasBackup.recordKey)) ?? []).count
        return (t("p3.2ba10b61", ["length": String(players), "count": String(players)]), t("p3.d8d0de1a", ["length": String(records), "count": String(records)]))
    }

    /// exportBackup (native runtime): the JSON file in the cache directory, then the system share sheet.
    func settingsExport() {
        do {
            let export = try PolysciasBackup.export(store: store, now: Date())
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(export.filename)
            try Data(export.text.utf8).write(to: url, options: .atomic)
            shareURL = url
        } catch {
            let detail = t("p3.5d6cc511")
            alertText = t("p3.042e08f6", ["detail": detail])
        }
    }

    /// The selected backup file (#suiteBackupFile change): read, parse, validate, then the summary and the restore options.
    func restorePicked(_ url: URL) {
        restoreSelection = nil
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { alertText = t("p3.5a3b5ca2"); return }
        guard let backup = try? PolysciasJSONText.decode(String(decoding: data, as: UTF8.self)) else { alertText = t("p3.585e6e68"); return }
        guard PolysciasBackup.validate(backup) else { alertText = t("p3.f0bb2f87"); return }
        func count(_ v: J?) -> Int { if case .array(let a)? = v { return a.count }; return 0 }
        let created: String = {
            guard let exported = backup["exportedAt"], PolysciasThreeCushion.jsTruthy(exported) else { return "未同期" }
            let millis = PolysciasPlayerHub.jsDate(exported)
            guard millis.isFinite else { return "未同期" }
            return PolysciasDateFormat.format(Date(timeIntervalSince1970: millis / 1000), "ymd-hm", language: "ja")   // Intl ja-JP 2-digit (formatDate)
        }()
        let players = count(backup["players"]), records = count(backup["matchRecords"])
        restoreSelection = RestoreSelection(fileName: url.lastPathComponent, backup: backup, rows: [
            (t("p3.25293dc6"), created), (t("p3.ab1545d7"), t("p3.2ba10b61", ["length": String(players), "count": String(players)])),
            (t("p3.aa1fa7ae"), t("p3.d8d0de1a", ["length": String(records), "count": String(records)])), (t("p3.cabf58b2"), url.lastPathComponent)])
    }

    /// #suiteRestoreStart: merge (alert counts, reload) or replace (confirm, alert counts, reload); failures leave the data unchanged.
    func restoreStart() {
        guard let selection = restoreSelection else { return }
        if restoreMode == "replace" {
            let plan: PolysciasBackup.ReplacePlan
            do { plan = try PolysciasBackup.replacePlan(selection.backup, store: store) } catch { alertText = t("p3.a9dad58f"); return }
            let p = ["playerCount": String(plan.counts.players), "recordCount": String(plan.counts.records), "categoryCount": String(plan.counts.categories), "seasonCount": String(plan.counts.seasons)]
            confirmRequest = ConfirmRequest(message: t("p3.7cf55249", p.merging(["legacyNote": plan.legacy ? "\n" + t("p3.ead08064") : ""]) { $1 })) { [weak self] in
                guard let self else { return }
                do { try PolysciasBackup.replace(plan, store: self.store); self.alertThen = { [weak self] in self?.onReload?() }; self.alertText = self.t("p3.005e9b87", p) }
                catch { self.alertText = self.t(PolysciasBackup.failureKey(error)) }
            }
        } else {
            do {
                let c = try PolysciasBackup.merge(selection.backup, store: store)
                alertThen = { [weak self] in self?.onReload?() }
                alertText = t("p3.d10fdb07", ["players": String(c.players), "records": String(c.records), "categories": String(c.categories), "seasons": String(c.seasons)])
            } catch { alertText = t(PolysciasBackup.failureKey(error)) }
        }
    }

    /// #suiteDeleteRecords / #suiteDeletePlayers / #suiteDeleteAll.
    func settingsDelete(_ kind: PolysciasBackup.DeleteKind) {
        let now = Date(), millis = (now.timeIntervalSince1970 * 1000).rounded(.down), iso = PolysciasClock.isoString(now)
        let run: () -> Void = { [weak self] in
            guard let self else { return }
            do {
                let count = try PolysciasBackup.deleteAll(kind, store: self.store, nowMillis: millis, nowISO: iso)
                switch kind {
                case .records: self.alertText = self.t("p3.5ef2ad16", ["count": String(count)])
                case .players: self.clearAllSlots(); self.alertText = self.t("p3.8a7dd263", ["count": String(count)])
                case .all: self.clearAllSlots(); self.alertText = self.t("p3.40357790")
                }
                self.tabRevision += 1
            } catch PolysciasBackup.DeleteError.remaining { self.alertText = self.t("p3.accfed7b") }
            catch { self.alertText = self.saveFailureText }
        }
        switch kind {
        case .records, .players:
            let count = (try? PolysciasBackup.deleteCount(kind, store: store)) ?? 0
            if count == 0 { alertText = t(kind == .records ? "p3.d9322e4d" : "p3.e6faea08"); return }
            confirmRequest = ConfirmRequest(message: t(kind == .records ? "p3.361d2983" : "p3.bff826e9", ["count": String(count)]), onOK: run)
        case .all:
            confirmRequest = ConfirmRequest(message: t("p3.b7564cb8")) { [weak self] in
                guard let self else { return }
                // The second confirm waits until the first alert has gone (presenting during its dismissal was dropped: Codex Continue Review12).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.confirmRequest = ConfirmRequest(message: self.t("p3.df437058"), onOK: run) }
            }
        }
    }

    /// The language guard (languageSwitchStateV1): S-A live match, S-B saved interrupted match, S-C none.
    var languageGuardState: PolysciasLanguage.GuardState { screen == .game ? .activeMatch : (session.snapshot != nil ? .savedInterruptedMatch : .none) }
    var languagePreference: String { PolysciasLanguage.preference(raw(PolysciasLanguage.storageKey)) }

    func languageApply(_ preference: String) {
        switch PolysciasLanguage.requestChange(preference, store: store, guardState: { [weak self] in self?.languageGuardState ?? .activeMatch }) {
        case .changed: onReload?()
        case .unchanged: languageStatus = t("settings.language.unchanged")
        case .blocked(let verdict): languageStatus = PolysciasLanguage.messageKey(verdict).map { t($0) } ?? ""
        case .writeFailed, .invalidPreference: languageStatus = t("settings.language.error.write")
        }
    }

    func t(_ key: String, _ params: [String: String] = [:]) -> String { catalog.t(key, language, params) }
    private func raw(_ key: String) -> String? { (try? store.value(forKey: key)) ?? nil }

    // MARK: Boot / Home

    @discardableResult
    func boot() -> PolysciasNativeMatchSession.LoadResult {
        // Gate3 G3A: seedInitialPlayersV1 + applyInitialSecondPlayerV1 (a completely new install only; Codex G3 Review02 item 3).
        if let second = try? PolysciasPlayerLibrary.seedInitialPlayersIfNew(session.store, nowMillis: (Date().timeIntervalSince1970 * 1000).rounded(.down),
                                                                           newId: { UUID().uuidString.lowercased() }) {
            initialSecondPlayerId = second
        }
        let loaded = session.load()
        if case .recoveryFailed = loaded { alertText = saveFailureText }
        screen = .home
        refreshHome()
        return loaded
    }

    var saveFailureText: String { t("p3.668f3ebc", ["key": t("p3.3573405f")]) }

    /// final-ui-build18.js validPlayers(): the normalized library (readPlayerLibrary) with a non-blank name.
    func players() -> [J] {
        let items = (try? PolysciasPlayerLibrary.read(session.store)) ?? []
        return items.filter { item in
            guard case .string(let id)? = item["id"], !id.isEmpty, case .string(let name)? = item["name"] else { return false }
            return !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
    private func player(_ id: String?) -> J? { guard let id else { return nil }; return players().first { $0["id"] == .string(id) } }

    /// Gate4 Review06 (presentation only): the score / break board avatars by slot. The session's selectedRegisteredPlayer is looked up in
    /// the native player library and resolved as Home does (playerAvatarSourceV2); a slot without a registered player is left out.
    func scoreAvatarSources() -> [Int: String] {
        guard let s = session.snapshot else { return [:] }
        let library = players()
        var out: [Int: String] = [:]
        for slot in [1, 2] {
            let id = PolysciasThreeCushion.jsStringOrEmpty(s["selectedRegisteredPlayer"]?[String(slot)])
            if !id.isEmpty, let registered = library.first(where: { $0["id"] == .string(id) }) { out[slot] = PolysciasNativeText.avatarSource(registered) }
        }
        return out
    }

    func refreshHome() {
        var snap = PolysciasHomeSnapshot.empty
        var aria: [String: String] = [:]
        // The public catalog key for JPA is home.discipline.jpa9.aria (data-i18n-aria-label); the others follow the game type.
        for (homeId, gameType) in Self.gameTypes { aria[homeId] = gameType == "eightBall" ? "8-Ball" : t("home.discipline.\(gameType == "jpa9Ball" ? "jpa9" : gameType).aria") }
        var resumeAria = t("home.resume.aria")
        if screen != .game, screen != .result, let s = session.snapshot {
            let registered = [player(PolysciasThreeCushion.jsStringOrEmpty(s["selectedRegisteredPlayer"]?["1"])), player(PolysciasThreeCushion.jsStringOrEmpty(s["selectedRegisteredPlayer"]?["2"]))]
            func name(_ slot: Int) -> String {
                let snapshotName = PolysciasThreeCushion.jsStringOrEmpty(s["playerNames"]?[String(slot)]).trimmingCharacters(in: .whitespaces)
                let registeredName = PolysciasThreeCushion.jsStringOrEmpty(registered[slot - 1]?["name"]).trimmingCharacters(in: .whitespaces)
                return !snapshotName.isEmpty ? snapshotName : !registeredName.isEmpty ? registeredName : "Player \(slot)"
            }
            let type = PolysciasThreeCushion.jsStringOrEmpty(s["activeGameTypeV1"])
            snap.hasInProgressMatch = true
            snap.player1Name = name(1); snap.player2Name = name(2)
            snap.player1AvatarSource = PolysciasNativeText.avatarSource(registered[0]); snap.player2AvatarSource = PolysciasNativeText.avatarSource(registered[1])
            snap.inProgressDiscipline = Self.homeIds[type] ?? "rotation"
            resumeAria = t("home.resume.cardAria", ["game": Self.disciplineNames[snap.inProgressDiscipline] ?? "Rotation", "player1": snap.player1Name,
                                                    "player2": snap.player2Name, "condition": condition(s)])
        }
        snap.labels = .init(home: t("nav.home"), players: t("nav.player"), history: t("nav.history"), settings: t("nav.settings"),
                            resumeAction: t("home.resume.action"), resumeAccessibilityLabel: resumeAria, disciplineAccessibility: aria)
        homeModel.update(snap)
    }

    /// `inProgressConditionTextV1(state)`.
    private func condition(_ s: [String: J]) -> String {
        func n(_ v: J?) -> String { let d = PolysciasThreeCushion.jsNumber(v); return d == 0 || d.isNaN ? "—" : PolysciasInProgressSnapshot.jsNumberToString(d) }
        if s["activeGameTypeV1"] == .string("jpa9Ball") {
            return "SL \(n(s["jpa9SkillLevelsV1"]?["1"])) / \(n(s["jpa9SkillLevelsV1"]?["2"])) · Race \(n(s["goals"]?["1"]))-\(n(s["goals"]?["2"]))"
        }
        let type = PolysciasThreeCushion.jsStringOrEmpty(s["activeGameTypeV1"])
        let label = type == "eightBall" || type == "nineBall" || type == "tenBall" ? "Race to" : type == "threeCushion" ? t("home.condition.startingPoints") : t("home.condition.target")
        return "\(label) \(n(s["goals"]?["1"]))-\(n(s["goals"]?["2"]))"
    }

    func resume() {
        guard session.engine != nil || { if case .resumed = session.load() { return true }; return false }() else { refreshHome(); return }
        showGame()
    }

    /// A discipline tile. With a saved match the in-progress choice opens first (the selection waits for "新しい試合を始める").
    func tapDiscipline(_ id: String) {
        if session.engine != nil { choiceDiscipline = id; return }
        selectDiscipline(id)
    }

    func choice(_ action: String) {
        let id = choiceDiscipline
        choiceDiscipline = nil
        switch action {
        case "resume": resume()
        case "new":
            guard let id else { return }
            if !session.discardForNewMatch() { alertText = saveFailureText; return }
            refreshHome()
            selectDiscipline(id)
        default: break
        }
    }

    private func selectDiscipline(_ id: String) {
        guard Self.disciplineNames[id] != nil else { return }
        discipline = id
        try? store.setValue(id, forKey: Self.disciplineKey)       // safeWrite(DISCIPLINE_KEY, selectedDiscipline)
        renderHomePreference()
        openSetup()
    }

    // MARK: Setup

    private func loadPreferences() {
        if let saved = raw(Self.disciplineKey), Self.disciplineNames[saved] != nil { discipline = saved }
        if let text = raw(Self.jpaSkillKey), let data = text.data(using: .utf8), case .object(let o)? = try? JSONDecoder().decode(J.self, from: data) {
            savedJPA9Skills = [o["1"] ?? .null, o["2"] ?? .null]
        }
        savedRaces = PolysciasRaceMemory.decode(raw(PolysciasRaceMemory.key))
    }

    /// SCORE-PO-REVIEW-20261130-2358 item 1: a slot's Race to for a non-JPA discipline - the value applied in this session, else the kept
    /// value, else the discipline's smallest preset. (The old fallbacks - the other discipline's current value, 120 / 50 / 25-30 / 5 - are gone.)
    private func raceText(_ discipline: String, _ index: Int, _ slot: Slot) -> String {
        if let key = Self.raceDataKeys[discipline], let value = nonEmpty(slot.data[key]) { return value }
        if let kept = savedRaces[discipline]?[String(index + 1)] { return String(kept) }
        return String(PolysciasRaceMemory.initialValue(discipline) ?? 61)
    }

    /// The slot's JPA Skill Level as shown: chosen in this session, else the stored level, else SL 1.
    private func jpaSkillText(_ index: Int) -> String {
        if let value = nonEmpty(slots[index].data["jpaSl"]) { return value }
        if PolysciasThreeCushion.jsTruthy(savedJPA9Skills[index]) { return numberText(PolysciasThreeCushion.jsNumber(savedJPA9Skills[index])) }
        return String(Self.jpaInitialSkill)
    }

    private func saveRaces() { try? store.setValue(PolysciasRaceMemory.encode(savedRaces), forKey: PolysciasRaceMemory.key) }

    private func nonEmpty(_ s: String?) -> String? { guard let s, !s.isEmpty else { return nil }; return s }
    private func numberText(_ d: Double) -> String { PolysciasInProgressSnapshot.jsNumberToString(d) }

    /// `renderHomePreference()` (race fields part).
    private func renderHomePreference() {
        for index in 0...1 {
            var slot = slots[index]
            if discipline == "jpa9" {
                let first = Double(Self.jpaInitialSkill)
                let savedValue = PolysciasThreeCushion.jsTruthy(savedJPA9Skills[index]) ? PolysciasThreeCushion.jsNumber(savedJPA9Skills[index])
                    : PolysciasThreeCushion.orValue(PolysciasInProgressSnapshot.stringToNumber(slot.data["jpaSl"] ?? ""), first)
                let sl = min(9, max(1, savedValue.isNaN ? first : savedValue))
                slot.data["jpaSl"] = numberText(sl)
                slot.value = String(Self.jpaTargets[Int(sl)] ?? 38)
            } else {
                slot.value = raceText(discipline, index, slot)
                if discipline == "8ball" || discipline == "9ball" || discipline == "10ball" {
                    slot.value = numberText(max(1, PolysciasThreeCushion.orValue(PolysciasInProgressSnapshot.stringToNumber(slot.value), .nan).nanTo(1)))
                }
            }
            slots[index] = slot
        }
    }

    private func initializePrimaryAfterEdit() { initializePrimary(force: true); refreshSelection() }

    /// `clearSelectedPlayersV1()` (delete all players / all data): both selections and names cleared, race values kept.
    private func clearAllSlots() { for index in 0...1 { slots[index].registeredId = nil; slots[index].name = "" } }

    private func clearSlots(registeredId id: String) {
        for index in 0...1 where slots[index].registeredId == id { slots[index].registeredId = nil; slots[index].name = "" }
        // SCORE-PO-REVIEW-20261130-2358 item 1: the emptied slot shows the discipline's kept / first Race to (it was set to 120 for every discipline).
        renderHomePreference()
    }

    /// `initializePrimaryMatchSetupV1({force})`.
    private func initializePrimary(force: Bool) {
        guard let primary = players().first(where: { $0["isPrimary"] == .bool(true) }), case .string(let id)? = primary["id"] else { return }
        let name = PolysciasMatchStart.playerName(PolysciasThreeCushion.jsStringOrEmpty(primary["name"]), slot: 1)
        if slots[0].registeredId == id { slots[0].name = name; return }
        if !force && slots[0].registeredId != nil { return }
        if slots[1].registeredId == id { swap(); return }
        slots[0].registeredId = id
        slots[0].name = name
    }

    /// final-ui-build18.js `refresh()`: invalid selections are dropped, the primary player fills slot 1, names follow the selected players.
    private func refreshSelection() {
        let all = players()
        let ids = Set(all.compactMap { item -> String? in if case .string(let id)? = item["id"] { return id }; return nil })
        for index in 0...1 where !(slots[index].registeredId.map(ids.contains) ?? false) { slots[index].registeredId = nil }
        if !all.isEmpty && slots[0].registeredId == nil { initializePrimary(force: true) }
        for index in 0...1 { slots[index].name = player(slots[index].registeredId).map { PolysciasThreeCushion.jsStringOrEmpty($0["name"]) } ?? "" }
    }

    func openSetup() {
        initializePrimary(force: true)
        refreshSelection()
        // applyInitialSecondPlayerV1(): once, when slot 2 is empty and slot 1 is not that player.
        if let id = initialSecondPlayerId {
            initialSecondPlayerId = nil
            if slots[1].registeredId == nil, slots[0].registeredId != id, let p = player(id) {
                slots[1].registeredId = id
                slots[1].name = PolysciasThreeCushion.jsStringOrEmpty(p["name"])
                if slots[1].value.isEmpty { slots[1].value = "120" }
            }
        }
        rebuildSetup()
        screen = .setup
    }

    private var startEnabled: Bool {
        let count = players().count
        guard count >= 2, let a = slots[0].registeredId, let b = slots[1].registeredId, player(a) != nil, player(b) != nil else { return false }
        return a != b
    }

    private func rebuildSetup() {
        refreshSelection()
        let all = players()
        let jpa = discipline == "jpa9"
        let label = jpa ? "Skill Level" : discipline == "threeCushion" ? t("p3.4746cc5f") : discipline == "straightPool" ? t("p3.eb93c951") : "Race to"
        func display(_ index: Int) -> String {
            let selected = player(slots[index].registeredId).map { PolysciasThreeCushion.jsStringOrEmpty($0["name"]) }
            if all.isEmpty { return t(index == 0 ? "p3.3552b640" : "p3.89901bee") }
            if all.count == 1 { return index == 0 ? (selected ?? PolysciasThreeCushion.jsStringOrEmpty(all[0]["name"])) : t("p3.89901bee") }
            return selected ?? t(index == 0 ? "p3.b3005c8a" : "p3.39bd0fa6")
        }
        let badge = [t("p3.873e0204"), t("p3.890ca109")]
        let setupPlayers: [PolysciasSetupPayload.Player] = (0...1).map { index in
            let slot = slots[index]
            let sl = Int(PolysciasThreeCushion.orValue(PolysciasInProgressSnapshot.stringToNumber(slot.data["jpaSl"] ?? ""), 5))
            let goal = Int(slot.value)
            return .init(slot: index + 1, badge: badge[index], name: slot.name, displayName: display(index), isEmpty: slot.name.isEmpty,
                         avatarSource: PolysciasNativeText.avatarSource(player(slot.registeredId)),
                         selectAccessibility: t(index == 0 ? "p3.cedaf537" : "p3.ac7d0859"), goalLabel: label,
                         goalDisplay: jpa ? "SL \(sl)" : (nonEmpty(slot.value) ?? "120"), goalValue: goal, jpaSkill: jpa ? sl : nil,
                         jpaTarget: jpa ? t("p3.05456e5f", ["p": String(Self.jpaTargets[sl] ?? 38)]) : nil,
                         goalAccessibility: jpa ? t(index == 0 ? "p3.eab7e00d" : "p3.1fa50854") : t("p3.10aac2a8", ["p": badge[index], "p2": label]))
        }
        var reason: String? = nil
        if !startEnabled && all.count >= 2 {
            let missing = (0...1).filter { slots[$0].name.isEmpty }
            if !missing.isEmpty { reason = t(missing.count == 2 ? "setupux.reason.both" : missing[0] == 0 ? "setupux.reason.p1" : "setupux.reason.p2") }
        }
        shotClock.reloadSettings()
        let clock = shotClock.settings
        let clockRow = PolysciasSetupPayload.ShotClock(title: t("shotclock.title"), subtitle: t("shotclock.supplement"), enabled: clock.enabled,
                                                       baseLabel: t("shotclock.baseTime"), extLabel: t("shotclock.extTime"), base: clock.base, ext: clock.ext,
                                                       unit: t("shotclock.sec"), bases: PolysciasShotClock.bases, exts: PolysciasShotClock.exts)
        setupPayload = .init(discipline: discipline, disciplineName: Self.disciplineNames[discipline] ?? "Rotation", players: setupPlayers, shotClock: clockRow,
                             startEnabled: startEnabled, reason: reason,
                             labels: .init(newMatch: "", back: t("p3.84d5e4af"), swap: t("p3.021ed989"), swapAccessibility: t("p3.f04dfe76"), start: t("p3.c3336e35"),
                                           raceTitle: t("p3.fff4ccb8"), otherOption: t("p3.7c2281ce"),
                                           customTitle: discipline == "threeCushion" ? t("p3.a9b376d6") : discipline == "straightPool" ? t("p3.46f2b91c") : t("p3.46c98663"),
                                           customPlaceholder: t("p3.db7b5766"), apply: t("p3.0f8e5b4d"), cancel: t("p3.269b0f92"),
                                           jpaTargetTemplate: t("p3.08034806", ["target": "\u{1}"])))
    }

    func setupBack() { screen = .home; refreshHome() }

    /// The setup card's shot clock row (`buildSetup`): switch and the two menus save at once and repaint the row.
    func shotClockToggle() { shotClock.toggleEnabled(); rebuildSetup() }
    func shotClockValue(_ kind: String, _ value: Int) {
        if kind == "base", PolysciasShotClock.bases.contains(value) { shotClock.setBase(value) }
        if kind == "ext", PolysciasShotClock.exts.contains(value) { shotClock.setExt(value) }
        rebuildSetup()
    }
    /// The match screen appearing / going away (`reconcile()`): show restores the same match's clock, hide pauses a running clock and stores it.
    private func shotClockScreenChanged(from old: Screen) {
        if screen == .game { shotClock.show(key: shotClockKey()) } else if old == .game { shotClock.hide() }
    }
    private func shotClockKey() -> String {
        guard let p = game?.payload else { return PolysciasShotClock.matchKey(startTime: "", player1: "", player2: "", title: "") }
        return PolysciasShotClock.matchKey(startTime: p.startTime, player1: p.players.first?.name ?? "", player2: p.players.count > 1 ? p.players[1].name : "", title: p.title)
    }

    /// `swapNewMatchPlayerCardsV1()`.
    func swap() {
        var a = slots[0], b = slots[1]
        (a.name, b.name) = (b.name, a.name)
        (a.value, b.value) = (b.value, a.value)
        // SCORE-PO-REVIEW-20261130-2358 item 1: the Race to of every discipline (and the JPA level) moves with its player, as shown and as
        // kept. An untouched slot moves its kept / first value; the old automatic 5 / 120 / 30 / 25 are no longer written.
        let jpaKnown = savedJPA9Skills.contains(where: { PolysciasThreeCushion.jsTruthy($0) }) || nonEmpty(a.data["jpaSl"]) != nil || nonEmpty(b.data["jpaSl"]) != nil
        if jpaKnown { (a.data["jpaSl"], b.data["jpaSl"]) = (jpaSkillText(1), jpaSkillText(0)) }
        var racesChanged = false
        for discipline in PolysciasRaceMemory.disciplines {
            guard let key = Self.raceDataKeys[discipline] else { continue }
            let left = raceText(discipline, 0, slots[0]), right = raceText(discipline, 1, slots[1])
            if nonEmpty(a.data[key]) != nil || nonEmpty(b.data[key]) != nil { (a.data[key], b.data[key]) = (right, left) }
            guard left != right, let l = Int(left), let r = Int(right) else { continue }
            savedRaces[discipline] = ["1": r, "2": l]
            racesChanged = true
        }
        (a.registeredId, b.registeredId) = (b.registeredId, a.registeredId)
        slots = [a, b]
        if jpaKnown { saveJPASkills() }
        if racesChanged { saveRaces() }
        if screen == .setup { rebuildSetup() }
    }

    private func saveJPASkills() {
        let first = Double(Self.jpaInitialSkill)
        let values = (0...1).map { PolysciasThreeCushion.orValue(PolysciasInProgressSnapshot.stringToNumber(jpaSkillText($0)), first) }
        savedJPA9Skills = values.map { .number($0) }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(J.object(["1": .number(values[0]), "2": .number(values[1])])) {
            try? store.setValue(String(decoding: data, as: UTF8.self), forKey: Self.jpaSkillKey)
        }
    }

    /// `applyRaceValueV1(value)` for a slot; returns the validation message for an invalid custom value.
    func race(slot: Int, value: String) -> String? {
        let index = slot == 2 ? 1 : 0
        if discipline == "jpa9" {
            let parsed = PolysciasInProgressSnapshot.stringToNumber(value)
            let sl = Int(min(9, max(1, parsed.isNaN ? 0 : parsed)))
            guard let target = Self.jpaTargets[sl] else { return nil }
            slots[index].data["jpaSl"] = String(sl)
            slots[index].value = String(target)
            saveJPASkills()
            rebuildSetup()
            return nil
        }
        let limit: (Double, Double) = discipline == "8ball" || discipline == "9ball" || discipline == "10ball" || discipline == "threeCushion" ? (1, 100) : (1, 1000)
        let parsed = PolysciasInProgressSnapshot.stringToNumber(value)
        guard parsed.isFinite, parsed.rounded(.towardZero) == parsed, parsed >= limit.0, parsed <= limit.1 else {
            return t("p3.6808639c", ["min": numberText(limit.0), "max": numberText(limit.1)])
        }
        let text = numberText(parsed)
        slots[index].value = text
        if discipline == "8ball" { slots[index].data["eightBallRace"] = text }
        if discipline == "9ball" { slots[index].data["nineBallRace"] = text }
        if discipline == "10ball" { slots[index].data["tenBallRace"] = text }
        if discipline == "threeCushion" { slots[index].data["threeCushionTarget"] = text }
        else if discipline == "straightPool" { slots[index].data["straightPoolTarget"] = text }
        else if discipline != "8ball" && discipline != "9ball" && discipline != "10ball" { slots[index].data["rotationRace"] = text }
        // SCORE-PO-REVIEW-20261130-2358 item 1: an applied value (preset or a valid "other") is kept for this discipline and slot.
        // Cancel and an invalid "other" never reach here, so they keep the previous value.
        if Self.raceDataKeys[discipline] != nil {
            savedRaces[discipline, default: [:]][String(index + 1)] = Int(parsed)
            saveRaces()
        }
        rebuildSetup()
        return nil
    }

    func openPicker(slot: Int) { pickerSlot = slot == 2 ? 2 : 1 }

    /// `selectRegisteredPlayer(id)`: a player already chosen for the other slot is not taken.
    func selectPlayer(_ id: String) {
        guard let slot = pickerSlot, let chosen = player(id) else { return }
        let index = slot - 1, other = 1 - index
        if slots[other].registeredId == id { return }
        slots[index].name = PolysciasMatchStart.playerName(PolysciasThreeCushion.jsStringOrEmpty(chosen["name"]), slot: slot)
        if slots[index].value.isEmpty { slots[index].value = "120" }
        slots[index].registeredId = id
        pickerSlot = nil
        rebuildSetup()
    }

    /// The selection list order (`renderPlayerLibrary` in selection mode): main player first, then the most recently used / updated / created.
    func pickerRows() -> [J] {
        func time(_ p: J) -> Double {
            for key in ["lastUsed", "updatedAt", "createdAt"] { let v = PolysciasThreeCushion.jsNumber(p[key]); if PolysciasThreeCushion.jsTruthy(p[key]) && !v.isNaN { return v } }
            return 0
        }
        return players().enumerated().sorted { a, b in
            let pa = a.element["isPrimary"] == .bool(true), pb = b.element["isPrimary"] == .bool(true)
            if pa != pb { return pa }
            let ta = time(a.element), tb = time(b.element)
            return ta != tb ? ta > tb : a.offset < b.offset
        }.map(\.element)
    }
    func slotRegisteredId(_ slot: Int) -> String? { slots[slot == 2 ? 1 : 0].registeredId }

    func start() {
        shotClock.pendingNew = true      // shotclock-v1.js: a capture listener on #startGameBtn marks the next show as a new match
        guard startEnabled else { openPicker(slot: players().isEmpty ? 1 : 2); return }
        let setup = PolysciasMatchSetup(gameType: Self.gameTypes[discipline] ?? "rotation", names: slots.map(\.name), registeredIds: slots.map(\.registeredId),
                                        raceValues: slots.map(\.value),
                                        jpaSkillLevels: slots.map { PolysciasThreeCushion.orValue(PolysciasInProgressSnapshot.stringToNumber(nonEmpty($0.data["jpaSl"]) ?? "5"), 5) })
        switch session.start(setup) {
        case .started: showGame()
        case .saveFailed: showGame(); game?.saveFailedMessage = saveFailureText
        case .invalidSetup(.invalidGoal(_, let min, let max)): alertText = t("p3.6808639c", ["min": numberText(min), "max": numberText(max)])
        default: alertText = saveFailureText
        }
    }

    // MARK: Game / result

    private func showGame() {
        let model = PolysciasNativeGameModel(session: session, catalog: catalog, language: language)
        model.flow = self
        game = model
        result = nil
        screen = .game
    }

    func gameCompleted() {
        guard let s = session.snapshot else { return }
        func text(_ v: J?) -> String { v.map { PolysciasThreeCushion.jsString($0) } ?? "" }
        let records = (try? PolysciasMatchRecord.readHistory(raw(PolysciasNativeMatchSession.historyKey))) ?? []
        let record = records.first { $0["id"] == session.lastCompletedRecordId.map { J.string($0) } }
        resultDetail = record.map { detailModel(for: $0, resultMode: true) }
        result = ResultInfo(names: [text(s["playerNames"]?["1"]), text(s["playerNames"]?["2"])], scores: [text(s["scores"]?["1"]), text(s["scores"]?["2"])],
                            winner: Int(PolysciasThreeCushion.jsNumber(record?["winner"])), endedAt: PolysciasThreeCushion.jsStringOrEmpty(record?["endedAt"]))
        screen = .result
    }

    func resultAction(_ action: String) {
        switch action {
        case "return":
            if session.returnPendingOnResult { retryReturn(); return }
            handleReturn(session.returnToGame())
        case "home", "rematch":
            guard session.leaveResult() else { showReturnFailure(); return }
            game = nil; result = nil; resultDetail = nil
            if action == "rematch" { openSetup() } else { screen = .home; refreshHome() }
        default: break
        }
    }

    private func handleReturn(_ outcome: PolysciasNativeMatchSession.StepOutcome) {
        switch outcome {
        case .saved:
            screen = .game; game?.refresh()
        case .saveFailed:
            if session.returnPendingOnResult { showReturnFailure() }                     // still on the result screen; OK retries the Return
            else if session.hasPendingWrite { screen = .game; game?.refresh(); game?.saveFailedMessage = saveFailureText } // review state adopted, its save retried from the board
            else { alertText = saveFailureText }                                         // nothing changed; Return can be tapped again
        default: break
        }
    }

    private func showReturnFailure() { alertRetriesReturn = session.returnPendingOnResult; alertText = saveFailureText }

    /// The result screen's retry of a pending Return: finishes it (history removal + review save + adoption) or shows the failure again.
    func retryReturn() {
        if session.retrySave() { alertText = nil; alertRetriesReturn = false; screen = .game; game?.refresh() } else { showReturnFailure() }
    }

    func alertDismissed() {
        alertText = nil
        if alertRetriesReturn { alertRetriesReturn = false; retryReturn() }
        if let then = alertThen { alertThen = nil; then() }
    }

    /// Back confirmed on the score screen (`requestBackToPlayerInfo`): the match ends without a record and Home returns.
    func backConfirmed() {
        guard session.endWithBack() else { game?.saveFailedMessage = saveFailureText; return }
        game = nil
        screen = .home
        refreshHome()
    }

    /// "中断する" on the match-start break screen (`interruptNewMatchFromBreakV3`): back to the setup screen.
    func breakInterrupted() {
        guard session.interruptNewMatchFromBreak() else { game?.saveFailedMessage = saveFailureText; return }
        game = nil
        refreshHome()
        openSetup()
    }

    /// The bottom tabs (Home / Players / History / Settings) and the setup screen's tab bar.
    func tab(_ id: String) {
        switch id {
        case "home": screen = .home; refreshHome()
        case "players", "player": screen = .players
        case "history": historyDiscipline = "all"; historyScroll = [:]; historyRenderLimit = nil; screen = .history
        case "settings": settingsScroll = 0; screen = .settings
        default: return
        }
        tabRevision += 1
        Task { await entitlement.refresh(); tabRevision += 1 }
    }

    func openEditor(_ id: String?) { editor = PolysciasPlayerEditorModel(flow: self, editingId: id) }
    func closeEditor() { editor = nil; tabRevision += 1 }

    /// After a save: the setup slots show the saved names and the main player (savePlayerEditor -> initializePrimaryMatchSetupV1).
    func playersChanged() {
        initializePrimaryAfterEdit()
        tabRevision += 1
    }

    /// deletePlayerByIdV1: a deleted player leaves the setup slots (name cleared, race 120).
    func playerDeleted(_ id: String) {
        clearSlots(registeredId: id)
        tabRevision += 1
    }

    func historyFilter(_ discipline: String) { historyDiscipline = discipline; historyRenderLimit = nil; tabRevision += 1 }

    func storedRecord(_ id: String) -> J? {
        let raw = (try? session.store.value(forKey: PolysciasNativeMatchSession.historyKey)) ?? nil
        return ((try? PolysciasMatchRecord.readHistory(raw)) ?? []).first { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id }
    }

    func detailModel(for record: J, resultMode: Bool) -> PolysciasMatchDetail.Model {
        let library = libraryPlayers()
        return PolysciasMatchDetail.model(record, resultMode: resultMode, language: language, catalog: catalog,
                                          avatarSource: { PolysciasPlayerLibrary.historicalAvatarSource($0, players: library) })
    }

    /// History "open" (`openMatchDetailV1(id)`): only an eligible record (Free: the newest 20) opens; an older one opens the Pro screen (G3C).
    func openDetail(_ id: String, from origin: DetailOrigin = .history) {
        let all = recordSummaries(withDate: false)
        let eligible = PolysciasRecordPolicy.eligibleRecords(all, isPro: entitlement.isPro)
        guard eligible.contains(where: { $0.recordIDString == id }), let record = storedRecord(id) else { return }
        detailRecordId = id
        detailOrigin = origin
        detailModel = detailModel(for: record, resultMode: false)
        detailShareVisible = PolysciasMatchSharing.canShow(record, resultMode: false, demoMode: (try? session.store.isDemoMode()) ?? true)
        detailScroll = 0; focusShareOnReturn = false; shareSender = nil
        if origin == .history { screen = .detail }
    }

    /// `cueScoreOpenImportedMatchDetailOnceV1(id)`: the just-imported match opens once even when the Free list would not include it.
    func openImportedDetailOnce(_ id: String) {
        guard let record = storedRecord(id) else { return }
        detailRecordId = id
        detailOrigin = .history
        detailModel = detailModel(for: record, resultMode: false)
        detailShareVisible = PolysciasMatchSharing.canShow(record, resultMode: false, demoMode: (try? session.store.isDemoMode()) ?? true)
        detailScroll = 0; focusShareOnReturn = false; shareSender = nil
        tabRevision += 1
        screen = .detail
    }

    /// The detail's share button (`bindShareAction` -> `prepareShare`): identity prepared, payload + QR built, identity stored + read back.
    func shareDetail() {
        guard let id = detailRecordId, let model = detailModel else { return }
        let store = session.store
        do {
            let prepared = try PolysciasMatchSharing.prepareShare(
                matchId: id, demoMode: (try? store.isDemoMode()) ?? true,
                readRecords: { try PolysciasBackup.readArray(store, PolysciasBackup.recordKey) },
                replaceRecords: { try store.setValue(try PolysciasBackup.encode(.array($0)), forKey: PolysciasBackup.recordKey) },
                uuid: { UUID().uuidString.lowercased() })
            let r = prepared.record
            func name(_ side: String, _ fallback: String) -> String { let v = r["players"]?[side]?["name"]; return PolysciasThreeCushion.jsTruthy(v) ? PolysciasThreeCushion.jsString(v!) : fallback }
            func score(_ side: String) -> String { let n = PolysciasThreeCushion.jsNumber(r["players"]?[side]?["score"]); return n.isFinite && n != 0 ? PolysciasInProgressSnapshot.jsNumberToString(n) : "0" }
            func goal(_ side: String) -> Double { let n = PolysciasThreeCushion.jsNumber(r["players"]?[side]?["goal"]); return n.isFinite ? n : 0 }
            let left = goal("1"), right = goal("2")
            func g(_ v: Double) -> String { v != 0 ? PolysciasInProgressSnapshot.jsNumberToString(v) : "—" }
            let labels = ["8ball": "8-Ball", "9ball": "9-Ball", "10ball": "10-Ball", "rotation": "Rotation", "straightPool": "14-1", "jpa9": "JPA 9-Ball", "threeCushion": "3C"]
            shareSender = PolysciasShareSender(disciplineLabel: labels[PolysciasMatchDetail.discipline(r)] ?? "Polyscias", icon: model.gameIcon, date: model.date, time: model.time,
                                               p1: name("1", "Player1"), p2: name("2", "Player2"), s1: score("1"), s2: score("2"),
                                               condition: "Race to \(g(left != 0 ? left : right))-\(g(right != 0 ? right : left))", qr: prepared.qr)
        } catch let e as PolysciasMatchSharing.Failure {
            toast = .init(title: t("p3.7c7e4e4f"), message: t(PolysciasMatchSharing.senderErrorKey(e.code)))
        } catch {
            toast = .init(title: t("p3.7c7e4e4f"), message: t("p3.330245d4"))
        }
    }
    /// The sender screen's back (`openMatchDetailV1(id, {restoreScrollTop, focusShareAction:true})`).
    func closeShare() { focusShareOnReturn = true; shareSender = nil }

    func closeDetail() {
        detailModel = nil; detailRecordId = nil
        if detailOrigin == .hub { detailOrigin = .history; renderHub(); refreshJourney(); return }
        screen = .history; tabRevision += 1
    }

    // MARK: Player hub

    func storedRecords() -> [J] {
        let raw = (try? session.store.value(forKey: PolysciasNativeMatchSession.historyKey)) ?? nil
        return (try? PolysciasMatchRecord.readHistory(raw)) ?? []
    }

    /// Players "Show info" (`openPlayerStats` -> `renderFormalPlayerDetailV1` -> the hub render).
    func openPlayerHub(_ id: String) {
        guard libraryPlayers().contains(where: { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id }) else { return }
        hubPlayerId = id
        renderHub()
        screen = .playerHub
    }

    func renderHub(discipline: String? = nil, tab: String? = nil) {
        guard let id = hubPlayerId, let player = libraryPlayers().first(where: { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id }) else { hubModel = nil; return }
        var state = hubStates[id] ?? ("9ball", "results")
        if let discipline { state.discipline = discipline }
        if let tab { state.tab = tab }
        hubStates[id] = state
        hubModel = PolysciasPlayerHub.model(player: player, records: storedRecords(), library: libraryPlayers(), discipline: state.discipline, tab: state.tab,
                                            isPro: entitlement.isPro, language: language, catalog: catalog)
    }

    func hubDiscipline(_ id: String) { renderHub(discipline: id) }

    /// Tabs; the Free plan's Analysis tab opens the Pro screen instead (monetization gate "analysis").
    func hubTab(_ key: String) {
        if key == "analysis" && !entitlement.isPro { openPro("analysis", replay: { [weak self] in self?.renderHub(tab: "analysis") }); return }
        renderHub(tab: key)
    }

    func hubBack() { journeyStack = []; hubModel = nil; hubPlayerId = nil; screen = .players; tabRevision += 1 }

    /// Bests (Pro) and recent matches open the match detail over the hub.
    func hubOpenMatch(_ id: String) { openDetail(id, from: .hub) }

    func hubLocked(_ attr: String) {
        if attr == "personalBest" { openPro("personalBest") } else { openPro("analysis", replay: { [weak self] in self?.renderHub(tab: "analysis") }) }
    }

    /// All matches (player match history), By opponent (Pro), Trends (Pro).
    func hubLink(_ key: String) {
        switch key {
        case "opponents" where !entitlement.isPro: openPro("opponents", replay: { [weak self] in self?.hubLink("opponents") })
        case "trends" where !entitlement.isPro: openPro("analysis", replay: { [weak self] in self?.hubLink("trends") })
        default:
            hubLinkTarget = key
            let page: JourneyPage? = key == "allMatches" ? journeyPage(history: nil) : key == "opponents" ? journeyRivals() : key == "trends" ? journeyTrends() : nil
            if let page { journeyScroll[journeyStack.count] = 0; journeyStack.append(page) }
        }
    }
    /// The last link requested from the hub (Debug digest).
    @Published var hubLinkTarget: String?

    /// Pages opened from the hub (Polyscias Player Journey v2.0 + trends), newest last; all stay alive so each keeps its scroll position.
    enum JourneyPage {
        case history(opponentKey: String?, model: PolysciasPlayerJourney.HistoryModel)
        case rivals(PolysciasPlayerJourney.RivalsModel)
        case trends(PolysciasPlayerJourney.TrendsModel)
    }
    @Published private(set) var journeyStack: [JourneyPage] = []
    /// Scroll offsets kept while a layer is not rendered: hub per player + tab, journey pages per stack index.
    private var hubScroll: [String: CGFloat] = [:]
    private var journeyScroll: [Int: CGFloat] = [:]
    /// History (per discipline filter) and Settings positions; reset when the tab is entered (openRecords / settingsBtn scroll to the top).
    var historyScroll: [String: CGFloat] = [:]
    /// Gate4 Review07: History's Load More count for the shown list (discipline + record count), kept while a match detail, the Pro screen or
    /// the receiver covers it; cleared with the tab entry and a filter change (the public limit restarts at 100 for a new filter).
    var historyRenderLimit: (key: String, limit: Int)?
    var settingsScroll: CGFloat = 0
    func hubScrollOffset(tab: String) -> CGFloat { hubScroll["\(hubPlayerId ?? "")|\(tab)"] ?? 0 }
    func hubScrolled(tab: String, offset: CGFloat) { hubScroll["\(hubPlayerId ?? "")|\(tab)"] = offset }
    func journeyOffset(_ index: Int) -> CGFloat { journeyScroll[index] ?? 0 }
    func journeyScrolled(_ index: Int, _ offset: CGFloat) { journeyScroll[index] = offset }
    /// The match detail is open over the hub / journey pages.
    var hubDetailOpen: Bool { detailOrigin == .hub && detailModel != nil }
    var hubCovered: Bool { !journeyStack.isEmpty || hubDetailOpen || proState != nil }
    private var hubDiscipline: String { hubPlayerId.flatMap { hubStates[$0]?.discipline } ?? "9ball" }
    private var hubPlayer: J? { hubPlayerId.flatMap { id in libraryPlayers().first { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id } } }

    private func journeyPage(history opponentKey: String?) -> JourneyPage? {
        guard let player = hubPlayer else { return nil }
        return .history(opponentKey: opponentKey, model: PolysciasPlayerJourney.history(player: player, records: storedRecords(), library: libraryPlayers(), isPro: entitlement.isPro,
                                                                                         discipline: hubDiscipline, opponentKey: opponentKey, language: language, catalog: catalog))
    }
    private func journeyRivals() -> JourneyPage? {
        guard let player = hubPlayer else { return nil }
        return .rivals(PolysciasPlayerJourney.rivals(player: player, records: storedRecords(), library: libraryPlayers(), isPro: entitlement.isPro, discipline: hubDiscipline, language: language, catalog: catalog))
    }
    private func journeyTrends() -> JourneyPage? {
        guard let player = hubPlayer else { return nil }
        return .trends(PolysciasPlayerJourney.trends(player: player, records: storedRecords(), isPro: entitlement.isPro, discipline: hubDiscipline, language: language, catalog: catalog))
    }

    /// The opponent row (`openOpponentHistory`).
    func journeyOpenRival(_ key: String) { if let page = journeyPage(history: key) { journeyScroll[journeyStack.count] = 0; journeyStack.append(page) } }
    /// A match row of a history page opens the match detail over it; Back returns to that page.
    func journeyOpenRow(_ id: String) { openDetail(id, from: .hub) }
    func journeyBack() {
        if !journeyStack.isEmpty { journeyScroll[journeyStack.count - 1] = nil; journeyStack.removeLast() }
        if journeyStack.isEmpty { renderHub() }
    }

    /// After a detail closes (a delete may have changed the records), every open page is rebuilt in place.
    private func refreshJourney() {
        journeyStack = journeyStack.compactMap { page in
            switch page {
            case .history(let key, _): return journeyPage(history: key)
            case .rivals: return journeyRivals()
            case .trends: return journeyTrends()
            }
        }
    }

    /// `deleteHistoricalRecordV35`: confirm p3.8eea43a0, destructive backup of that record, list without it, toast p3.64161d96.
    func requestDeleteDetail() {
        guard let id = detailRecordId, let record = storedRecord(id) else { return }
        func name(_ slot: String, _ fallback: String) -> String { PolysciasThreeCushion.jsTruthy(record["players"]?[slot]?["name"]) ? PolysciasThreeCushion.jsString(record["players"]![slot]!["name"]!) : fallback }
        detailDeleteConfirm = t("p3.8eea43a0", ["p1Name": name("1", "Player1"), "p2Name": name("2", "Player2")])
    }

    func confirmDeleteDetail() {
        detailDeleteConfirm = nil
        guard let id = detailRecordId else { return }
        let now = Date()
        do {
            _ = try PolysciasMatchRecord.deleteRecord(id: id, store: session.store, nowMillis: (now.timeIntervalSince1970 * 1000).rounded(.down), nowISO: PolysciasClock.isoString(now))
            closeDetail()
            toast = .init(title: t("p3.64161d96"), message: "")
        } catch {
            alertText = saveFailureText
        }
    }
}

private extension Double {
    func nanTo(_ value: Double) -> Double { isNaN ? value : self }
}

// MARK: - Views

struct PolysciasNativeFlowView: View {
    @ObservedObject var flow: PolysciasNativeFlowModel

    var body: some View {
        ZStack {
            PolysciasTheme.background.ignoresSafeArea()
            switch flow.screen {
            case .home:
                PolysciasHomeView(model: flow.homeModel, onDiscipline: { flow.tapDiscipline($0) }, onResume: { flow.resume() }, onTab: { flow.tab($0) })
            case .setup:
                if let payload = flow.setupPayload {
                    PolysciasMatchSetupView(payload: payload, tabLabels: flow.homeModel.snapshot.labels, onTab: { flow.tab($0) },
                                            onBack: { flow.setupBack() }, onSelectPlayer: { flow.openPicker(slot: $0) }, onSwap: { flow.swap() },
                                            onRace: { slot, value, done in done(flow.race(slot: slot, value: value)) },
                                            onShotClockToggle: { flow.shotClockToggle() }, onShotClockValue: { flow.shotClockValue($0, $1) }, onStart: { flow.start() })
                }
            case .game:
                if let game = flow.game { PolysciasNativeGameView(model: game) }
            case .result:
                if let model = flow.resultDetail {
                    PolysciasMatchDetailView(model: model, ballColors: flow.catalog.ballColors, onFooter: { flow.resultAction($0) })
                } else if let result = flow.result { PolysciasNativeResultView(flow: flow, result: result) }
            case .detail:
                if let model = flow.detailModel {
                    if flow.shareSender == nil {
                        PolysciasMatchDetailView(model: model, ballColors: flow.catalog.ballColors, onBack: { flow.closeDetail() }, onDelete: { flow.requestDeleteDetail() },
                                                 share: flow.detailShareVisible ? (flow.t("p3.0f340e08"), flow.t("p3.74d00f38")) : nil, onShare: { flow.shareDetail() },
                                                 savedOffset: flow.detailScroll, onScroll: { flow.detailScroll = $0 }, focusShare: flow.focusShareOnReturn)
                    }
                }
            case .players:
                let payload = flow.playersPayload()
                PolysciasPlayersView(payload: payload, records: payload.records ?? [], tabLabels: flow.homeModel.snapshot.labels, onTab: { flow.tab($0) },
                                     onOpen: { flow.openPlayerHub($0) }, onEdit: { flow.openEditor($0) }, onAdd: { flow.openEditor(nil) })
                    .id(flow.tabRevision)
            case .playerHub:
                // Only the top layer is rendered (Codex Continue Review07 / Review11: hidden layers stayed in the accessibility tree); scroll
                // positions live in the flow and are restored when a layer is shown again (the public screens keep scrollTop).
                ZStack {
                    if let model = flow.hubModel, !flow.hubCovered {
                        PolysciasPlayerHubView(model: model, backLabel: flow.t("p3.60a1005b"), tabLabels: flow.homeModel.snapshot.labels,
                                               onBack: { flow.hubBack() }, onDiscipline: { flow.hubDiscipline($0) }, onTab: { flow.hubTab($0) },
                                               onMatch: { flow.hubOpenMatch($0) }, onLocked: { flow.hubLocked($0) }, onLink: { flow.hubLink($0) },
                                               onTabBar: { flow.tab($0) }, covered: false,
                                               savedOffset: { flow.hubScrollOffset(tab: $0) }, onScroll: { flow.hubScrolled(tab: $0, offset: $1) })
                            .id(flow.hubPlayerId ?? "")
                    }
                    if let page = flow.journeyStack.last, !flow.hubDetailOpen, flow.proState == nil {
                        let index = flow.journeyStack.count - 1
                        Group {
                            switch page {
                            case .history(let key, let model):
                                PolysciasJourneyHistoryView(model: model, opponentFixed: key != nil, onBack: { flow.journeyBack() }, onRow: { flow.journeyOpenRow($0) },
                                                            saved: flow.journeyOffset(index), onScroll: { flow.journeyScrolled(index, $0) })
                            case .rivals(let model):
                                PolysciasJourneyRivalsView(model: model, onBack: { flow.journeyBack() }, onRow: { flow.journeyOpenRival($0) },
                                                           saved: flow.journeyOffset(index), onScroll: { flow.journeyScrolled(index, $0) })
                            case .trends(let model):
                                PolysciasTrendsView(model: model, onBack: { flow.journeyBack() }, saved: flow.journeyOffset(index), onScroll: { flow.journeyScrolled(index, $0) })
                            }
                        }
                        .id("journey-\(index)")
                    }
                    if flow.detailOrigin == .hub, let model = flow.detailModel, flow.proState == nil {
                        if flow.shareSender == nil {
                            PolysciasMatchDetailView(model: model, ballColors: flow.catalog.ballColors, onBack: { flow.closeDetail() }, onDelete: { flow.requestDeleteDetail() },
                                                     share: flow.detailShareVisible ? (flow.t("p3.0f340e08"), flow.t("p3.74d00f38")) : nil, onShare: { flow.shareDetail() },
                                                     savedOffset: flow.detailScroll, onScroll: { flow.detailScroll = $0 }, focusShare: flow.focusShareOnReturn)
                        }
                    }
                }
            case .history:
                let payload = flow.historyPayload()
                if flow.proState == nil && !flow.sharingCovered {
                PolysciasHistoryView(payload: payload, records: payload.records ?? [], tabLabels: flow.homeModel.snapshot.labels, onTab: { flow.tab($0) },
                                     onFilter: { flow.historyFilter($0) }, onOpen: { flow.openDetail($0) }, onReceive: { flow.sharing.openReceiver() }, onProLimit: { flow.openPro("historyLimit") },
                                     savedOffset: flow.historyScroll[flow.historyDiscipline] ?? 0, onScroll: { flow.historyScroll[flow.historyDiscipline] = $0 },
                                     savedRenderLimit: flow.historyRenderLimit, onRenderLimit: { flow.historyRenderLimit = (key: $0, limit: $1) })
                    .id(flow.tabRevision)
                }
            case .settings:
                if let target = flow.settingsTarget, ["export", "restore", "delete", "language"].contains(target) {
                    if flow.proState == nil { PolysciasSettingsSuiteView(flow: flow, target: target) }
                } else {
                    // Not rendered under the Pro screen, About or a legal page (only the top layer is in the accessibility tree).
                    if flow.proState == nil && flow.settingsTarget == nil {
                        PolysciasSettingsView(payload: flow.settingsPayload(), tabLabels: flow.homeModel.snapshot.labels, onTab: { flow.tab($0) }, onAction: { flow.settingsAction($0) },
                                              savedOffset: flow.settingsScroll, onScroll: { flow.settingsScroll = $0 })
                            .id(flow.tabRevision)
                    }
                    if flow.settingsTarget == "about" {
                        PolysciasAboutView(closeLabel: flow.t("p3.3da5c185")) { flow.closeSettingsTarget() }.zIndex(10)
                    }
                    if let page = flow.settingsTarget, ["terms", "privacy"].contains(page) {
                        PolysciasLegalView(page: page, note: flow.language != "ja" ? flow.t("p3.61b05c7d") : nil) { flow.closeSettingsTarget() }.zIndex(10)
                    }
                }
            }
            if let sender = flow.shareSender {
                PolysciasShareSenderView(info: sender, t: { flow.t($0) }, onBack: { flow.closeShare() }).zIndex(1500)
            }
            PolysciasSharingLayer(model: flow.sharing).zIndex(1600)
            if let pro = flow.proState {
                PolysciasProView(entitlement: flow.entitlement, state: pro, t: { flow.t($0) }, onBack: { flow.closePro() }, onBuy: { flow.proBuy() }, onRestore: { flow.proRestore() })
                    .zIndex(2000)
            }
            if let notice = flow.deleteNotice {
                VStack { PolysciasDeleteNoticeView(notice: notice, closeLabel: flow.t("p3.43e98a67")) { flow.deleteNotice = nil }; Spacer() }
            }
            if let toast = flow.toast {
                VStack { PolysciasToastView(toast: toast).padding(.top, 18).onTapGesture { flow.toast = nil }; Spacer() }
                    .onAppear { DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { flow.toast = nil } }
            }
        }
        .preferredColorScheme(.light)
        .fullScreenCover(isPresented: Binding(get: { flow.editor != nil }, set: { if !$0 { flow.editor = nil } })) {
            if let editor = flow.editor { PolysciasPlayerEditorView(model: editor) }
        }
        .sheet(isPresented: Binding(get: { flow.pickerSlot != nil }, set: { if !$0 { flow.pickerSlot = nil } })) {
            PolysciasPlayerSelectionView(flow: flow)
        }
        .confirmationDialog(flow.t("home.inProgress.title"), isPresented: Binding(get: { flow.choiceDiscipline != nil }, set: { if !$0 { flow.choiceDiscipline = nil } }), titleVisibility: .visible) {
            Button(flow.t("home.inProgress.resume")) { flow.choice("resume") }
            Button(flow.t("home.inProgress.new")) { flow.choice("new") }
            Button(flow.t("home.inProgress.cancel"), role: .cancel) { flow.choice("cancel") }
        } message: {
            Text(flow.t("home.inProgress.body"))
        }
        .background(Color.clear.alert(flow.confirmRequest?.message ?? "", isPresented: Binding(get: { flow.confirmRequest != nil }, set: { shown in
            if !shown { DispatchQueue.main.async { flow.confirmRequest = nil } }   // outside the view update
        })) {
            Button(flow.t("p3.269b0f92"), role: .cancel) { let r = flow.confirmRequest; DispatchQueue.main.async { flow.confirmRequest = nil; r?.onCancel() } }
            Button("OK") { let r = flow.confirmRequest; DispatchQueue.main.async { flow.confirmRequest = nil; r?.onOK() } }
        })
        .alert(flow.detailDeleteConfirm ?? "", isPresented: Binding(get: { flow.detailDeleteConfirm != nil }, set: { if !$0 { flow.detailDeleteConfirm = nil } })) {
            Button(flow.t("p3.269b0f92"), role: .cancel) { flow.detailDeleteConfirm = nil }
            Button("OK") { flow.confirmDeleteDetail() }
        }
        .alert(flow.alertText ?? "", isPresented: Binding(get: { flow.alertText != nil }, set: { if !$0 && flow.alertText != nil { flow.alertDismissed() } })) {
            Button("OK") { flow.alertDismissed() }
        }
        .accessibilityIdentifier("polyscias.native.flow.\(String(describing: flow.screen))")
    }
}

/// The player selection list (`renderPlayerLibrary` selection mode): main badge, "selected for Player n" / "currently selected", memo, last used.
struct PolysciasPlayerSelectionView: View {
    @ObservedObject var flow: PolysciasNativeFlowModel
    @State private var query = ""

    var body: some View {
        let slot = flow.pickerSlot ?? 1
        let otherSlot = slot == 1 ? 2 : 1
        let rows = flow.pickerRows().filter { row in
            query.isEmpty || PolysciasThreeCushion.jsStringOrEmpty(row["name"]).lowercased().contains(query.lowercased())
        }
        NavigationView {
            List {
                if rows.isEmpty {
                    Text(query.isEmpty ? flow.t("player.empty.line1") + "\n" + flow.t("player.empty.line2") : flow.t("player.empty.noMatch"))
                        .font(.footnote).foregroundColor(PolysciasTheme.secondary)
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let id = PolysciasThreeCushion.jsStringOrEmpty(row["id"])
                    let name = PolysciasThreeCushion.jsStringOrEmpty(row["name"])
                    let usedByOther = flow.slotRegisteredId(otherSlot) == id
                    let selectedHere = flow.slotRegisteredId(slot) == id
                    Button { flow.selectPlayer(id) } label: {
                        HStack(spacing: 12) {
                            PolysciasAvatarView(source: PolysciasNativeText.avatarSource(row), size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(name).font(.system(size: 15, weight: .bold)).foregroundColor(PolysciasTheme.ink)
                                    if row["isPrimary"] == .bool(true) { Text(flow.t("p3.2a865a63")).font(.system(size: 10, weight: .heavy)).foregroundColor(PolysciasTheme.secondary) }
                                    if usedByOther { Text(flow.t("p3.2fe1b07e", ["otherPlayer": String(otherSlot)])).font(.system(size: 11)).foregroundColor(PolysciasTheme.secondary) }
                                    else if selectedHere { Text(flow.t("p3.9370be60")).font(.system(size: 11)).foregroundColor(PolysciasTheme.secondary) }
                                }
                                if case .string(let memo)? = row["memo"], !memo.isEmpty { Text(memo).font(.system(size: 12)).foregroundColor(PolysciasTheme.secondary) }
                                Text(flow.t("p3.0cd1f195", ["p": lastUsed(row)])).font(.system(size: 11)).foregroundColor(PolysciasTheme.secondary)
                            }
                        }
                    }
                    .disabled(usedByOther)
                    .accessibilityLabel(name + (usedByOther ? flow.t("p3.721b96e3", ["otherPlayer": String(otherSlot)]) : selectedHere ? flow.t("p3.e0af4259") : flow.t("p3.21a0bf69")))
                    .accessibilityIdentifier("polyscias.select.player.\(id)")
                }
            }
            .searchable(text: $query, prompt: flow.t("player.search.selection"))
            .navigationTitle(flow.t("p3.71b0ec4b"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(flow.t("p3.269b0f92")) { flow.pickerSlot = nil } } }
        }
    }

    /// `formatLastUsed(value)`.
    private func lastUsed(_ row: PolysciasJSONValue) -> String {
        guard PolysciasThreeCushion.jsTruthy(row["lastUsed"]) else { return flow.t("p3.13cec835") }
        let ms = PolysciasThreeCushion.jsNumber(row["lastUsed"])
        guard ms.isFinite else { return flow.t("p3.13cec835") }
        return PolysciasNativeText.ymdhm(Date(timeIntervalSince1970: ms / 1000), language: flow.language)
    }
}

/// Minimal result screen (Gate2): title, final scores and the three actions of the public result screen. The full match detail (date and
/// duration rows, progress chart, stat cards, analysis) is Gate3.
struct PolysciasNativeResultView: View {
    @ObservedObject var flow: PolysciasNativeFlowModel
    let result: PolysciasNativeFlowModel.ResultInfo

    var body: some View {
        VStack(spacing: 18) {
            Text(flow.t("p3.2e5ce8d5")).font(.system(size: 22, weight: .heavy)).foregroundColor(PolysciasTheme.ink).accessibilityAddTraits(.isHeader).padding(.top, 36)
            HStack(spacing: 10) {
                card(1)
                Text("−").font(.system(size: 20, weight: .bold)).foregroundColor(PolysciasTheme.secondary).accessibilityHidden(true)
                card(2)
            }
            .padding(.horizontal, 16)
            Spacer()
            VStack(spacing: 10) {
                Button { flow.resultAction("return") } label: {
                    Label(flow.t("p3.9439fa2a"), systemImage: "arrow.left").font(.system(size: 16, weight: .heavy)).frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundColor(.white).background(PolysciasTheme.ink).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .accessibilityIdentifier("polyscias.result.return")
                HStack(spacing: 10) {
                    secondary(flow.t("p3.84d5e4af"), "house", "home")
                    secondary(flow.t("p3.da5c094b"), "arrow.clockwise", "rematch")
                }
                Text(flow.t("p3.925e7901")).font(.system(size: 11)).foregroundColor(PolysciasTheme.secondary).multilineTextAlignment(.center).padding(.top, 4)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .accessibilityIdentifier("polyscias.result")
    }

    private func card(_ slot: Int) -> some View {
        VStack(spacing: 6) {
            Text(result.names[slot - 1]).font(.system(size: 14, weight: .heavy)).foregroundColor(PolysciasTheme.ink).lineLimit(1)
            Text(result.scores[slot - 1]).font(.system(size: 48, weight: .heavy, design: .rounded)).foregroundColor(PolysciasTheme.ink).monospacedDigit()
        }
        .frame(maxWidth: .infinity, minHeight: 120)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(result.winner == slot ? PolysciasTheme.gold : PolysciasTheme.cardLine, lineWidth: result.winner == slot ? 2 : 1))
        .accessibilityElement(children: .combine)
    }

    private func secondary(_ title: String, _ icon: String, _ action: String) -> some View {
        Button { flow.resultAction(action) } label: {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .bold)).frame(maxWidth: .infinity, minHeight: 48)
                .foregroundColor(PolysciasTheme.ink).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(PolysciasTheme.cardLine, lineWidth: 1))
        }
        .accessibilityIdentifier("polyscias.result.\(action)")
    }
}
