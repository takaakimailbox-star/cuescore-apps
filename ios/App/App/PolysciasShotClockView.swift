import SwiftUI
import UIKit

// Polyscias full-native Gate3 (2026-11-26 resume): CueScore Shot Clock v1 on the match screen and in the setup card, from the public e755
// shotclock-v1.js (behaviour) and shotclock-v1.css (final cascade: Plan A + Decision 047). Zero linkage: only "cueScore.shotClock.v1" is read
// and written; scoring / Undo / log / history never call it.
//
// Dock (bottom of the log card, `.pro-log-wrap`): bar 4 pt (soft ball tints: normal #F2DD75, ext #66BA80, warn #F2C56E, danger #F1AC66, empty
// when expired, 45 % while paused) | remaining digits (48 pt; 44 <= 380 pt wide, 38 <= 340; three digits 40 / 36 / 30) + seconds unit + state
// caption | Reset (outlined) | Extend (+N, x count badge, warn / red when <= 10 s / <= 5 s / expired, Undo -N for 3 s) | Start / Pause / Resume.
// Shown only when the setting is ON; restored for the same match key unless a new match was just started; a running clock is paused and stored
// when the match screen goes away; VoiceOver hears 30 / 10 / 5 seconds left and time up.

@MainActor
final class PolysciasShotClockModel: ObservableObject {
    @Published private(set) var clock: PolysciasShotClock.Clock?
    @Published private(set) var tick = 0
    @Published private(set) var settings = PolysciasShotClock.Store()
    private var key = ""
    private var timer: Timer?
    private var undoWork: DispatchWorkItem?
    private var lastSecond = -1
    private var lastAnnounce = ""
    private let read: () -> String?
    private let write: (String) -> Void
    var t: (String, [String: String]) -> String
    /// `#startGameBtn` click: the next show starts a fresh clock even if the stored key matches.
    var pendingNew = false

    init(read: @escaping () -> String?, write: @escaping (String) -> Void, t: @escaping (String, [String: String]) -> String) {
        self.read = read; self.write = write; self.t = t
        settings = PolysciasShotClock.read(read())
        // `visibilitychange` / `pageshow` / `pagehide`: stored when the app goes to the background, re-synced against the real clock on return.
        let center = NotificationCenter.default
        observers = [center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
                        Task { @MainActor in self?.background() } },
                     center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { [weak self] _ in
                        Task { @MainActor in self?.foreground() } }]
    }
    private var observers: [NSObjectProtocol] = []
    static func now() -> Double { (Date().timeIntervalSince1970 * 1000).rounded(.down) }

    // MARK: setup row (`buildSetup`): ON / OFF, base time, extension time; each change is saved at once.
    func reloadSettings() { settings = PolysciasShotClock.read(read()) }
    func toggleEnabled() { reloadSettings(); settings.enabled.toggle(); save() }
    func setBase(_ v: Int) { reloadSettings(); settings.base = v; save() }
    func setExt(_ v: Int) { reloadSettings(); settings.ext = v; save() }
    private func save() { write(PolysciasShotClock.write(settings)) }

    // MARK: match screen
    /// `show()`: OFF -> nothing; else a clock with the stored base / extension, restored for the same match unless a new match was started.
    func show(key: String) {
        reloadSettings()
        guard settings.enabled else { pendingNew = false; return }
        if clock != nil { return }
        self.key = key
        var c = PolysciasShotClock.Clock(base: settings.base, extSec: settings.ext)
        if !pendingNew, let saved = settings.clock, saved["key"] == .string(key) {
            func num(_ v: PolysciasJSONValue?) -> Double? { if case .number(let d)? = v { return d }; return nil }
            func str(_ v: PolysciasJSONValue?) -> String? { if case .string(let x)? = v { return x }; return nil }
            c.restore(state: str(saved["state"]), remainMs: num(saved["remainMs"]), extCount: num(saved["extCount"]), refMs: num(saved["refMs"]),
                      extSec: num(saved["extSec"]), now: Self.now())
        }
        pendingNew = false
        lastSecond = -1; lastAnnounce = ""
        clock = c
        after(); scheduleUndoExpiry()
    }
    /// `hide()`: a running clock is paused, stored, and the dock goes away.
    func hide() {
        guard var c = clock else { return }
        let now = Self.now()
        c.sync(now)
        if c.state == .running { c.toggle(now) }
        clock = c
        persist()
        timer?.invalidate(); timer = nil; undoWork?.cancel(); undoWork = nil
        clock = nil
    }
    /// `onVisibility()`: hidden -> stored; visible again -> re-synced against the real clock.
    func background() { if clock != nil { persist() } }
    func foreground() { guard var c = clock else { return }; c.sync(Self.now()); clock = c; render(); persist(); startTicker() }

    func main() { change { $0.toggle(Self.now()) } }
    func reset() { change { $0.reset(Self.now()) } }
    func extendOrUndo() {
        change { c in let now = Self.now(); if c.undo != nil { c.undoExtend(now) } else { c.extend(now) } }
        scheduleUndoExpiry()
    }
    private func change(_ body: (inout PolysciasShotClock.Clock) -> Void) {
        guard var c = clock else { return }
        body(&c); clock = c; after()
    }
    private func after() { render(); persist(); startTicker() }
    private func scheduleUndoExpiry() {
        undoWork?.cancel(); undoWork = nil
        guard clock?.undo != nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, var c = self.clock, c.expireUndo(Self.now()) else { return }
            self.clock = c; self.render()
        }
        undoWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (PolysciasShotClock.undoMs + 30) / 1000, execute: work)
    }
    private func persist() {
        guard var c = clock else { return }
        let snap = c.snapshot(Self.now())
        clock = c
        reloadSettings()
        settings.clock = PolysciasShotClock.clockEntry(key: key, snap)
        save()
    }
    private func startTicker() {
        guard let c = clock else { return }
        if c.state == .running && timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                Task { @MainActor in self.onTick() }
            }
        }
        if c.state != .running { timer?.invalidate(); timer = nil }
    }
    private func onTick() {
        guard var c = clock else { return }
        let now = Self.now(), before = c.state
        c.sync(now); c.expireUndo(now)
        clock = c
        render()
        if c.state != before { persist(); startTicker() }
        else if c.state == .running { let n = c.seconds(now); if n != lastSecond { lastSecond = n; persist() } }
    }
    /// `render()`: the view re-reads the clock; the live region speaks 30 / 10 / 5 s left while running and "time up" once.
    private func render() {
        guard var c = clock else { return }
        let now = Self.now()
        c.sync(now); clock = c
        tick &+= 1
        let n = c.seconds(now)
        let msg = c.state == .expired ? t("shotclock.aria.expired", [:]) : (c.state == .running && [30, 10, 5].contains(n)) ? t("shotclock.aria.left", ["count": String(n)]) : ""
        if !msg.isEmpty && msg != lastAnnounce { lastAnnounce = msg; UIAccessibility.post(notification: .announcement, argument: msg) }
        else if msg.isEmpty { lastAnnounce = "" }
    }
}

struct PolysciasShotClockDock: View {
    @ObservedObject var model: PolysciasShotClockModel
    private static let text = Color(red: 28 / 255, green: 28 / 255, blue: 30 / 255), text2 = Color(red: 99 / 255, green: 99 / 255, blue: 102 / 255)
    private static let warn = Color(red: 178 / 255, green: 80 / 255, blue: 0), err = Color(red: 215 / 255, green: 0, blue: 21 / 255)
    private static let dis = Color(red: 229 / 255, green: 229 / 255, blue: 234 / 255), bg2 = Color(red: 242 / 255, green: 242 / 255, blue: 247 / 255)
    private static let border = Color(red: 209 / 255, green: 209 / 255, blue: 214 / 255), grey = Color(red: 142 / 255, green: 142 / 255, blue: 147 / 255)
    private static let resetOff = Color(red: 199 / 255, green: 199 / 255, blue: 204 / 255)
    private static func hex(_ v: UInt32) -> Color { Color(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255) }

    var body: some View {
        if let clock = model.clock {
            let now = PolysciasShotClockModel.now(), n = clock.seconds(now), st = clock.state, lv = PolysciasShotClock.level(clock, n)
            let undo = clock.undo.map { now - $0.at <= PolysciasShotClock.undoMs } ?? false
            let hot = (lv == "warn" || lv == "danger" || lv == "over") && !undo
            let width = UIScreen.main.bounds.width
            let three = String(n).count >= 3
            let digits: CGFloat = width <= 340 ? (three ? 30 : 38) : width <= 380 ? (three ? 36 : 44) : (three ? 40 : 48)
            let narrow = width <= 340
            let label: CGFloat = narrow ? 13 : 14
            let barColor = lv == "ext" ? Self.hex(0x66BA80) : lv == "warn" ? Self.hex(0xF2C56E) : lv == "danger" ? Self.hex(0xF1AC66) : Self.hex(0xF2DD75)
            let expired = st == .expired
            let mainLabel = st == .running ? model.t("shotclock.pause", [:]) : st == .paused ? model.t("shotclock.resume", [:]) : model.t("shotclock.start", [:])
            let caption = st == .idle ? model.t("shotclock.ready", [:]) : st == .paused ? model.t("shotclock.paused", [:]) : expired ? model.t("shotclock.expired", [:]) : ""
            let extHot = lv == "warn" ? Self.warn : Self.err
            HStack(spacing: narrow ? 6 : 8) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(n)").font(.system(size: digits, weight: .bold).monospacedDigit()).kerning(-0.03 * digits)
                            .foregroundColor(expired ? Self.err : Self.text).opacity(st == .paused ? 0.45 : 1)
                            .frame(height: digits)      // CSS line-height: 1 (a SwiftUI line is ~1.19 em and pushed the caption out of the card)
                        Text(model.t("shotclock.sec", [:])).font(.system(size: 13, weight: .semibold)).foregroundColor(expired ? Self.err : Self.text2)
                            .opacity(st == .paused ? 0.45 : 1)
                    }
                    .lineLimit(1)
                    if !caption.isEmpty {
                        Text(caption).font(.system(size: 13, weight: .semibold)).foregroundColor(expired ? Self.err : Self.text2).lineLimit(1)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)   // digits 48 + caption 15.6 may exceed the 56 pt row: centred, not clipped (as the grid cell)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("polyscias.shotclock.time")
                Button { model.reset() } label: {
                    Text(model.t("shotclock.reset", [:])).font(.system(size: label, weight: .bold))
                        .foregroundColor(st == .idle ? Self.grey : Self.text)
                        .padding(.horizontal, narrow ? 4 : 8).frame(minWidth: narrow ? 56 : 60).frame(height: 48)
                        .background(Color.white)
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(st == .idle ? Self.resetOff : Self.text, lineWidth: 2))
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(st == .idle).padding(.top, 2)
                .accessibilityLabel(model.t("shotclock.aria.reset", [:])).accessibilityIdentifier("polyscias.shotclock.reset")
                Button { model.extendOrUndo() } label: {
                    VStack(spacing: 1) {
                        Text(undo ? model.t("shotclock.undo", [:]) : model.t("shotclock.extend", [:])).font(.system(size: label, weight: .bold))
                        Text("\(undo ? "−" : "+")\(clock.ext)").font(.system(size: narrow ? 12 : 13, weight: .bold))
                            .foregroundColor(st == .idle ? Self.grey : (hot || undo) ? .white : Self.text2)
                    }
                    .foregroundColor(st == .idle ? Self.grey : (hot || undo) ? .white : Self.text)
                    .padding(.horizontal, narrow ? 4 : 8).frame(minWidth: narrow ? 46 : 52).frame(height: 48)
                    .background(st == .idle ? Self.bg2 : undo ? Self.text : hot ? extHot : Self.bg2)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(st == .idle ? Self.dis : undo ? Self.text : hot ? extHot : Self.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if !undo && clock.extCount > 0 {
                            Text("×\(clock.extCount)").font(.system(size: 12, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 4)
                                .frame(minWidth: 20, minHeight: 18, maxHeight: 18).background(Self.text).clipShape(Capsule()).offset(x: 7, y: -10)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(st == .idle).padding(.top, 2)
                .accessibilityLabel(undo ? model.t("shotclock.aria.undo", [:])
                                    : clock.extCount > 0 ? model.t("shotclock.aria.extend", ["sec": String(clock.ext)]) + ", " + model.t("shotclock.aria.extCount", ["count": String(clock.extCount)])
                                    : model.t("shotclock.aria.extend", ["sec": String(clock.ext)]))
                .accessibilityIdentifier("polyscias.shotclock.extend")
                Button { model.main() } label: {
                    VStack(spacing: 1) {
                        Image(systemName: st == .running ? "pause.fill" : "play.fill").font(.system(size: 15)).frame(width: 18, height: 18)
                        Text(mainLabel).font(.system(size: label, weight: .medium))
                    }
                    .foregroundColor(Self.text).padding(.horizontal, narrow ? 4 : 8).frame(minWidth: narrow ? 60 : 68).frame(height: 48)
                    .background(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Self.border, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.top, 2)
                .accessibilityLabel(model.t("shotclock.aria.role", [:]) + ", " + mainLabel).accessibilityIdentifier("polyscias.shotclock.main")
            }
            .frame(height: 56)
            .padding(.top, 4)
            .padding(.horizontal, narrow ? 6 : 10).padding(.bottom, 6)
            .frame(minHeight: 66)
            .background(Color.white)
            .overlay(alignment: .top) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Self.dis).overlay(Rectangle().strokeBorder(Color(red: 60 / 255, green: 60 / 255, blue: 67 / 255).opacity(0.22), lineWidth: 0.5))
                        Rectangle()
                            .fill(barColor).frame(width: expired ? 0 : geo.size.width * clock.fraction(now)).opacity(st == .paused ? 0.45 : 1)
                    }
                }
                .frame(height: 4).offset(y: -1)
                .accessibilityHidden(true)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(model.t("shotclock.aria.role", [:]))
            .accessibilityIdentifier("polyscias.shotclock")
        }
    }
}
