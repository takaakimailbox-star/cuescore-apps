import SwiftUI

/// Dedicated SwiftUI match setup for all six disciplines, following the shipped D2 layout
/// (Build 99, PO-approved): vertically centred block, 先攻/後攻 pills on the card corner, Race box,
/// shot clock row and a separated start footer. Race-to / Skill Level choices are built in Swift
/// (PolysciasRaceOptions, anchored to openRacePickerV1) and applied through the existing
/// validation/apply path, so stored settings, start conditions and the start button's enabled
/// state stay owned by the existing engine. Player selection uses the existing picker.
struct PolysciasMatchSetupView: View {
    let payload: PolysciasSetupPayload
    let tabLabels: PolysciasHomeSnapshot.Labels
    let onTab: (String) -> Void
    let onBack: () -> Void
    let onSelectPlayer: (Int) -> Void
    let onSwap: () -> Void
    let onRace: (Int, String, @escaping (String?) -> Void) -> Void
    let onShotClockToggle: () -> Void
    let onShotClockValue: (String, Int) -> Void
    let onStart: () -> Void

    @State private var customSlot: Int?
    @State private var customText = ""
    @State private var customError: String?
    @FocusState private var customFocused: Bool

    private var discipline: PolysciasDisciplineID {
        PolysciasDisciplineID(rawValue: payload.discipline) ?? .rotation
    }

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geometry in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 12)
                        summary
                        Rectangle().fill(PolysciasTheme.line).frame(height: 1).padding(.top, 24)
                        playerCards.padding(.top, 21)
                        if let clock = payload.shotClock {
                            shotClock(clock).padding(.top, 46)
                        }
                        Spacer(minLength: 16)
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, minHeight: geometry.size.height)
                }
                .accessibilityIdentifier("polyscias.setup.scroll")
            }

            VStack(spacing: 0) {
                Rectangle().fill(Color(red: 227 / 255, green: 227 / 255, blue: 224 / 255)).frame(height: 1)
                startButton
                    .padding(.horizontal, 12)
                    .padding(.top, 9)
                    .padding(.bottom, 25)
                    .frame(maxWidth: 520)
            }
            PolysciasTabBar(labels: tabLabels, selected: "home", onTab: onTab)
        }
        .background(PolysciasTheme.background.ignoresSafeArea())
        .overlay { if customSlot != nil { customInput } }
        .accessibilityAction(.escape, onBack)
        .accessibilityIdentifier("polyscias.setup")
    }

    private var summary: some View {
        HStack(spacing: 17) {
            PolysciasDisciplineIcon(discipline: payload.discipline, size: 39)
            Text(payload.disciplineName)
                .font(.system(size: 23, weight: .heavy))
                .foregroundColor(PolysciasTheme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("polyscias.setup.discipline")
        }
        .frame(maxWidth: .infinity)
    }

    private var playerCards: some View {
        HStack(alignment: .top, spacing: 11) {
            ForEach(payload.players, id: \.slot) { player in
                playerCard(player)
            }
        }
        .overlay(alignment: .top) {
            Button(action: onSwap) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 19, weight: .light))
                    .foregroundColor(PolysciasTheme.ink)
                    .frame(width: 45, height: 45)
                    .background(Color.white)
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color(red: 224 / 255, green: 224 / 255, blue: 220 / 255), lineWidth: 1))
                    .shadow(color: .black.opacity(0.06), radius: 5, y: 2)
            }
            .buttonStyle(PolysciasPressStyle())
            .padding(.top, 51)
            .accessibilityLabel(payload.labels.swapAccessibility)
            .accessibilityIdentifier("polyscias.setup.swap")
        }
    }

    private func playerCard(_ player: PolysciasSetupPayload.Player) -> some View {
        let first = player.slot == 1
        return VStack(spacing: 0) {
            Button {
                onSelectPlayer(player.slot)
            } label: {
                VStack(spacing: 0) {
                    avatar(player)
                        .frame(height: 67)
                        .padding(.top, 6)
                    HStack(spacing: 5) {
                        if player.isEmpty {
                            Image(systemName: "info.circle")
                                .font(.system(size: 17, weight: .regular))
                                .foregroundColor(Color(red: 90 / 255, green: 104 / 255, blue: 120 / 255))
                                .accessibilityHidden(true)
                        }
                        Text(player.displayName)
                            .font(.system(size: player.isEmpty ? 18 : 22, weight: .heavy))
                            .foregroundColor(PolysciasTheme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .padding(.top, 2)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PolysciasPressStyle())
            .accessibilityLabel(player.isEmpty ? player.selectAccessibility : "\(player.badge) \(player.name)")
            .accessibilityHint(player.isEmpty ? "" : player.selectAccessibility)
            .accessibilityIdentifier("polyscias.setup.player.\(player.slot)")

            raceMenu(player)
                .padding(.top, 5)
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(player.isEmpty ? Color(red: 186 / 255, green: 186 / 255, blue: 182 / 255) : Color(red: 228 / 255, green: 228 / 255, blue: 224 / 255),
                              style: StrokeStyle(lineWidth: player.isEmpty ? 1.3 : 1, dash: player.isEmpty ? [5, 4] : []))
        )
        .overlay(alignment: .topLeading) {
            Text(player.badge)
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(first ? .white : Color(red: 85 / 255, green: 85 / 255, blue: 82 / 255))
                .padding(.horizontal, 9)
                .frame(minWidth: 40, minHeight: 33)
                .background(first ? PolysciasTheme.ink : Color(red: 236 / 255, green: 236 / 255, blue: 233 / 255))
                .clipShape(Capsule())
                .offset(x: 4, y: -15)
                .accessibilityHidden(true)
        }
        .padding(.top, 15)
    }

    @ViewBuilder
    private func avatar(_ player: PolysciasSetupPayload.Player) -> some View {
        if player.isEmpty {
            ZStack {
                Circle()
                    .strokeBorder(Color(red: 170 / 255, green: 170 / 255, blue: 166 / 255), style: StrokeStyle(lineWidth: 1.3, dash: [4, 3]))
                    .frame(width: 67, height: 67)
                PolysciasAvatarView(source: player.avatarSource, size: 42)
                    .opacity(0.55)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(.white, PolysciasTheme.ink)
                    .offset(x: 25, y: 25)
                    .accessibilityHidden(true)
            }
        } else {
            PolysciasAvatarView(source: player.avatarSource, size: 65)
        }
    }

    private func raceMenu(_ player: PolysciasSetupPayload.Player) -> some View {
        let options = PolysciasRaceOptions.options(for: discipline, currentValue: discipline == .jpa9 ? nil : player.goalValue)
        let selectedValue = discipline == .jpa9 ? player.jpaSkill.map(String.init) : player.goalValue.map(String.init)
        return Menu {
            ForEach(options, id: \.value) { option in
                Button {
                    if option.isOther {
                        customText = player.goalValue.map(String.init) ?? ""
                        customError = nil
                        customSlot = player.slot
                    } else {
                        onRace(player.slot, option.value) { _ in }
                    }
                } label: {
                    let text = option.target.map { option.label + "  " + polysciasFill(payload.labels.jpaTargetTemplate, String($0)) } ?? option.label
                    if option.isOther {
                        Text(payload.labels.otherOption + "…")
                    } else if option.value == selectedValue {
                        Label(text, systemImage: "checkmark")
                    } else {
                        Text(text)
                    }
                }
            }
        } label: {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(player.goalLabel)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(PolysciasTheme.secondary)
                    Text(player.goalDisplay)
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundColor(PolysciasTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let target = player.jpaTarget, !target.isEmpty {
                        Text(target)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(PolysciasTheme.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundColor(PolysciasTheme.ink)
            }
            .padding(.leading, 11)
            .padding(.trailing, 13)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, minHeight: 51)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Color(red: 226 / 255, green: 226 / 255, blue: 222 / 255), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityLabel("\(player.goalAccessibility), \(player.goalDisplay)")
        .accessibilityIdentifier("polyscias.setup.race.\(player.slot)")
    }

    private func shotClock(_ clock: PolysciasSetupPayload.ShotClock) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(clock.title)
                        .font(.system(size: 15, weight: .regular))
                        .foregroundColor(PolysciasTheme.ink)
                    Text(clock.subtitle)
                        .font(.system(size: 11))
                        .foregroundColor(PolysciasTheme.secondary)
                }
                Spacer()
                Button(action: onShotClockToggle) {
                    PolysciasSwitch(isOn: clock.enabled)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(clock.title)
                .accessibilityValue(clock.enabled ? Text("On") : Text("Off"))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("polyscias.setup.shotclock")
            }
            if clock.enabled {
                HStack(spacing: 10) {
                    clockMenu(label: clock.baseLabel, values: clock.bases, current: clock.base, unit: clock.unit, plus: false) {
                        onShotClockValue("base", $0)
                    }
                    clockMenu(label: clock.extLabel, values: clock.exts, current: clock.ext, unit: clock.unit, plus: true) {
                        onShotClockValue("ext", $0)
                    }
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 51)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color(red: 228 / 255, green: 228 / 255, blue: 224 / 255), lineWidth: 1))
    }

    private func clockMenu(label: String, values: [Int], current: Int, unit: String, plus: Bool, pick: @escaping (Int) -> Void) -> some View {
        Menu {
            ForEach(values, id: \.self) { value in
                Button {
                    pick(value)
                } label: {
                    if value == current { Label("\(plus ? "+" : "")\(value) \(unit)", systemImage: "checkmark") }
                    else { Text("\(plus ? "+" : "")\(value) \(unit)") }
                }
            }
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(PolysciasTheme.secondary)
                    Text("\(plus ? "+" : "")\(current)")
                        .font(.system(size: 20, weight: .heavy))
                        .foregroundColor(PolysciasTheme.ink)
                    + Text(" \(unit)").font(.system(size: 12, weight: .semibold)).foregroundColor(PolysciasTheme.secondary)
                }
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(PolysciasTheme.ink)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(PolysciasTheme.background)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .accessibilityLabel("\(label): \(plus ? "+" : "")\(current) \(unit)")
    }

    private var startButton: some View {
        Button(action: onStart) {
            Text(payload.labels.start)
                .font(.system(size: 22, weight: .heavy))
                .foregroundColor(payload.startEnabled ? .white : Color(red: 85 / 255, green: 85 / 255, blue: 82 / 255))
                .frame(maxWidth: .infinity, minHeight: 53)
                .background(payload.startEnabled ? PolysciasTheme.ink : Color(red: 230 / 255, green: 230 / 255, blue: 227 / 255))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(payload.startEnabled ? Color.clear : Color(red: 176 / 255, green: 176 / 255, blue: 172 / 255),
                                      style: StrokeStyle(lineWidth: 1.3, dash: [5, 4]))
                )
        }
        .buttonStyle(PolysciasPressStyle())
        .disabled(!payload.startEnabled)
        .accessibilityHint(payload.reason ?? "")
        .accessibilityIdentifier("polyscias.setup.start")
    }

    private var customInput: some View {
        ZStack {
            Color.black.opacity(0.32).ignoresSafeArea().onTapGesture { customSlot = nil }
            VStack(alignment: .leading, spacing: 12) {
                Text(payload.labels.customTitle)
                    .font(.system(size: 17, weight: .heavy))
                    .foregroundColor(PolysciasTheme.ink)
                TextField(payload.labels.customPlaceholder, text: $customText)
                    .keyboardType(.numberPad)
                    .font(.system(size: 20, weight: .bold))
                    .padding(.horizontal, 12)
                    .frame(height: 48)
                    .background(PolysciasTheme.background)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(PolysciasTheme.ink, lineWidth: 2))
                    .focused($customFocused)
                    .accessibilityIdentifier("polyscias.setup.custom.input")
                if let customError {
                    Text(customError)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(Color(red: 165 / 255, green: 41 / 255, blue: 32 / 255))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("polyscias.setup.custom.error")
                }
                HStack(spacing: 10) {
                    // Gate4 Review02: the label itself fills the 46 pt pill, so the hit region and the AX frame cover the whole visible
                    // button (it was the 18 pt text only). Background/shape stay outside the label, so the look and pressed state are unchanged.
                    Button { customSlot = nil } label: {
                        Text(payload.labels.cancel)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .contentShape(Rectangle())
                    }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(PolysciasTheme.ink)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(PolysciasTheme.softFill)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Button(payload.labels.apply) {
                        guard let slot = customSlot else { return }
                        onRace(slot, customText) { error in
                            if let error { customError = error } else { customSlot = nil }
                        }
                    }
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(PolysciasTheme.ink)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityIdentifier("polyscias.setup.custom.apply")
                }
            }
            .padding(18)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.horizontal, 28)
            .onAppear { customFocused = true }
        }
        .accessibilityAddTraits(.isModal)
    }
}

/// The shot-clock switch drawn like the shipped `.cue-sc-switch` (51×31, grey track off, ink track on).
struct PolysciasSwitch: View {
    let isOn: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: isOn ? .trailing : .leading) {
            Capsule()
                .fill(isOn ? PolysciasTheme.ink : Color(red: 142 / 255, green: 142 / 255, blue: 140 / 255))
                .frame(width: 51, height: 31)
            Circle()
                .fill(Color.white)
                .frame(width: 27, height: 27)
                .shadow(color: .black.opacity(0.18), radius: 2, y: 1)
                .padding(2)
        }
        .frame(width: 51, height: 31)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isOn)
        .frame(minWidth: 44, minHeight: 44)
        .contentShape(Rectangle())
    }
}
