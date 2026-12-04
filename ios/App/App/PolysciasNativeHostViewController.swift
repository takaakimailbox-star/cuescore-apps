import SwiftUI
import UIKit

// Polyscias full-native Gate1 (2026-11-25): native launch path.
//
// The app no longer starts the Capacitor Web engine. On launch it first runs the one-way migration of the Build99 Web storage
// into the native store (PolysciasLegacyMigration), and only a committed native store is used afterwards.
// Gate1 scope: migration and native persistence. The daily screens are wired to the native store in Gate2/Gate3; until then this
// controller shows an interim native status screen (not product UI, English-only, flagged in the Gate1 report).

@objc(PolysciasNativeHostViewController)
final class PolysciasNativeHostViewController: UIViewController {
    private let model = PolysciasLaunchModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let host = UIHostingController(rootView: PolysciasLaunchView(model: model))
        host.view.translatesAutoresizingMaskIntoConstraints = false
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        model.start()
    }
}

enum PolysciasNativeLocation {
    /// Application Support/Polyscias/native-v1 (backed up with the device like the old WebKit data).
    static func root() throws -> URL {
        let base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        return base.appendingPathComponent("Polyscias", isDirectory: true).appendingPathComponent("native-v1", isDirectory: true)
    }
}

@MainActor
final class PolysciasLaunchModel: ObservableObject {
    enum Phase: Equatable {
        case migrating
        case ready(summary: String)
        case failed(reason: String)
    }
    @Published private(set) var phase: Phase = .migrating
    /// Gate2 resume: the native match flow (Home -> setup -> score board -> result), shown after the migration is committed.
    @Published private(set) var flow: PolysciasNativeFlowModel?
    private var running = false

    func start() {
        guard !running else { return }
        running = true
        phase = .migrating
        Task { await run() }
    }

    func retry() { start() }

    private func run() async {
        defer { running = false }
        let root: URL
        do { root = try PolysciasNativeLocation.root() } catch {
            phase = .failed(reason: "Application Support unavailable: \(error)")
            return
        }
        let migration = PolysciasLegacyMigration(root: root, io: PolysciasLaunchModel.makeIO())
        let outcome = await migration.run(reader: PolysciasLegacyWebStoreReader(), presenceProbe: { await PolysciasLegacyWebReadSession.observePresence() })
        PolysciasLaunchModel.exportForVerification(outcome: outcome, migration: migration)
        switch outcome {
        case .migrated, .freshInstall, .alreadyCommitted:
            phase = .ready(summary: PolysciasLaunchModel.summary(outcome: outcome, store: migration.store))
            openNativeMatch(root: root)
        case .failed(let failure):
            phase = .failed(reason: String(describing: failure))
        }
    }

    /// Gate2: the native flow over the committed store. Home shows the saved match as the resume card (renderInProgressHomeCardV1); the match
    /// is restored only from the card or the in-progress choice, as in the public app.
    private var nativeRoot: URL?
    /// The public `location.reload()` after a restore or a language change: a new store / session / flow from disk (as a fresh launch).
    func reload() { if let root = nativeRoot { openNativeMatch(root: root) } }

    private func openNativeMatch(root: URL) {
        nativeRoot = root
        let store = PolysciasNativeStore(root: root.appendingPathComponent("store", isDirectory: true), io: PolysciasLaunchModel.makeSessionIO())
        let session = PolysciasNativeMatchSession(store: store, clock: PolysciasLaunchModel.verificationClock())
        var result: [String: Any] = [:]
        guard let catalogURL = Bundle.main.url(forResource: "PolysciasCatalog", withExtension: "json"),
              let data = try? Data(contentsOf: catalogURL), let catalog = try? PolysciasCatalog.load(data) else {
            result["load"] = "catalog missing"
            PolysciasLaunchModel.exportGate2(result)
            return
        }
#if DEBUG
        // Gate3 verification only: POLYSCIAS_G3_SEED = a synthetic {players, records} JSON written as one store transaction before boot.
        if let path = ProcessInfo.processInfo.environment["POLYSCIAS_G3_SEED"], let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
           let seed = try? PolysciasJSONText.decode(String(decoding: data, as: UTF8.self)),
           let players = seed["players"].flatMap({ try? PolysciasBackup.encode($0) }), let records = seed["records"].flatMap({ try? PolysciasBackup.encode($0) }) {
            try? store.setValues([(key: PolysciasBackup.playerKey, value: players), (key: PolysciasBackup.recordKey, value: records)])
        }
#endif
        let language = PolysciasLaunchModel.language(store: store)
        let model = PolysciasNativeFlowModel(session: session, catalog: catalog, language: language)
        model.onReload = { [weak self] in self?.reload() }
        let loaded = model.boot()
        flow = model
        result["load"] = String(describing: loaded)
        result["language"] = language
        result["afterLoad"] = PolysciasLaunchModel.digest(session)
        PolysciasLaunchModel.runVerificationOperations(model, into: &result)
        PolysciasLaunchModel.exportGate2(result)
    }

    /// The shipped language rules, in short: the saved choice (cueScore.language.v1) if it is one of the three, otherwise the device language.
    /// i18n-v1.js resolve(): the saved preference (ja / en / zh-Hans), else the device languages in order (Traditional Chinese first or no
    /// supported language -> ja). Gate3 G3C: replaces the shorter Gate2 rule (zh-Hant first and other languages now follow the public rule).
    static func language(store: PolysciasNativeStore) -> String {
        PolysciasLanguage.resolve(stored: (try? store.value(forKey: PolysciasLanguage.storageKey)) ?? nil, deviceLanguages: Locale.preferredLanguages)
    }

    static func digest(_ session: PolysciasNativeMatchSession) -> [String: Any] {
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys] // r2: stable key order, so equal states give equal digests
        guard let snapshot = session.snapshot, let data = try? encoder.encode(PolysciasJSONValue.object(snapshot)) else { return [:] }
        let scores = snapshot["scores"].flatMap { try? JSONEncoder().encode($0) }.flatMap { String(data: $0, encoding: .utf8) } ?? ""
        var out: [String: Any] = [:]
#if DEBUG
        if ProcessInfo.processInfo.environment["POLYSCIAS_G2_FULLSTATE"] == "1", let text = String(data: data, encoding: .utf8) { out["state"] = text } // synthetic data only
#endif
        out["reviewMode"] = snapshot["reviewMode"] == .bool(true); out["gameEnded"] = snapshot["gameEnded"] == .bool(true)
        out["recordSaved"] = snapshot["currentGameRecordSaved"] == .bool(true)
        return out.merging(["stateSha256": PolysciasDigest.sha256Hex(data), "undoDepth": session.undoDepth, "scores": scores,
                "events": { if case .array(let a)? = snapshot["commonEventsV7"] { return a.count }; return -1 }()]) { first, _ in first }
    }

    private static func makeSessionIO() -> PolysciasFileIO {
#if DEBUG
        if let spec = ProcessInfo.processInfo.environment["POLYSCIAS_G2_FAULT"], !spec.isEmpty { return PolysciasVerificationFaultIO(spec: spec) }
#endif
        return PolysciasDiskIO()
    }

    /// Simulator verification only: a fixed clock (POLYSCIAS_G2_CLOCK = ISO time, advanced 1 ms per read) so runs can be compared.
    private static func verificationClock() -> () -> Date {
#if DEBUG
        if let text = ProcessInfo.processInfo.environment["POLYSCIAS_G2_CLOCK"], let start = ISO8601DateFormatter.polyscias.date(from: text) {
            var tick = 0.0
            return { tick += 0.001; return start.addingTimeInterval(tick) }
        }
#endif
        return Date.init
    }

    /// Simulator verification only (Debug + POLYSCIAS_G2_OPS="home:discipline:rotation,setup:player:2:p_x,setup:start,pocket:3,..."): the same
    /// flow / board calls the taps make, one step at a time, with a digest of the session and the store after each step.
    private static func runVerificationOperations(_ flow: PolysciasNativeFlowModel, into result: inout [String: Any]) {
#if DEBUG
        guard let spec = ProcessInfo.processInfo.environment["POLYSCIAS_G2_OPS"], !spec.isEmpty else { return }
        var steps: [[String: Any]] = []
        for op in spec.split(separator: ",").map(String.init) {
            let parts = op.split(separator: ":").map(String.init)
            let start = Date()
            let game = flow.game
            switch parts[0] {
            case "home": if parts.count > 1 && parts[1] == "resume" { flow.resume() } else if parts.count > 2 { flow.tapDiscipline(parts[2]) }
            case "choice": flow.choice(parts.count > 1 ? parts[1] : "cancel")
            case "setup":
                switch parts.count > 1 ? parts[1] : "" {
                case "player": if parts.count > 3 { flow.openPicker(slot: Int(parts[2]) ?? 2); flow.selectPlayer(parts[3]) }
                case "race": if parts.count > 3 { _ = flow.race(slot: Int(parts[2]) ?? 1, value: parts[3]) }
                case "swap": flow.swap()
                case "start": flow.start()
                case "back": flow.setupBack()
                default: break
                }
            case "pocket": game?.perform(.pocket(Int(parts.count > 1 ? parts[1] : "1") ?? 1))
            case "action": if parts.count > 1 { game?.action(parts[1]) }
            case "break": if parts.count > 1 { game?.breakControl(parts[1], parts.count > 2 ? Int(parts[2]) : nil) }
            case "dialog": game?.confirmDialog(parts.count > 1 && parts[1] == "ok")
            case "result": if parts.count > 1 { flow.resultAction(parts[1]) }
            case "retry": game?.retrySave()
            // Gate3 G3A: tabs / player editor / history filter (the same calls the taps make).
            case "tab": if parts.count > 1 { flow.tab(parts[1]) }
            case "history":
                if parts.count > 2, parts[1] == "filter" { flow.historyFilter(parts[2]) }
                if parts.count > 2, parts[1] == "open" { flow.openDetail(parts[2...].joined(separator: ":")) }
            case "detail":
                switch parts.count > 1 ? parts[1] : "" {
                case "back": flow.closeDetail()
                case "delete": flow.requestDeleteDetail()
                case "deleteConfirm": flow.confirmDeleteDetail()
                default: break
                }
            // Gate3 G3B: player hub (open / discipline / tab / match / locked / link / back).
            case "hub":
                let sub = parts.count > 1 ? parts[1] : "", arg = parts.count > 2 ? parts[2...].joined(separator: ":") : ""
                switch sub {
                case "open": flow.openPlayerHub(arg)
                case "discipline": flow.hubDiscipline(arg)
                case "tab": flow.hubTab(arg)
                case "match": flow.hubOpenMatch(arg)
                case "locked": flow.hubLocked(arg)
                case "link": flow.hubLink(arg)
                case "back": flow.hubBack()
                default: break
                }
            // Gate3 G3C: Pro screen and Settings rows (the same calls the taps make).
            case "pro":
                let sub = parts.count > 1 ? parts[1] : "", arg = parts.count > 2 ? parts[2] : ""
                switch sub {
                case "open": flow.openPro(arg)
                case "buy": flow.proBuy()
                case "restore": flow.proRestore()
                case "back": flow.closePro()
                default: break
                }
            case "settings": if parts.count > 1 { flow.settingsAction(parts[1]) }
            case "journey":
                let sub = parts.count > 1 ? parts[1] : "", arg = parts.count > 2 ? parts[2...].joined(separator: ":") : ""
                switch sub {
                case "back": flow.journeyBack()
                case "rival": flow.journeyOpenRival(arg)
                case "row": flow.journeyOpenRow(arg)
                default: break
                }
            case "editor":
                let sub = parts.count > 1 ? parts[1] : ""
                let value = parts.count > 2 ? parts[2...].joined(separator: ":") : ""
                switch sub {
                case "add": flow.openEditor(nil)
                case "edit": flow.openEditor(value)
                case "name": flow.editor?.name = value
                case "memo": flow.editor?.memo = value
                case "primary": flow.editor?.isPrimary = value == "1"
                case "avatar": flow.editor?.avatar = PolysciasPlayerLibrary.normalizeAvatar(.object(["type": .string("preset"), "id": .string(value)]))
                case "save": flow.editor?.save()
                case "confirm": flow.editor?.save(confirmed: true)
                case "delete": flow.editor?.requestDelete()
                case "deleteConfirm": flow.editor?.confirmDelete()
                case "close": flow.closeEditor()
                default: break
                }
            default: break
            }
            var step: [String: Any] = ["op": op, "ms": Date().timeIntervalSince(start) * 1000, "screen": String(describing: flow.screen),
                                       "after": digest(flow.session), "saveFailed": flow.game?.saveFailedMessage != nil,
                                       "dialog": flow.game?.dialog.map { String(describing: $0) } ?? "", "alert": flow.alertText ?? ""]
            step["store"] = storeDigest(flow.session.store)
            step["players"] = flow.libraryPlayers().map { "\(PolysciasThreeCushion.jsStringOrEmpty($0["id"]))|\(PolysciasThreeCushion.jsStringOrEmpty($0["name"]))|\($0["isPrimary"] == .bool(true) ? "main" : "")" }
            step["editor"] = flow.editor.map { ["open": true, "confirming": $0.confirming, "toast": $0.toast?.message ?? "", "notice": $0.notice?.message ?? "", "deleteConfirm": $0.deleteConfirm] } ?? ["open": false]
            step["flowToast"] = flow.toast?.title ?? (flow.deleteNotice?.title ?? "")
            step["detail"] = flow.detailModel.map { "\($0.title)|\($0.p1.name) \($0.p1.score)-\($0.p2.score) \($0.p2.name)|rows \($0.summary.count)|chart \($0.chart != nil)|history \($0.history.count)" } ?? (flow.resultDetail.map { "result:\($0.title)|\($0.p1.score)-\($0.p2.score)" } ?? "")
            step["detailConfirm"] = flow.detailDeleteConfirm ?? ""
            step["hub"] = flow.hubModel.map { m in
                let d = m.disciplines.first { $0.selected }?.id ?? "", t = m.tabs.first { $0.selected }?.key ?? ""
                return "\(m.name)|\(d)|\(t)|summary \(m.summary.map { $0.value }.joined(separator: ","))|bests \(m.bests.count)|matches \(m.matches.count)|locked \(m.locked.map { $0.attr }.joined(separator: ","))|links \(m.links.map { $0.key }.joined(separator: ","))|now \(m.now?.status ?? "")"
            } ?? ""
            step["proGate"] = flow.proState.map { "\($0.source)|\($0.status)|busy \($0.busy)" } ?? ""
            step["entitlement"] = "\(flow.entitlement.status)|\(flow.entitlement.productState)"
            step["settingsTarget"] = flow.settingsTarget ?? ""
            step["hubLink"] = flow.hubLinkTarget ?? ""
            step["journey"] = flow.journeyStack.map { page -> String in
                switch page {
                case .history(let key, let m): return "history[\(key ?? "")]:\(m.title)|\(m.summary.map { $0.value }.joined(separator: ","))|rows \(m.groups.reduce(0) { $0 + $1.rows.count })"
                case .rivals(let m): return "rivals:\(m.rows.map { $0.key }.joined(separator: ","))"
                case .trends(let m): return "trends:\(m.title)|cards \(m.cards.count)"
                }
            }.joined(separator: " > ")
            step["detailOrigin"] = flow.detailOrigin == .hub ? "hub" : "history"
            if let payload = flow.setupPayload, flow.screen == .setup {
                step["setup"] = ["startEnabled": payload.startEnabled, "players": payload.players.map { "\($0.name)|\($0.goalDisplay)" }, "reason": payload.reason ?? ""]
            }
            steps.append(step)
        }
        result["steps"] = steps
#endif
    }

    /// Verification digest of the store (Debug only): history count / last record id, the native key's phase, the Build99 raw save's hash.
    static func storeDigest(_ store: PolysciasNativeStore) -> [String: Any] {
        var out: [String: Any] = [:]
        let history = (try? PolysciasMatchRecord.readHistory((try? store.value(forKey: PolysciasNativeMatchSession.historyKey)) ?? nil)) ?? []
        out["historyCount"] = history.count
        out["historyLastId"] = history.last.map { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) } ?? ""
        if let native = (try? store.value(forKey: PolysciasNativeMatchSession.nativeKey)) ?? nil {
            if native.contains("polyscias.native.match-lifecycle"), let data = native.data(using: .utf8),
               let value = try? JSONDecoder().decode(PolysciasJSONValue.self, from: data) {
                out["native"] = "\(PolysciasThreeCushion.jsStringOrEmpty(value["phase"])):\(PolysciasThreeCushion.jsStringOrEmpty(value["reason"]))"
            } else { out["native"] = "archive:\(native.utf8.count)" }
        } else { out["native"] = "absent" }
        if let legacy = (try? store.value(forKey: PolysciasNativeMatchSession.legacyKey)) ?? nil { out["legacySha256"] = PolysciasDigest.sha256Hex(Data(legacy.utf8)) }
        return out
    }

    private static func exportGate2(_ result: [String: Any]) {
#if DEBUG
        guard ProcessInfo.processInfo.environment["POLYSCIAS_G2_EXPORT"] == "1",
              let documents = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true),
              let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted]) else { return }
        let label = ProcessInfo.processInfo.environment["POLYSCIAS_G2_LABEL"] ?? "run"
        try? data.write(to: documents.appendingPathComponent("polyscias-g2-result-\(label).json"), options: .atomic)
#endif
    }

    private static func summary(outcome: PolysciasMigrationOutcome, store: PolysciasNativeStore) -> String {
        let keys = (try? store.allKeys().count) ?? -1
        let players = ((try? store.value(forKey: "rotationScoreboard.players.v1")).flatMap { $0 }).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] }?.count ?? 0
        let records = ((try? store.value(forKey: "rotationScoreboard.matchRecords.v1")).flatMap { $0 }).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [Any] }?.count ?? 0
        let inProgress = ((try? store.value(forKey: "cueScore.inProgressMatch.v1")) ?? nil) != nil
        return "\(outcome)\nkeys \(keys) · players \(players) · records \(records) · in-progress \(inProgress ? "yes" : "no")"
    }

    private static func makeIO() -> PolysciasFileIO {
#if DEBUG
        if let spec = ProcessInfo.processInfo.environment["POLYSCIAS_G1_FAULT"], !spec.isEmpty { return PolysciasVerificationFaultIO(spec: spec) }
#endif
        return PolysciasDiskIO()
    }

    /// Simulator verification only (Debug + POLYSCIAS_G1_EXPORT=1): writes the outcome and a digest of the native store to
    /// Documents/polyscias-g1-result.json. Values are not exported; the harness reads the store files directly.
    private static func exportForVerification(outcome: PolysciasMigrationOutcome, migration: PolysciasLegacyMigration) {
#if DEBUG
        guard ProcessInfo.processInfo.environment["POLYSCIAS_G1_EXPORT"] == "1" else { return }
        var result: [String: Any] = ["outcome": String(describing: outcome), "readsThisLaunch": PolysciasMigrationDiagnostics.shared.reads,
                                     "localStorageRecordDisplayNames": PolysciasMigrationDiagnostics.shared.recordDisplayNames,
                                     "presenceObservedThisLaunch": PolysciasMigrationDiagnostics.shared.presenceBeforeRead,
                                     "legacyFilesNow": PolysciasLegacyWebReadSession.legacyLocalStorageFilesPresent().map { $0 ? "yes" : "no" } ?? "unknown",
                                     "committed": migration.isCommitted, "at": ISO8601DateFormatter().string(from: Date())]
        if let entries = try? migration.store.allEntries() {
            result["storeCount"] = entries.count
            result["storeDigest"] = PolysciasDigest.entriesDigest(entries)
            result["storeKeys"] = entries.keys.sorted()
        }
        if let documents = try? FileManager.default.url(for: .documentDirectory, in: .userDomainMask, appropriateFor: nil, create: true),
           let data = try? JSONSerialization.data(withJSONObject: result, options: [.sortedKeys, .prettyPrinted]) {
            let label = ProcessInfo.processInfo.environment["POLYSCIAS_G1_LABEL"] ?? "run"
            try? data.write(to: documents.appendingPathComponent("polyscias-g1-result-\(label).json"), options: .atomic)
        }
#endif
    }
}

#if DEBUG
/// Simulator verification only. POLYSCIAS_G1_FAULT = "fullDiskOnWrite:N" | "failOnWrite:N" | "pauseAfterWrites:N:SECONDS"
/// (the pause lets the harness kill the process for real in the middle of the migration).
final class PolysciasVerificationFaultIO: PolysciasFileIO {
    private let disk = PolysciasDiskIO()
    private var writes = 0
    private let kind: String, at: Int, seconds: Double
    init(spec: String) {
        let parts = spec.split(separator: ":").map(String.init)
        kind = parts.first ?? ""; at = parts.count > 1 ? Int(parts[1]) ?? 0 : 0; seconds = parts.count > 2 ? Double(parts[2]) ?? 0 : 0
    }
    func read(_ url: URL) throws -> Data? { try disk.read(url) }
    func writeAtomic(_ data: Data, to url: URL) throws {
        writes += 1
        if kind == "fullDiskOnWrite" && writes == at { throw PolysciasStoreError.deviceStorageFull }
        if kind == "failOnWrite" && writes == at { throw PolysciasStoreError.writeFailed(code: 5) }
        try disk.writeAtomic(data, to: url)
        if kind == "pauseAfterWrites" && writes == at { Thread.sleep(forTimeInterval: seconds) }
    }
    func createDirectory(_ url: URL) throws { try disk.createDirectory(url) }
    func contents(of directory: URL) throws -> [URL] { try disk.contents(of: directory) }
    func removeIfExists(_ url: URL) throws { try disk.removeIfExists(url) }
}
#endif

struct PolysciasLaunchView: View {
    @ObservedObject var model: PolysciasLaunchModel

    var body: some View {
        if let flow = model.flow {
            PolysciasNativeFlowView(flow: flow)
        } else {
            launchStatus
        }
    }

    private var launchStatus: some View {
        VStack(spacing: 16) {
            Text("Polyscias").font(.largeTitle.bold())
            switch model.phase {
            case .migrating:
                ProgressView()
                Text("Moving your data to the new app…").font(.body)
            case .ready(let summary):
                Text("Native store ready (Gate1 interim screen)").font(.headline)
                Text(summary).font(.footnote.monospaced()).multilineTextAlignment(.center).accessibilityIdentifier("polyscias.g1.summary")
            case .failed(let reason):
                Text("Your data has not been moved yet. Nothing was deleted.").font(.headline).multilineTextAlignment(.center)
                Text(reason).font(.footnote.monospaced()).multilineTextAlignment(.center).accessibilityIdentifier("polyscias.g1.failure")
                Button("Retry") { model.retry() }.buttonStyle(.borderedProminent).accessibilityIdentifier("polyscias.g1.retry")
            }
        }
        .padding(24)
    }
}
