import AVFoundation
import SwiftUI
import UIKit

// Polyscias full-native Gate3 (2026-11-27 resume): Match Sharing v1 screens from the public e755 wrapper (index.html showMatchSharingSenderQrV1,
// #matchSharingReceiverV1, #matchSharingFlowV1, renderMatchSharingFlowV1, the "match-sharing" player library mode) and its CSS. Logic is
// PolysciasMatchSharing (Core). Sender: completed normal matches only, never in demo / result mode. Receiver: camera QR (AVFoundation
// metadata), decode + duplicate check, Player 1 / Player 2 mapping to local players (existing or new), confirm, one store transaction with
// read-back, then the imported match detail opens once and a toast confirms. Nothing is saved before the import button.

private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
private let pageBG = Color(red: 246 / 255, green: 246 / 255, blue: 244 / 255)
private let lineColor = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)
private let mutedText = Color(red: 115 / 255, green: 115 / 255, blue: 112 / 255)

/// The QR icon of the share / receive buttons (public inline SVG, 24 x 24).
struct PolysciasQRGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let s = rect.width / 24
        var p = Path()
        for r in [CGRect(x: 5, y: 5, width: 5, height: 5), CGRect(x: 14, y: 5, width: 5, height: 5), CGRect(x: 5, y: 14, width: 5, height: 5), CGRect(x: 15, y: 14, width: 2, height: 2)] {
            p.addRect(CGRect(x: rect.minX + r.minX * s, y: rect.minY + r.minY * s, width: r.width * s, height: r.height * s))
        }
        let pts: [(CGFloat, CGFloat)] = [(18, 14), (19, 14), (19, 19), (14, 19), (14, 17), (16, 17), (16, 16), (18, 16)]
        p.move(to: CGPoint(x: rect.minX + pts[0].0 * s, y: rect.minY + pts[0].1 * s))
        for pt in pts.dropFirst() { p.addLine(to: CGPoint(x: rect.minX + pt.0 * s, y: rect.minY + pt.1 * s)) }
        p.closeSubpath()
        return p
    }
}

private struct SharingHeader: View {
    let title: String, backLabel: String, backId: String, onBack: () -> Void
    var body: some View {
        ZStack {
            Text(title).font(.system(size: 20, weight: .bold)).foregroundColor(ink).accessibilityAddTraits(.isHeader)
            HStack {
                Button(action: onBack) { Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).foregroundColor(ink).frame(width: 44, height: 44).contentShape(Rectangle()) }
                    .accessibilityLabel(backLabel).accessibilityIdentifier(backId)
                Spacer()
            }
            .padding(.leading, 12)
        }
        .frame(height: 50)
        .background(Color.white.opacity(0.97))
        .overlay(Rectangle().fill(lineColor).frame(height: 1), alignment: .bottom)
    }
}

// MARK: Sender (showMatchSharingSenderQrV1)

struct PolysciasShareSender: Equatable {
    var disciplineLabel: String, icon: String, date: String, time: String
    var p1: String, p2: String, s1: String, s2: String, condition: String
    var qr: PolysciasMatchSharing.QR
}

struct PolysciasQRMatrixView: View {
    let qr: PolysciasMatchSharing.QR
    var body: some View {
        Canvas { context, size in
            let total = CGFloat(qr.size + PolysciasMatchSharing.QR.quietZone * 2), cell = min(size.width, size.height) / total
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
            var path = Path()
            let q = CGFloat(PolysciasMatchSharing.QR.quietZone)
            for y in 0..<qr.size { for x in 0..<qr.size where qr.module(x, y) {
                path.addRect(CGRect(x: (CGFloat(x) + q) * cell, y: (CGFloat(y) + q) * cell, width: cell + 0.02, height: cell + 0.02))
            } }
            context.fill(path, with: .color(.black))
        }
        .background(Color.white)
    }
}

struct PolysciasShareSenderView: View {
    let info: PolysciasShareSender
    let t: (String) -> String
    let onBack: () -> Void
    var body: some View {
        // .match-sharing-qr-frame-v1 / -sender-content-v1 / -instruction-v1: 292 pt (100vw - 48), top 14, instruction 13, content 16;
        // @media (max-height: 720px): 260 pt (100vw - 56), 10, 9, 10.
        let short = UIScreen.main.bounds.height <= 720
        let side = short ? min(260, UIScreen.main.bounds.width - 56) : min(292, UIScreen.main.bounds.width - 48)
        VStack(spacing: 0) {
            SharingHeader(title: t("p3.74d00f38"), backLabel: t("p3.aa757470"), backId: "polyscias.share.back", onBack: onBack)
            ScrollView {
                VStack(spacing: 0) {
                    VStack(spacing: 0) {
                        HStack(spacing: 7) {
                            PolysciasRemoteSVGIcon(source: info.icon, size: 34).accessibilityHidden(true)
                            Text(info.disciplineLabel).font(.system(size: 17, weight: .bold)).foregroundColor(ink)
                        }
                        Text("\(info.date) \(info.time)").font(.system(size: 13, weight: .semibold)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 117 / 255)).padding(.top, 5)
                        HStack(spacing: 9) {
                            Text(info.p1).font(.system(size: 15, weight: .bold)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity)
                            HStack(spacing: 5) {
                                Text(info.s1).font(.system(size: 24, weight: .heavy))
                                Text("—").font(.system(size: 15, weight: .medium)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 117 / 255))
                                Text(info.s2).font(.system(size: 24, weight: .heavy))
                            }
                            .fixedSize()
                            Text(info.p2).font(.system(size: 15, weight: .bold)).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity)
                        }
                        .foregroundColor(ink).padding(.top, 8)
                        Text(info.condition).font(.system(size: 13, weight: .semibold)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 117 / 255)).padding(.top, 6)
                    }
                    .frame(maxWidth: 350)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel(t("p3.a418a014") + ", " + info.disciplineLabel + ", " + info.date + " " + info.time + ", " + info.p1 + " " + info.s1 + " — " + info.s2 + " " + info.p2 + ", " + info.condition)
                    PolysciasQRMatrixView(qr: info.qr)
                        .frame(width: side, height: side).padding(.top, short ? 10 : 14)
                        .accessibilityElement().accessibilityLabel(t("p3.ec685731")).accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("polyscias.share.qr")
                    Text(t("p3.f2a1f27a")).font(.system(size: 14, weight: .medium)).foregroundColor(Color(red: 85 / 255, green: 85 / 255, blue: 83 / 255))
                        .multilineTextAlignment(.center).lineSpacing(5).frame(maxWidth: 320).padding(.top, short ? 9 : 13)
                }
                .padding(.top, short ? 10 : 16).padding(.horizontal, 18).padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            }
            .accessibilityLabel(t("p3.6a086d09"))
        }
        .background(pageBG.ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityIdentifier("polyscias.share")
    }
}

// MARK: Receiver + import flow model

@MainActor
final class PolysciasSharingModel: ObservableObject {
    typealias J = PolysciasJSONValue
    typealias S = PolysciasMatchSharing
    enum ReceiverScreen: Equatable { case scanner, permission(restricted: Bool), unavailable, error(code: String, key: String) }
    @Published var receiverOpen = false { didSet { if receiverOpen != oldValue { onOpenChanged(receiverOpen) } } }
    var onOpenChanged: (Bool) -> Void = { _ in }
    @Published var receiver: ReceiverScreen = .scanner
    @Published var scanning = false
    @Published var flowStep: String?          // "mapping" | "confirm"
    @Published var logical: J?
    @Published var bySide: [Int: S.Mapping] = [:]
    @Published var importError = false
    @Published var importing = false
    @Published var pickerSide: Int?
    @Published var focusMessage = 0

    let store: PolysciasNativeStore
    let t: (String, [String: String]) -> String
    let language: () -> String
    var isDemo: () -> Bool = { false }
    var onToast: (String, String) -> Void = { _, _ in }
    var onImported: (String) -> Void = { _ in }

    /// Debug builds only: the Simulator verification hook replaces the camera preview. Always false in Release.
    static var debugScanHook: Bool {
#if DEBUG
        ProcessInfo.processInfo.environment["POLYSCIAS_G3_SCAN"] != nil
#else
        false
#endif
    }
    init(store: PolysciasNativeStore, t: @escaping (String, [String: String]) -> String, language: @escaping () -> String) {
        self.store = store; self.t = t; self.language = language
    }
    func players() -> [J] { (try? PolysciasBackup.readArray(store, PolysciasBackup.playerKey)) ?? [] }
    func records() -> [J] { (try? PolysciasBackup.readArray(store, PolysciasBackup.recordKey)) ?? [] }

    // receiver (createScannerController / startMatchSharingReceiverV1)
    func openReceiver() {
        if isDemo() { return }
        logical = nil; flowStep = nil; bySide = [:]; importError = false
        receiverOpen = true
        receiver = .scanner; scanning = false
        enter()
    }
    private func enter() {
#if DEBUG
        if ProcessInfo.processInfo.environment["POLYSCIAS_G3_SCAN"] != nil { startScanner(); return }   // verification hook: no camera permission involved
#endif
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { _ in DispatchQueue.main.async { [weak self] in self?.enter() } }
        case .authorized: startScanner()
        case .denied: receiver = .permission(restricted: false); focusMessage += 1
        case .restricted: receiver = .permission(restricted: true); focusMessage += 1
        @unknown default: receiver = .unavailable; focusMessage += 1
        }
    }
    private func startScanner() {
#if DEBUG
        // Simulator verification only: POLYSCIAS_G3_SCAN = a file holding one scanned text (the Simulator has no camera).
        if let path = ProcessInfo.processInfo.environment["POLYSCIAS_G3_SCAN"], let text = try? String(contentsOfFile: path, encoding: .utf8) {
            receiver = .scanner; scanning = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.handleScan(text.trimmingCharacters(in: .newlines)) }
            return
        }
#endif
        guard AVCaptureDevice.default(for: .video) != nil else { receiver = .unavailable; focusMessage += 1; return }
        receiver = .scanner; scanning = true
    }
    func scannerFailed() { scanning = false; receiver = .unavailable; focusMessage += 1 }
    func handleScan(_ value: String) {
        guard scanning else { return }
        scanning = false
        do {
            let decoded = try S.decodeScannedPayload(value, records: records(), demoMode: isDemo())
            logical = decoded; bySide = [:]; importError = false
            flowStep = "mapping"
        } catch let e as S.Failure {
            let p = S.productError(e.code)
            receiver = .error(code: p.code, key: p.key); focusMessage += 1
        } catch {
            receiver = .error(code: "INVALID", key: "p3.2568a684"); focusMessage += 1
        }
    }
    func retry() { scanning = false; receiver = .scanner; enter() }
    func closeReceiver() { scanning = false; receiverOpen = false; flowStep = nil; logical = nil; bySide = [:] }
    func openSettings() { if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) } }

    // flow (createReceiverFlow)
    var ready: Bool { mappingReady(bySide[1]) && mappingReady(bySide[2]) && !sameLocal(bySide[1], bySide[2]) }
    func mappingReady(_ m: S.Mapping?) -> Bool {
        switch m {
        case .existing(let id)?: return !id.isEmpty
        case .new(_, let draft)?: return !PolysciasThreeCushion.jsStringOrEmpty(draft["name"]).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        default: return false
        }
    }
    func sameLocal(_ a: S.Mapping?, _ b: S.Mapping?) -> Bool { if case .existing(let x)? = a, case .existing(let y)? = b { return x == y }; return false }
    func sharedName(_ side: Int) -> String { PolysciasThreeCushion.jsStringOrEmpty(logical?["players"]?[String(side)]?["name"]) }
    func sharedId() -> String { PolysciasThreeCushion.jsStringOrEmpty(logical?["sharedMatchId"]) }
    func selectExisting(_ side: Int, _ id: String) -> Bool {
        if sameLocal(.existing(playerId: id), bySide[side == 1 ? 2 : 1]) { return false }   // selectMapping throws: the picker stays open
        bySide[side] = .existing(playerId: id); importError = false
        return true
    }
    func selectNew(_ side: Int) {
        bySide[side] = .new(pendingKey: "side-\(side)-\(sharedId())", draft: .object(["name": .string(sharedName(side)), "memo": .string(""),
                                                                                      "avatar": .object(["type": .string("default"), "id": .string("default_silhouette")])]))
        importError = false
    }
    func setNewName(_ side: Int, _ name: String) {
        bySide[side] = .new(pendingKey: "side-\(side)-\(sharedId())", draft: .object(["name": .string(name), "memo": .string(""),
                                                                                      "avatar": .object(["type": .string("default"), "id": .string("default_silhouette")])]))
    }
    func newName(_ side: Int) -> String { if case .new(_, let d)? = bySide[side] { return PolysciasThreeCushion.jsStringOrEmpty(d["name"]) }; return sharedName(side) }
    func localPlayer(_ side: Int) -> J? {
        switch bySide[side] {
        case .existing(let id)?: return players().first { PolysciasThreeCushion.jsStringOrEmpty($0["id"]) == id }
        case .new(_, let draft)?: return draft
        default: return nil
        }
    }
    func next() {
        guard flowStep == "mapping" else { return }
        guard ready else { return }
        var known = players()
        do {
            for side in [1, 2] {
                guard case .new(let key, let draft)? = bySide[side] else { continue }
                let v = try S.validatePlayerDraft(draft, existing: known)
                known.append(.object(["id": .string("pending:\(side):\(key.isEmpty ? String(side) : key)"), "name": .string(v.name)]))
            }
            flowStep = "confirm"
        } catch let e as S.Failure {
            if e.code == "DUPLICATE_PLAYER_NAME" { onToast(t("p3.b0707a0e", [:]), t("p3.01ab8e3d", [:])) } else { onToast(t("p3.6af20549", [:]), e.message) }
        } catch {}
    }
    func back() {
        if flowStep == "confirm" { flowStep = "mapping"; importError = false; return }
        // mapping -> closeMatchSharingFlowV1({toScanner:true})
        flowStep = nil; logical = nil; bySide = [:]
        receiver = .scanner; scanning = false; enter()
    }
    func commit() {
        guard flowStep == "confirm", let logical, !importing else { return }
        importing = true
        defer { importing = false }
        let originalPlayers = (try? store.value(forKey: PolysciasBackup.playerKey)) ?? nil
        let originalRecords = (try? store.value(forKey: PolysciasBackup.recordKey)) ?? nil
        do {
            let result = try S.importSharedMatch(
                logical: logical, plan: bySide, demoMode: isDemo(), readPlayers: { try PolysciasBackup.readArray(self.store, PolysciasBackup.playerKey) },
                readMatches: { try PolysciasBackup.readArray(self.store, PolysciasBackup.recordKey) },
                perform: { players, matches in
                    try self.store.setValues([(key: PolysciasBackup.playerKey, value: try PolysciasBackup.encode(.array(players))),
                                              (key: PolysciasBackup.recordKey, value: try PolysciasBackup.encode(.array(matches)))])
                },
                restore: {
                    try self.store.setValues([(key: PolysciasBackup.playerKey, value: originalPlayers), (key: PolysciasBackup.recordKey, value: originalRecords)])
                    return ((try? self.store.value(forKey: PolysciasBackup.playerKey)) ?? nil) == originalPlayers
                        && ((try? self.store.value(forKey: PolysciasBackup.recordKey)) ?? nil) == originalRecords
                },
                playerIdFactory: { UUID().uuidString.lowercased() }, matchIdFactory: { UUID().uuidString.lowercased() },
                now: (Date().timeIntervalSince1970 * 1000).rounded(.down), appVersion: "1.4", recordSchemaVersion: 4, eventSchemaVersion: 5, analysisSchemaVersion: 2)
            closeReceiver()
            onImported(result.importedLocalMatchId)
            onToast(t("p3.2065c870", [:]), t("p3.cb3dc0e7", [:]))
        } catch let e as S.Failure where e.code == "DUPLICATE_SHARED_MATCH_ID" {
            flowStep = nil; self.logical = nil; bySide = [:]
            receiver = .error(code: "DUPLICATE", key: "p3.2f9f3d82"); focusMessage += 1
        } catch {
            importError = true
        }
    }

    // flow summary (matchSharingFlowSummaryV1)
    func summary() -> (game: String, date: String, p1: String, p2: String, s1: String, s2: String, condition: String) {
        let labels = ["rotation": "Rotation", "nineBall": "9-Ball", "tenBall": "10-Ball", "straightPool": "14-1", "jpa9Ball": "JPA 9-Ball", "threeCushion": "3 Cushion"]
        let p1 = logical?["players"]?["1"], p2 = logical?["players"]?["2"]
        let endedRaw = PolysciasThreeCushion.jsTruthy(logical?["endedAt"]) ? logical?["endedAt"] : logical?["startedAt"]
        let ms = PolysciasJS.parseDateString(PolysciasThreeCushion.jsStringOrEmpty(endedRaw))
        let date = ms.map { PolysciasDateFormat.format(Date(timeIntervalSince1970: $0 / 1000), "ymd-hm", language: language()) } ?? t("p3.6b344146", [:])
        func num(_ v: PolysciasJSONValue?) -> String { let n = PolysciasThreeCushion.jsNumber(v); return (n.isFinite && n != 0) ? PolysciasInProgressSnapshot.jsNumberToString(n) : "0" }
        func goal(_ v: PolysciasJSONValue?) -> String { let n = PolysciasThreeCushion.jsNumber(v); return (n.isFinite && n != 0) ? PolysciasInProgressSnapshot.jsNumberToString(n) : "—" }
        let condition = (PolysciasThreeCushion.jsTruthy(p1?["goal"]) || PolysciasThreeCushion.jsTruthy(p2?["goal"])) ? "Race to \(goal(p1?["goal"]))-\(goal(p2?["goal"]))" : ""
        return (labels[PolysciasThreeCushion.jsStringOrEmpty(logical?["gameType"])] ?? "Polyscias", date, PolysciasThreeCushion.jsStringOrEmpty(p1?["name"]),
                PolysciasThreeCushion.jsStringOrEmpty(p2?["name"]), num(p1?["score"]), num(p2?["score"]), condition)
    }
}

// MARK: Camera (AVCaptureMetadataOutput, QR only)

struct PolysciasQRCameraView: UIViewRepresentable {
    let onCode: (String) -> Void
    let onFailure: () -> Void
    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        var onCode: (String) -> Void = { _ in }
        var delivered = false
        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard !delivered, let code = objects.compactMap({ $0 as? AVMetadataMachineReadableCodeObject }).first(where: { $0.type == .qr })?.stringValue else { return }
            delivered = true
            let s = session
            DispatchQueue.global(qos: .userInitiated).async { s.stopRunning() }
            DispatchQueue.main.async { self.onCode(code) }
        }
    }
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.backgroundColor = UIColor(red: 37 / 255, green: 37 / 255, blue: 37 / 255, alpha: 1)
        let c = context.coordinator
        c.onCode = onCode
        view.preview.session = c.session
        view.preview.videoGravity = .resizeAspectFill
        guard let camera = AVCaptureDevice.default(for: .video), let input = try? AVCaptureDeviceInput(device: camera), c.session.canAddInput(input) else {
            DispatchQueue.main.async { onFailure() }
            return view
        }
        c.session.addInput(input)
        let output = AVCaptureMetadataOutput()
        guard c.session.canAddOutput(output) else { DispatchQueue.main.async { onFailure() }; return view }
        c.session.addOutput(output)
        output.setMetadataObjectsDelegate(c, queue: .main)
        if output.availableMetadataObjectTypes.contains(.qr) { output.metadataObjectTypes = [.qr] }
        let s = c.session
        DispatchQueue.global(qos: .userInitiated).async { s.startRunning() }
        return view
    }
    func updateUIView(_ view: PreviewView, context: Context) { context.coordinator.onCode = onCode }
    static func dismantleUIView(_ view: PreviewView, coordinator: Coordinator) {
        let s = coordinator.session
        DispatchQueue.global(qos: .userInitiated).async { if s.isRunning { s.stopRunning() } }
    }
}

// MARK: Receiver screen (#matchSharingReceiverV1)

struct PolysciasReceiverView: View {
    @ObservedObject var model: PolysciasSharingModel
    @AccessibilityFocusState private var titleFocused: Bool
    private func t(_ k: String) -> String { model.t(k, [:]) }
    var body: some View {
        VStack(spacing: 0) {
            SharingHeader(title: t("p3.5b044f8c"), backLabel: t("p3.556a9592"), backId: "polyscias.receive.back", onBack: { model.closeReceiver() })
            Group {
                if model.receiver == .scanner { scanner } else { message }
            }
            .padding(.top, UIScreen.main.bounds.height <= 700 ? 14 : 22).padding(.horizontal, 18).padding(.bottom, 18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(pageBG.ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityIdentifier("polyscias.receive")
        .onChange(of: model.focusMessage) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { titleFocused = true } }
    }
    private var scanner: some View {
        // .match-sharing-preview-guide-v1: 280 pt (100vw - 52), margin-top 28; @media (max-height: 700px): 244 pt (100vw - 70), 16.
        let short = UIScreen.main.bounds.height <= 700
        let side = short ? min(244, UIScreen.main.bounds.width - 70) : min(280, UIScreen.main.bounds.width - 52)
        return VStack(spacing: 0) {
            VStack(spacing: 0) {
                Text(t("p3.e6909272")); Text(t("p3.fdd6beb0"))
            }
            .font(.system(size: 16, weight: .semibold)).foregroundColor(ink).multilineTextAlignment(.center).lineSpacing(4)
            ZStack {
                Color(red: 37 / 255, green: 37 / 255, blue: 37 / 255)
                if model.scanning && !PolysciasSharingModel.debugScanHook {
                    PolysciasQRCameraView(onCode: { model.handleScan($0) }, onFailure: { model.scannerFailed() })
                }
                GuideCorners().stroke(Color.white, lineWidth: 3).padding(10).allowsHitTesting(false)
            }
            .frame(width: side, height: side)
            .overlay(Rectangle().stroke(Color.white.opacity(0.88), lineWidth: 2))
            .shadow(color: Color.black.opacity(0.18), radius: 0, x: 0, y: 0)
            .clipped()
            .padding(.top, short ? 16 : 28)
            .accessibilityElement().accessibilityLabel(t("p3.b85742f1")).accessibilityIdentifier("polyscias.receive.guide")
            Spacer(minLength: 0)
            Text(t("p3.ffcc4d10")).font(.system(size: 14, weight: .medium)).foregroundColor(Color(red: 101 / 255, green: 101 / 255, blue: 99 / 255))
                .multilineTextAlignment(.center).padding(.bottom, 4)
        }
        .accessibilityElement(children: .contain)
    }
    private var message: some View {
        let (title, text, retry, settings): (String, String, String?, Bool) = {
            switch model.receiver {
            case .permission(let restricted): return (t(restricted ? "p3.8689fc09" : "p3.62b23a82"), t(restricted ? "p3.8a44f05c" : "p3.760c77ca"), nil, true)
            case .unavailable: return (t("p3.8689fc09"), t("p3.d4832b25"), nil, false)
            case .error(let code, let key):
                return code == "DUPLICATE" ? (t("p3.fffdbbad"), t("p3.2f9f3d82"), t("p3.def87fde"), false) : (t("p3.994f4cc3"), t(key), t("p3.51a23508"), false)
            case .scanner: return ("", "", nil, false)
            }
        }()
        return VStack(spacing: 0) {
            Circle().stroke(ink, lineWidth: 2).frame(width: 58, height: 58).padding(.bottom, 18).accessibilityHidden(true)
            Text(title).font(.system(size: 22, weight: .bold)).foregroundColor(ink).multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($titleFocused).accessibilityIdentifier("polyscias.receive.title")
            Text(text).font(.system(size: 15)).foregroundColor(Color(red: 102 / 255, green: 102 / 255, blue: 100 / 255)).multilineTextAlignment(.center)
                .lineSpacing(5).frame(maxWidth: 300).padding(.top, 10).accessibilityIdentifier("polyscias.receive.text")
            VStack(spacing: 10) {
                if let retry { messageButton(retry, "polyscias.receive.retry") { model.retry() } }
                if settings { messageButton(t("p3.56b6cd2c"), "polyscias.receive.settings") { model.openSettings() } }
            }
            .frame(maxWidth: 320).padding(.top, 24)
        }
        .padding(.top, 20).padding(.horizontal, 10).padding(.bottom, 48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func messageButton(_ label: String, _ id: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.system(size: 16, weight: .bold)).foregroundColor(ink).padding(.horizontal, 16).frame(maxWidth: .infinity, minHeight: 50)
                .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color(red: 210 / 255, green: 210 / 255, blue: 207 / 255), lineWidth: 1))
        }
        .buttonStyle(.plain).accessibilityIdentifier(id)
    }
}

private struct GuideCorners: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path(); let l: CGFloat = 28
        p.move(to: CGPoint(x: r.minX, y: r.minY + l)); p.addLine(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.minY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY + l))
        p.move(to: CGPoint(x: r.minX, y: r.maxY - l)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX + l, y: r.maxY))
        p.move(to: CGPoint(x: r.maxX - l, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - l))
        return p
    }
}

// MARK: Import flow (#matchSharingFlowV1, renderMatchSharingFlowV1)

struct PolysciasImportFlowView: View {
    @ObservedObject var model: PolysciasSharingModel
    private func t(_ k: String) -> String { model.t(k, [:]) }
    private let card = Color.white, border = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)
    var body: some View {
        let s = model.summary()
        VStack(spacing: 0) {
            SharingHeader(title: model.flowStep == "mapping" ? t("p3.48402073") : t("p3.de4b0b2c"), backLabel: t("p3.f8561413"), backId: "polyscias.import.back", onBack: { model.back() })
            ScrollView {
                VStack(spacing: 14) {
                    matchCard(s)
                    if model.flowStep == "mapping" { mapping(s) } else { confirm(s) }
                }
                .padding(.top, 18).padding(.horizontal, UIScreen.main.bounds.width <= 360 ? 12 : 18).padding(.bottom, 18)
                .frame(maxWidth: .infinity)
            }
        }
        .background(pageBG.ignoresSafeArea())
        .accessibilityElement(children: .contain).accessibilityIdentifier("polyscias.import")
        .sheet(isPresented: Binding(get: { model.pickerSide != nil }, set: { if !$0 { model.pickerSide = nil } })) { PolysciasSharingPlayerPicker(model: model) }
    }
    private func boxed<C: View>(_ content: C) -> some View {
        content.frame(maxWidth: 354).background(card).clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(border, lineWidth: 1))
    }
    private func neutralAvatar(_ name: String, _ size: CGFloat) -> some View {
        PolysciasAvatarView(source: nil, size: size).overlay(Circle().stroke(border, lineWidth: 1)).accessibilityHidden(true)
    }
    private func matchCard(_ s: (game: String, date: String, p1: String, p2: String, s1: String, s2: String, condition: String)) -> some View {
        let narrow = UIScreen.main.bounds.width <= 360
        return boxed(VStack(spacing: 0) {
            Text(s.game).font(.system(size: 17, weight: .bold)).foregroundColor(ink)
            Text(s.date).font(.system(size: 13)).foregroundColor(mutedText).padding(.top, 4)
            HStack(spacing: narrow ? 6 : 10) {
                HStack(spacing: 6) { neutralAvatar(s.p1, 30); Text(s.p1).font(.system(size: narrow ? 13 : 15, weight: .bold)).lineLimit(1) }.frame(maxWidth: .infinity, alignment: .leading)
                Text("\(s.s1) − \(s.s2)").font(.system(size: 22, weight: .bold)).fixedSize()
                HStack(spacing: 6) { Text(s.p2).font(.system(size: narrow ? 13 : 15, weight: .bold)).lineLimit(1); neutralAvatar(s.p2, 30) }.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .foregroundColor(ink).padding(.top, 13)
            if !s.condition.isEmpty { Text(s.condition).font(.system(size: 13)).foregroundColor(mutedText).padding(.top, 4) }
        }
        .padding(15).accessibilityElement(children: .combine).accessibilityIdentifier("polyscias.import.match"))
    }
    private func mapping(_ s: (game: String, date: String, p1: String, p2: String, s1: String, s2: String, condition: String)) -> some View {
        VStack(spacing: 14) {
            boxed(VStack(alignment: .leading, spacing: 0) {
                Text(t("p3.13b6fb89")).font(.system(size: 18, weight: .bold)).foregroundColor(ink).padding(.bottom, 12)
                mappingRow(1); mappingRow(2)
            }
            .padding(15))
            Button { model.next() } label: {
                Text(t("p3.e572295b")).font(.system(size: 17, weight: .heavy)).foregroundColor(.white).frame(maxWidth: 354, minHeight: 54)
                    .background(ink).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain).disabled(!model.ready).opacity(model.ready ? 1 : 0.35)
            .accessibilityIdentifier("polyscias.import.next")
        }
    }
    private func mappingRow(_ side: Int) -> some View {
        let local = model.localPlayer(side)
        let localName = PolysciasThreeCushion.jsStringOrEmpty(local?["name"])
        var isNew = false
        if case .new? = model.bySide[side] { isNew = true }
        let other: Int = side == 1 ? 2 : 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Player \(side)").font(.system(size: 11)).foregroundColor(mutedText)
                    Text(model.sharedName(side)).font(.system(size: 14, weight: .bold)).foregroundColor(ink).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    if !localName.isEmpty {
                        if case .existing? = model.bySide[side] { PolysciasAvatarView(source: PolysciasNativeText.avatarSource(local), size: 40) } else { neutralAvatar(localName, 40) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(t("p3.48b5969a")).font(.system(size: 11)).foregroundColor(mutedText)
                            Text(localName).font(.system(size: 14, weight: .bold)).foregroundColor(ink).lineLimit(1)
                        }
                    } else {
                        Text(t("p3.ac6c17d0")).font(.system(size: 13)).foregroundColor(Color(red: 119 / 255, green: 119 / 255, blue: 119 / 255))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            Button { model.pickerSide = side } label: {
                HStack { Text(t("p3.1c31c256")); Spacer(); Text("›").accessibilityHidden(true) }
                    .font(.system(size: 15, weight: .bold)).foregroundColor(ink).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 48)
                    .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color(red: 216 / 255, green: 216 / 255, blue: 213 / 255), lineWidth: 1))
            }
            .buttonStyle(.plain).accessibilityIdentifier("polyscias.import.other.\(side)")
            .accessibilityHint(model.sameLocal(model.bySide[other], nil) ? "" : "")
            Button { model.selectNew(side) } label: {
                Text("＋ " + t("p3.77180054")).font(.system(size: 16, weight: .bold)).foregroundColor(ink).padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 54)
                    .background(isNew ? Color(red: 242 / 255, green: 242 / 255, blue: 239 / 255) : Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(isNew ? ink : Color(red: 216 / 255, green: 216 / 255, blue: 213 / 255), lineWidth: isNew ? 2 : 1))
            }
            .buttonStyle(.plain).accessibilityAddTraits(isNew ? .isSelected : []).accessibilityIdentifier("polyscias.import.new.\(side)")
            if isNew {
                VStack(alignment: .leading, spacing: 5) {
                    Text(t("p3.00e65527")).font(.system(size: 12)).foregroundColor(Color(red: 102 / 255, green: 102 / 255, blue: 102 / 255))
                    TextField("", text: Binding(get: { model.newName(side) }, set: { model.setNewName(side, String($0.prefix(20))) }))
                        .font(.system(size: 16)).foregroundColor(ink).padding(.horizontal, 12).frame(minHeight: 46)
                        .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Color(red: 207 / 255, green: 207 / 255, blue: 203 / 255), lineWidth: 1))
                        .autocorrectionDisabled().textInputAutocapitalization(.never)
                        .accessibilityLabel(t("p3.00e65527")).accessibilityIdentifier("polyscias.import.name.\(side)")
                }
            }
        }
        .padding(.vertical, 12)
        .overlay(Rectangle().fill(Color(red: 229 / 255, green: 229 / 255, blue: 226 / 255)).frame(height: 1), alignment: .top)
    }
    private func confirm(_ s: (game: String, date: String, p1: String, p2: String, s1: String, s2: String, condition: String)) -> some View {
        VStack(spacing: 14) {
            boxed(VStack(alignment: .leading, spacing: 0) {
                Text(t("p3.62922a73")).font(.system(size: 18, weight: .bold)).foregroundColor(ink).padding(.bottom, 12)
                confirmRow(1, s.p1); confirmRow(2, s.p2)
            }
            .padding(15))
            Text(t("p3.f09f1336")).font(.system(size: 13)).foregroundColor(Color(red: 102 / 255, green: 102 / 255, blue: 102 / 255)).multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 354)
            if model.importError {
                Text(t("p3.92ded55e")).font(.system(size: 13)).foregroundColor(Color(red: 158 / 255, green: 36 / 255, blue: 29 / 255)).multilineTextAlignment(.center).frame(maxWidth: 354)
                    .accessibilityIdentifier("polyscias.import.error")
            }
            Button { model.commit() } label: {
                Text(t("p3.23565d88")).font(.system(size: 17, weight: .heavy)).foregroundColor(.white).frame(maxWidth: 354, minHeight: 54)
                    .background(ink).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain).disabled(model.importing).accessibilityIdentifier("polyscias.import.commit")
        }
    }
    private func confirmRow(_ side: Int, _ shared: String) -> some View {
        let local = model.localPlayer(side)
        var isNew = false
        if case .new? = model.bySide[side] { isNew = true }
        return HStack(alignment: .center, spacing: 9) {
            Text("Player \(side)").font(.system(size: 13)).foregroundColor(mutedText).frame(width: 72, alignment: .leading)
            if isNew { neutralAvatar("", 40) } else { PolysciasAvatarView(source: PolysciasNativeText.avatarSource(local), size: 40) }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(shared) → \(PolysciasThreeCushion.jsStringOrEmpty(local?["name"]))").font(.system(size: 15, weight: .bold)).foregroundColor(ink).lineLimit(1)
                if isNew { Text(t("p3.76269221")).font(.system(size: 12)).foregroundColor(mutedText) }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
        .overlay(Rectangle().fill(Color(red: 229 / 255, green: 229 / 255, blue: 226 / 255)).frame(height: 1), alignment: .top)
        .accessibilityElement(children: .combine)
    }
}

/// The player library in "match-sharing" mode: picking a player maps that side (the other side's player cannot be taken).
struct PolysciasSharingPlayerPicker: View {
    @ObservedObject var model: PolysciasSharingModel
    @State private var query = ""
    var body: some View {
        let side = model.pickerSide ?? 1
        let rows = model.players().filter { query.isEmpty || PolysciasThreeCushion.jsStringOrEmpty($0["name"]).lowercased(with: Locale(identifier: "ja")).contains(query.lowercased(with: Locale(identifier: "ja"))) }
        NavigationView {
            List {
                if rows.isEmpty { Text(model.t("player.empty.noMatch", [:])).font(.footnote).foregroundColor(PolysciasTheme.secondary) }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    let id = PolysciasThreeCushion.jsStringOrEmpty(row["id"]), name = PolysciasThreeCushion.jsStringOrEmpty(row["name"])
                    Button { if model.selectExisting(side, id) { model.pickerSide = nil } } label: {
                        HStack(spacing: 12) {
                            PolysciasAvatarView(source: PolysciasNativeText.avatarSource(row), size: 40)
                            Text(name).font(.system(size: 15, weight: .bold)).foregroundColor(PolysciasTheme.ink)
                        }
                    }
                    .accessibilityIdentifier("polyscias.import.pick.\(id)")
                }
            }
            .searchable(text: $query, prompt: model.t("player.search.selection", [:]))
            .navigationTitle(model.t("p3.71b0ec4b", [:]))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(model.t("p3.269b0f92", [:])) { model.pickerSide = nil } } }
        }
    }
}

/// The receiver / import overlay (`#matchSharingReceiverV1` then `#matchSharingFlowV1`); nothing is drawn while closed.
struct PolysciasSharingLayer: View {
    @ObservedObject var model: PolysciasSharingModel
    var body: some View {
        if model.receiverOpen {
            if model.flowStep != nil { PolysciasImportFlowView(model: model) } else { PolysciasReceiverView(model: model) }
        }
    }
}
