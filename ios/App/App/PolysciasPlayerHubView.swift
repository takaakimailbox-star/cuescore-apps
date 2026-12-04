import SwiftUI

// Polyscias full-native Gate3 G3B (2026-11-26): the player screen reached from the Players "Show info" row — the public player hub
// (navigation-phase2-6.js + navigation-phase2-6.css / monetization-v1.css / ui-revision-v12.css), drawn from PolysciasPlayerHub.Model
// (checked against the public DOM: 360 views / 10,440 values). Header 72 | title 22 pt | 72 on #f7f7f5 with a 44 pt chevron back, profile card
// (60 pt avatar, 21 pt name, green main badge), 6 discipline buttons (54 pt, 34 pt icons, selected 2 pt ink border), 3 segment tabs (42 pt),
// cards (#dededb, radius 16): summary 4 columns, personal bests, recent matches (match-card-c recent), links, current form, metrics, points,
// Pro locked cards and badges. Each tab keeps its own scroll position while the hub is open (the public hub stores scrollTop per tab).

struct PolysciasPlayerHubView: View {
    let model: PolysciasPlayerHub.Model
    let backLabel: String
    let tabLabels: PolysciasHomeSnapshot.Labels
    var onBack: () -> Void = {}
    var onDiscipline: (String) -> Void = { _ in }
    var onTab: (String) -> Void = { _ in }
    var onMatch: (String) -> Void = { _ in }
    var onLocked: (String) -> Void = { _ in }
    var onLink: (String) -> Void = { _ in }
    var onTabBar: (String) -> Void = { _ in }
    var covered = false
    /// The saved scroll offset of a tab and the offset reporter (the public hub keeps scrollTop per tab per player; Codex Continue Review11:
    /// one scroll view only, so no tab row or header exists twice in the accessibility tree).
    var savedOffset: (String) -> CGFloat = { _ in 0 }
    var onScroll: (String, CGFloat) -> Void = { _, _ in }

    private let ink = Color(red: 23 / 255, green: 23 / 255, blue: 23 / 255)
    private let muted = Color(red: 107 / 255, green: 107 / 255, blue: 104 / 255)
    private let line = Color(red: 222 / 255, green: 222 / 255, blue: 219 / 255)
    private let inner = Color(red: 236 / 255, green: 236 / 255, blue: 233 / 255)
    private let page = Color(red: 247 / 255, green: 247 / 255, blue: 245 / 255)

    var body: some View {
        VStack(spacing: 0) {
            header
            let selectedTab = model.tabs.first { $0.selected }?.key ?? "results"
            PolysciasRestorableScroll(key: selectedTab, saved: savedOffset(selectedTab), onScroll: { onScroll(selectedTab, $0) }) {
                VStack(alignment: .leading, spacing: 12) {
                    profile
                    disciplines
                    tabs
                    content
                }
                .padding(.top, 12).padding(.horizontal, 14).padding(.bottom, 22)
                .frame(maxWidth: 520).frame(maxWidth: .infinity)
            }
            PolysciasTabBar(labels: tabLabels, selected: "player", onTab: onTabBar)
                .allowsHitTesting(!covered)
        }
        .background(page.ignoresSafeArea())
        .accessibilityIdentifier("polyscias.hub")
    }

    private var header: some View {
        HStack(spacing: 0) {
            Button(action: onBack) {
                Image(systemName: "chevron.left").font(.system(size: 19, weight: .semibold)).foregroundColor(ink).frame(width: 44, height: 44)
            }
            .accessibilityLabel(backLabel).accessibilityIdentifier("polyscias.hub.back")
            .frame(width: 72, alignment: .leading)
            Text(model.title).font(.system(size: 22, weight: .bold)).foregroundColor(ink).frame(maxWidth: .infinity).accessibilityAddTraits(.isHeader)
            Text(model.action).font(.system(size: 15, weight: .bold)).foregroundColor(ink).frame(width: 72, alignment: .trailing)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 58)
        .background(page)
        .allowsHitTesting(!covered)
    }

    private var profile: some View {
        HStack(spacing: 13) {
            PolysciasAvatarView(source: model.avatar, size: 60).clipShape(Circle()).accessibilityLabel(model.avatarAlt)
            VStack(alignment: .leading, spacing: 5) {
                Text(model.name).font(.system(size: 21, weight: .bold)).foregroundColor(ink).lineLimit(1).truncationMode(.tail)
                if let badge = model.badgeMain {
                    Text(badge).font(.system(size: 9, weight: .bold)).foregroundColor(Color(red: 40 / 255, green: 125 / 255, blue: 60 / 255))
                        .padding(.vertical, 3).padding(.horizontal, 7).background(Color(red: 234 / 255, green: 245 / 255, blue: 237 / 255)).clipShape(RoundedRectangle(cornerRadius: 7))
                }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var disciplines: some View {
        HStack(spacing: 6) {
            ForEach(model.disciplines, id: \.id) { d in
                Button { onDiscipline(d.id) } label: {
                    PolysciasRemoteSVGIcon(source: d.icon, size: 34)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(d.selected ? Color(red: 241 / 255, green: 241 / 255, blue: 239 / 255) : Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(d.selected ? ink : line, lineWidth: d.selected ? 2 : 1))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.aria)
                .accessibilityAddTraits(d.selected ? [.isSelected] : [])
                .accessibilityIdentifier("polyscias.hub.discipline.\(d.id)")
            }
        }
        .padding(.top, 2).padding(.bottom, 7).padding(.horizontal, 1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.disciplineAria)
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(model.tabs, id: \.key) { tab in
                Button { onTab(tab.key) } label: {
                    HStack(spacing: 0) {
                        Text(tab.label).font(.system(size: 14, weight: .bold)).foregroundColor(tab.selected ? ink : Color(red: 105 / 255, green: 105 / 255, blue: 102 / 255))
                        if tab.proBadge { proBadge }
                    }
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(tab.selected ? Color.white : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: tab.selected ? .black.opacity(0.1) : .clear, radius: 2.5, y: 1)
                    // 42 pt pill, 44 pt tap area (public button::before inset -1px 0; Codex Continue Review03).
                    .padding(.vertical, 1)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(tab.selected ? [.isSelected] : [])
                .accessibilityIdentifier("polyscias.hub.tab.\(tab.key)")
            }
        }
        .padding(.horizontal, 3).padding(.vertical, 2)
        .background(Color(red: 233 / 255, green: 233 / 255, blue: 230 / 255))
        .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(model.tabsAria)
    }

    private var proBadge: some View {
        Text("🔒 Pro").font(.system(size: 10, weight: .bold)).foregroundColor(Color(red: 94 / 255, green: 93 / 255, blue: 89 / 255))
            .padding(.vertical, 2).padding(.horizontal, 6)
            .background(Color(red: 246 / 255, green: 245 / 255, blue: 242 / 255))
            .clipShape(Capsule()).overlay(Capsule().stroke(Color(red: 217 / 255, green: 215 / 255, blue: 210 / 255), lineWidth: 1))
            .padding(.leading, 6)
            .accessibilityLabel(model.proBadgeAccessibility)
    }

    // MARK: Content (the order of each public tab view)

    @ViewBuilder private var content: some View {
        let selected = model.tabs.first { $0.selected }?.key ?? "results"
        VStack(alignment: .leading, spacing: 11) {
            switch selected {
            case "matches":
                heading(0)
                if model.matches.isEmpty { emptyCard(model.empties.first ?? "") } else { card { matchRows } }
                heading(1)
                card { links }
            case "analysis":
                if let locked = model.locked.first { lockedCard(locked) } else {
                    if let now = model.now { nowCard(now) }
                    heading(0)
                    card { metrics }
                    card { links }
                    if let points = model.points { pointsCard(points) }
                    heading(1)
                    if model.bests.isEmpty { emptyCard(model.empties.first ?? "") } else { card { bests } }
                }
            default:
                card { summary }
                if let locked = model.locked.first { lockedCard(locked) }
                else if model.bests.isEmpty { emptyCard(model.empties.first ?? "") } else { card { bests } }
            }
        }
    }

    private func card<C: View>(@ViewBuilder _ inside: () -> C) -> some View {
        inside()
            .frame(maxWidth: .infinity)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(line, lineWidth: 1))
    }

    @ViewBuilder private func heading(_ index: Int) -> some View {
        if index < model.headings.count {
            HStack(spacing: 0) {
                Text(model.headings[index].text).font(.system(size: 16, weight: .bold)).foregroundColor(ink)
                if model.headings[index].proBadge { proBadge }
            }
            .padding(.top, 3).padding(.horizontal, 2)
            .accessibilityAddTraits(.isHeader)
        }
    }

    private func emptyCard(_ text: String) -> some View {
        card { Text(text).font(.system(size: 12)).foregroundColor(muted).multilineTextAlignment(.center).padding(.vertical, 24).padding(.horizontal, 14).frame(maxWidth: .infinity) }
    }

    private var summary: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.summary.enumerated()), id: \.offset) { index, item in
                VStack(spacing: 4) {
                    Text(item.label).font(.system(size: 9, weight: .bold)).foregroundColor(muted).lineLimit(1).minimumScaleFactor(0.8)
                    Text(item.value).font(.system(size: 19, weight: .bold)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
                }
                .padding(.vertical, 13).padding(.horizontal, 4).frame(maxWidth: .infinity)
                .overlay(index == 0 ? nil : Rectangle().fill(Color(red: 232 / 255, green: 232 / 255, blue: 229 / 255)).frame(width: 1), alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var bests: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.bests.enumerated()), id: \.offset) { index, best in
                Button { onMatch(best.match) } label: {
                    VStack(spacing: 0) {
                        Text(best.value).font(.system(size: 19, weight: .bold)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
                        Text(best.label).font(.system(size: 9, weight: .bold)).foregroundColor(ink).multilineTextAlignment(.center).padding(.top, 4)
                        Text(best.small).font(.system(size: 8)).foregroundColor(muted).multilineTextAlignment(.center).padding(.top, 5)
                    }
                    .padding(.vertical, 12).padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(index == 0 ? nil : Rectangle().fill(inner).frame(width: 1), alignment: .leading)
                .accessibilityIdentifier("polyscias.hub.best.\(index)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var matchRows: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.matches.enumerated()), id: \.offset) { index, row in
                Button { onMatch(row.match) } label: {
                    HStack(spacing: 6) {
                        // Gate4 Review05: the public row shows the whole date ("11月27日"); in the 44 pt column it shrinks only as far as it must (to 9.6 pt at most).
                        Text(row.date).font(.system(size: 12)).foregroundColor(Color(red: 95 / 255, green: 99 / 255, blue: 104 / 255)).lineLimit(1).minimumScaleFactor(0.8).frame(width: 44, alignment: .leading)
                        PolysciasAvatarView(source: row.avatar, size: 28).clipShape(Circle()).accessibilityHidden(true)
                        Text(row.opponent).font(.system(size: 14, weight: .bold)).foregroundColor(ink).lineLimit(1).truncationMode(.tail).frame(maxWidth: .infinity, alignment: .leading)
                        Text(row.result).font(.system(size: 9, weight: .heavy))
                            .foregroundColor(row.win ? Color(red: 30 / 255, green: 142 / 255, blue: 62 / 255) : Color(red: 217 / 255, green: 48 / 255, blue: 37 / 255))
                            .padding(.horizontal, 7).frame(height: 20)
                            .background(row.win ? Color(red: 230 / 255, green: 244 / 255, blue: 234 / 255) : Color(red: 253 / 255, green: 231 / 255, blue: 233 / 255))
                            .clipShape(RoundedRectangle(cornerRadius: 8)).fixedSize()
                        Text(row.score).font(.system(size: 20, weight: .heavy)).foregroundColor(ink).monospacedDigit().lineLimit(1).frame(minWidth: 80, alignment: .trailing)
                        Text("›").font(.system(size: 24)).foregroundColor(Color(red: 137 / 255, green: 137 / 255, blue: 133 / 255)).frame(width: 10)
                    }
                    .padding(.vertical, 5).padding(.horizontal, 16).frame(height: 56)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(index == 0 ? nil : Rectangle().fill(inner).frame(height: 1), alignment: .top)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("polyscias.hub.match.\(index)")
            }
        }
    }

    private var links: some View {
        VStack(spacing: 0) {
            ForEach(Array(model.links.enumerated()), id: \.offset) { index, link in
                Button { onLink(link.key) } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 0) {
                                Text(link.strong).font(.system(size: 14, weight: .bold)).foregroundColor(ink)
                                if link.proBadge { proBadge }
                            }
                            Text(link.small).font(.system(size: 10)).foregroundColor(muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("›").font(.system(size: 23)).foregroundColor(Color(red: 137 / 255, green: 137 / 255, blue: 133 / 255))
                    }
                    .padding(.vertical, 10).padding(.horizontal, 13).frame(minHeight: 58)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .overlay(index == 0 ? nil : Rectangle().fill(inner).frame(height: 1), alignment: .top)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("polyscias.hub.link.\(link.key)")
            }
        }
    }

    private func lockedCard(_ locked: PolysciasPlayerHub.Locked) -> some View {
        Button { onLocked(locked.attr) } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(locked.strong).font(.system(size: 15, weight: .bold)).foregroundColor(ink)
                    Text(locked.small).font(.system(size: 11)).foregroundColor(Color(red: 112 / 255, green: 112 / 255, blue: 108 / 255))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                proBadge
            }
            .padding(.vertical, 14).padding(.horizontal, 16).frame(minHeight: 66)
            .background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).stroke(Color(red: 222 / 255, green: 221 / 255, blue: 217 / 255), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("polyscias.hub.locked.\(locked.attr)")
    }

    private func nowCard(_ now: PolysciasPlayerHub.Now) -> some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text(now.title).font(.system(size: 16, weight: .bold)).foregroundColor(ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text(now.status).font(.system(size: 10, weight: .bold)).foregroundColor(ink).padding(.vertical, 4).padding(.horizontal, 8)
                        .background(Color(red: 237 / 255, green: 237 / 255, blue: 235 / 255)).clipShape(Capsule())
                }
                Text(now.main).font(.system(size: 16, weight: .bold)).foregroundColor(ink).padding(.top, 8)
                Text(now.note).font(.system(size: 9)).foregroundColor(muted).padding(.top, 8)
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var metrics: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.metrics.enumerated()), id: \.offset) { index, item in
                VStack(spacing: 5) {
                    Text(item.value).font(.system(size: 17, weight: .bold)).foregroundColor(ink).lineLimit(1).minimumScaleFactor(0.7)
                    Text(item.label).font(.system(size: 9, weight: .bold)).foregroundColor(muted).multilineTextAlignment(.center)
                }
                .padding(.vertical, 12).padding(.horizontal, 4).frame(maxWidth: .infinity)
                .overlay(index == 0 ? nil : Rectangle().fill(Color(red: 232 / 255, green: 232 / 255, blue: 229 / 255)).frame(width: 1), alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func pointsCard(_ points: PolysciasPlayerHub.Points) -> some View {
        card {
            VStack(alignment: .leading, spacing: 0) {
                Text(points.title).font(.system(size: 16, weight: .bold)).foregroundColor(ink).accessibilityAddTraits(.isHeader)
                ForEach(Array(points.rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.label).font(.system(size: 11, weight: .bold)).foregroundColor(ink)
                        Text(row.value).font(.system(size: 12)).foregroundColor(ink).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 10).padding(.bottom, 0)
                    .overlay(Rectangle().fill(inner).frame(height: 1), alignment: .top)
                    .padding(.top, 10)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A scroll view that reports its exact offset and returns to a saved offset when it appears or its key changes. The enclosing UIScrollView is
/// found from a zero-size marker view; the offset is set after layout (retried until the content is tall enough) and reports are ignored until
/// that restore happened, so a re-created screen never overwrites the saved position with 0. No height limit (Codex resume 22:22: the earlier
/// 20 pt x 400 anchors failed on Back from a match detail, +683 pt, and capped long histories).
struct PolysciasRestorableScroll<Content: View>: View {
    let key: String
    let saved: CGFloat
    let onScroll: (CGFloat) -> Void
    let content: Content
    init(key: String, saved: CGFloat, onScroll: @escaping (CGFloat) -> Void, @ViewBuilder content: () -> Content) {
        self.key = key; self.saved = saved; self.onScroll = onScroll; self.content = content()
    }
    var body: some View {
        ScrollView {
            content.background(PolysciasScrollKeeper(key: key, saved: saved, onScroll: onScroll).frame(width: 0, height: 0), alignment: .topLeading)
        }
    }
}

struct PolysciasScrollKeeper: UIViewRepresentable {
    let key: String
    let saved: CGFloat
    let onScroll: (CGFloat) -> Void

    final class Coordinator {
        weak var scrollView: UIScrollView?
        var observation: NSKeyValueObservation?
        var restoredKey: String?
        var restoring = false
        var userMoved = false     // set by the first user scroll after a restore: the remaining delayed re-applies are cancelled
        var generation = 0        // a later restore cancels the delayed re-applies of an earlier one
        var onScroll: (CGFloat) -> Void = { _ in }
        func attach(_ scrollView: UIScrollView) {
            guard self.scrollView !== scrollView else { return }
            self.scrollView = scrollView
            observation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] view, _ in
                // Only user scrolling moves the saved position: programmatic changes (content resizing, a screen being removed, LazyVStack
                // estimates) must not overwrite it (Codex Resume Review01: global History came back at the top).
                guard let self, view.isTracking || view.isDragging || view.isDecelerating else { return }
                self.userMoved = true
                guard !self.restoring, self.restoredKey != nil else { return }
                self.onScroll(max(0, view.contentOffset.y + view.adjustedContentInset.top))
            }
        }
        func restore(_ target: CGFloat, key: String, attempt: Int = 0) {
            guard let view = scrollView else { return }
            restoring = true
            if attempt == 0 { generation += 1; userMoved = false }
            let token = generation
            view.layoutIfNeeded()
            let maxOffset = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom + view.adjustedContentInset.top)
            if target > maxOffset + 0.5 && attempt < 20 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self, self.generation == token else { return }
                    if self.userMoved { self.restoring = false; self.restoredKey = key; return }   // the user took over while rows were being built
                    self.restore(target, key: key, attempt: attempt + 1)
                }
                return
            }
            view.setContentOffset(CGPoint(x: view.contentOffset.x, y: min(target, maxOffset) - view.adjustedContentInset.top), animated: false)
            restoredKey = key
            restoring = false
            // LazyVStack grows its content size as rows near the target are built: re-apply until it holds. Once the user has scrolled after
            // this restore (even a short drag that already ended), or a newer restore ran, the remaining re-applies are dropped (Codex Review02).
            for delay in [0.12, 0.3, 0.6, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, let view = self.scrollView, self.restoredKey == key, self.generation == token, !self.userMoved,
                          !(view.isTracking || view.isDragging || view.isDecelerating) else { return }
                    view.layoutIfNeeded()
                    let maxNow = max(0, view.contentSize.height - view.bounds.height + view.adjustedContentInset.bottom + view.adjustedContentInset.top)
                    let wanted = min(target, maxNow) - view.adjustedContentInset.top
                    if abs(view.contentOffset.y - wanted) > 1 { view.setContentOffset(CGPoint(x: view.contentOffset.x, y: wanted), animated: false) }
                }
            }
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeUIView(context: Context) -> UIView {
        let view = UIView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.accessibilityElementsHidden = true
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        let coordinator = context.coordinator
        coordinator.onScroll = onScroll
        let key = self.key, saved = self.saved
        DispatchQueue.main.async {
            var parent = view.superview
            while let current = parent, !(current is UIScrollView) { parent = current.superview }
            guard let scrollView = parent as? UIScrollView else { return }
            coordinator.attach(scrollView)
            if coordinator.restoredKey != key && !coordinator.restoring { coordinator.restore(saved, key: key) }
        }
    }
}
