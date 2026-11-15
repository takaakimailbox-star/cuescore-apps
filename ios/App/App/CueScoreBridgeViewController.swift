import Capacitor
import SwiftUI
import WebKit

private final class PolysciasWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?

    init(target: WKScriptMessageHandler) {
        self.target = target
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

/// Hosts the Polyscias SwiftUI app on top of the existing CueScore Web engine.
///
/// - Dedicated SwiftUI screens (Home, Players, History, Settings, Match Setup, Score board and
///   break-result sheet) render typed state read from the engine; each tap is sent through an
///   allow-listed command that clicks the same control / calls the same function as the Web UI,
///   so scoring, saving, restore, history and purchase rights keep their existing owners.
/// - Every other screen (player editor/detail, match detail, Game Set/results, dialogs, Backup /
///   Restore, paywall, language/legal pages, QR camera) is shown by the legacy WebView itself,
///   unchanged and fully interactive. The Web engine and its storage are never removed or rewritten.
@objc(CueScoreBridgeViewController)
final class CueScoreBridgeViewController: CAPBridgeViewController, WKScriptMessageHandler {
    private let appModel = PolysciasAppModel()
    private let homeModel = PolysciasHomeModel()
    private var nativeHost: UIHostingController<PolysciasNativeRootView>?
    private var nativeBridgeInstalled = false
    private var foregroundObserver: NSObjectProtocol?
    private var scriptMessageProxy: PolysciasWeakScriptMessageHandler?
    private var refreshQueued = false
    private var forceNextRefresh = true
    private var legacyVisible = false
    /// While the legacy WebView is shown, state is also re-read on a slow timer so that a missed DOM
    /// mutation can never leave the app on the wrong layer.
    private var legacyFallbackTimer: Timer?
#if DEBUG
    private var auditRouteApplied = false
    private var legacyOnlyAudit: Bool { ProcessInfo.processInfo.arguments.contains("-PolysciasLegacyOnly") }
#endif

    override func viewDidLoad() {
        super.viewDidLoad()
        installSwiftUIRoot()
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.forceNextRefresh = true
            self?.refreshNativeApp()
        }
    }

    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(CueScoreStoreKitPlugin())
        bridge?.registerPluginInstance(CueScoreQRScannerPlugin())
        installNativeBridgeWhenReady()
    }

    deinit {
        legacyFallbackTimer?.invalidate()
        if let foregroundObserver { NotificationCenter.default.removeObserver(foregroundObserver) }
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: "polysciasNative")
    }

    // MARK: SwiftUI root

    private func installSwiftUIRoot() {
        let commands = PolysciasCommands(
            tab: { [weak self] in self?.openTab($0) },
            discipline: { [weak self] in self?.openDiscipline($0) },
            resume: { [weak self] in self?.run("document.getElementById('cueResumeCardV1')?.click(); true") },
            perform: { [weak self] name, argument in self?.perform(name, argument) },
            race: { [weak self] slot, value, completion in self?.applyRace(slot: slot, value: value, completion: completion) }
        )
        let rootView = PolysciasNativeRootView(model: appModel, homeModel: homeModel, commands: commands)
        let host = UIHostingController(rootView: rootView)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        host.view.backgroundColor = .clear
        addChild(host)
        view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        host.didMove(toParent: self)
        nativeHost = host
    }

    /// Dedicated route → SwiftUI on top, Web content inert and hidden from VoiceOver.
    /// Legacy route → SwiftUI layer hidden, Web content interactive and accessible.
    ///
    /// CAPBridgeViewController uses the WKWebView as its root view, so the SwiftUI host is a
    /// subview of the WebView. Only the WebView's own content (`scrollView`, a sibling of the host)
    /// is toggled; disabling the WebView itself would also block touches and VoiceOver for SwiftUI.
    private func applyPresentation() {
        guard let webView, let hostView = nativeHost?.view else { return }
        var showLegacy = !appModel.hasDedicatedScreen
#if DEBUG
        if legacyOnlyAudit { showLegacy = true }
#endif
        guard showLegacy != legacyVisible || hostView.isHidden != showLegacy else { return }
        legacyVisible = showLegacy
        // Legacy layer: re-read state every 0.75 s; SwiftUI layer: a 2 s heartbeat (covers a page reload,
        // after which the injected observer is gone until the next state read re-installs it).
        legacyFallbackTimer?.invalidate()
        let timer = Timer(timeInterval: showLegacy ? 0.75 : 2.0, repeats: true) { [weak self] _ in self?.refreshNativeApp() }
        RunLoop.main.add(timer, forMode: .common)
        legacyFallbackTimer = timer
        hostView.isHidden = showLegacy
        if hostView.superview === webView { webView.bringSubviewToFront(hostView) }
        webView.scrollView.isUserInteractionEnabled = showLegacy
        webView.scrollView.accessibilityElementsHidden = !showLegacy
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    // MARK: Bridge installation

    private func installNativeBridgeWhenReady(attempt: Int = 0) {
        guard attempt < 100 else {
            // The engine never became ready: keep the shipped Web UI fully usable.
            appModel.update(PolysciasAppState(route: "legacy", legacyReason: "engine-not-ready", home: .empty,
                                              players: nil, history: nil, settings: nil, setup: nil, score: nil, toast: nil, oracle: nil))
            applyPresentation()
            return
        }
        guard let webView else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.installNativeBridgeWhenReady(attempt: attempt + 1)
            }
            return
        }
        webView.evaluateJavaScript("document.readyState === 'complete' && Boolean(window.CueScoreNavigationPhase1)") { [weak self] value, _ in
            guard let self else { return }
            if (value as? Bool) == true {
                self.installNativeBridge()
                self.refreshNativeApp()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    self?.installNativeBridgeWhenReady(attempt: attempt + 1)
                }
            }
        }
    }

    private func installNativeBridge() {
        guard !nativeBridgeInstalled, let webView else { return }
        nativeBridgeInstalled = true
        let proxy = PolysciasWeakScriptMessageHandler(target: self)
        scriptMessageProxy = proxy
        webView.configuration.userContentController.add(proxy, name: "polysciasNative")
        webView.scrollView.accessibilityElementsHidden = true
        webView.scrollView.isUserInteractionEnabled = false
        webView.evaluateJavaScript(Self.nativeObserverJavaScript)
#if DEBUG
        webView.evaluateJavaScript("window.__polysciasDebugOracle = true; true")
        applyDebugAuditRoute()
#endif
    }

    private func refreshNativeApp() {
        guard nativeBridgeInstalled, !refreshQueued, let webView else { return }
        refreshQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { [weak self, weak webView] in
            guard let self, let webView else { return }
            self.refreshQueued = false
            let force = self.forceNextRefresh
            self.forceNextRefresh = false
            var script = "(window.__polysciasState || (() => { \(Self.nativeObserverJavaScript); return window.__polysciasState; })())(\(force))"
#if DEBUG
            script = "window.__polysciasDebugOracle = true; " + script
#endif
            webView.evaluateJavaScript(script) { [weak self] value, error in
#if DEBUG
                if let error {
                    NSLog("Polyscias native state JavaScript error: %@", String(describing: error))
                }
#endif
                guard let json = value as? String, let data = json.data(using: .utf8) else {
                    if force { self?.forceNextRefresh = true }
                    return
                }
                let state: PolysciasAppState
                do {
                    state = try JSONDecoder().decode(PolysciasAppState.self, from: data)
                } catch {
#if DEBUG
                    NSLog("Polyscias native state decode error: %@", String(describing: error))
#endif
                    self?.forceNextRefresh = true
                    return
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.homeModel.update(state.home)
                    self.appModel.update(state)
                    self.applyPresentation()
#if DEBUG
                    NSLog("Polyscias route=%@ reason=%@ swiftUIHidden=%d", state.route, state.legacyReason ?? "-",
                          self.nativeHost?.view.isHidden == true ? 1 : 0)
                    self.verifyOracle(state)
#endif
                }
            }
        }
    }

    // MARK: Commands (allow-listed; each one reuses the existing Web control or function)

    private func openDiscipline(_ discipline: String) {
        guard Self.allowedDisciplines.contains(discipline) else { return }
        run("document.querySelector('#cueDisciplineSwitcherV1 [data-discipline=\"\(discipline)\"]')?.click(); true")
    }

    private func openTab(_ tab: String) {
#if DEBUG
        NSLog("Polyscias command tab=%@", tab)
#endif
        guard Self.allowedTabs.contains(tab) else { return }
        run("window.CueScoreNavigationPhase1?.go('\(tab)'); true")
    }

    private func perform(_ name: String, _ argument: String?) {
        guard Self.allowedCommands.contains(name) else { return }
        let argumentJSON = argument.map(Self.jsonString) ?? "null"
        run("window.__polysciasCommand?.(\(Self.jsonString(name)), \(argumentJSON)); true")
    }

    private func applyRace(slot: Int, value: String, completion: @escaping (String?) -> Void) {
        guard slot == 1 || slot == 2 else { return }
        let script = "JSON.stringify(window.__polysciasCommand?.('setupRace', \(Self.jsonString("\(slot)|\(value)"))) || {ok:false})"
        webView?.evaluateJavaScript(script) { [weak self] value, _ in
            var message: String?
            if let json = value as? String, let data = json.data(using: .utf8),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               object["ok"] as? Bool != true {
                message = (object["message"] as? String) ?? ""
            }
            DispatchQueue.main.async { completion(message) }
            self?.refreshNativeApp()
        }
    }

    private func run(_ script: String) {
        webView?.evaluateJavaScript(script) { [weak self] _, _ in
            self?.refreshNativeApp()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [weak self] in self?.refreshNativeApp() }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "polysciasNative" else { return }
        refreshNativeApp()
    }

#if DEBUG
    /// Debug builds compare the Swift ports with the engine's own visible order on every refresh.
    private func verifyOracle(_ state: PolysciasAppState) {
        guard let oracle = state.oracle else { return }
        if let expected = oracle.playerOrder, let players = state.players {
            let swift = PolysciasPlayerLibraryOrder.managementOrder(players: players.players, records: appModel.playerRecords, isPro: players.isPro).map(\.id)
            if swift != expected { NSLog("Polyscias oracle mismatch (players): swift=%@ engine=%@", swift.description, expected.description) }
            else { NSLog("Polyscias oracle OK (players %d)", swift.count) }
        }
        if let expected = oracle.historyIds, let history = state.history {
            let eligible = PolysciasRecordPolicy.eligibleRecords(appModel.historyRecords, isPro: history.isPro)
            let swift = PolysciasHistoryList.filtered(eligible, discipline: history.selectedDiscipline).map(\.recordIDString)
            if swift != expected { NSLog("Polyscias oracle mismatch (history): swift=%@ engine=%@", swift.description, expected.description) }
            else { NSLog("Polyscias oracle OK (history %d %@)", swift.count, history.selectedDiscipline) }
        }
    }

    private func applyDebugAuditRoute() {
        guard !auditRouteApplied else { return }
        let arguments = ProcessInfo.processInfo.arguments
        guard let marker = arguments.firstIndex(of: "-PolysciasAuditRoute"),
              arguments.indices.contains(marker + 1) else { return }
        auditRouteApplied = true
        let route = arguments[marker + 1]
        performDebugAuditRoute(route)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.performDebugAuditRoute(route)
        }
    }

    private func performDebugAuditRoute(_ route: String) {
        if Self.allowedTabs.contains(route) {
            run("window.CueScoreNavigationPhase1?.openRoot('\(route)'); true")
        } else if route.hasPrefix("setup-") {
            openDiscipline(String(route.dropFirst("setup-".count)))
        } else if route.hasPrefix("score-") {
            openDiscipline(String(route.dropFirst("score-".count)))
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.run(#"""
                (() => {
                  const players = typeof readPlayerLibrary === 'function' ? readPlayerLibrary() : [];
                  if (players.length >= 2 && typeof selectRegisteredPlayer === 'function') {
                    playerLibraryTarget = 1; selectRegisteredPlayer(players[0].id);
                    playerLibraryTarget = 2; selectRegisteredPlayer(players[1].id);
                    window.CueScoreBuild18PlayerSelection?.refresh?.();
                  }
                  if (!document.getElementById('startGameBtn')?.disabled) document.getElementById('startGameBtn')?.click();
                  return true;
                })()
                """#)
            }
        }
    }
#endif

    private static func jsonString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value]),
              var json = String(data: data, encoding: .utf8) else { return "\"\"" }
        json.removeFirst()
        json.removeLast()
        return json
    }

    private static let allowedDisciplines: Set<String> = [
        "9ball", "10ball", "jpa9", "rotation", "straightPool", "threeCushion"
    ]
    private static let allowedTabs: Set<String> = ["home", "player", "history", "settings"]
    private static let allowedCommands: Set<String> = [
        "playerOpen", "playerEdit", "playerAdd",
        "historyFilter", "historyOpen", "historyReceive", "historyProLimit",
        "settings",
        "setupBack", "setupPlayer", "setupSwap", "setupShotClock", "setupShotClockValue", "setupStart",
        "scoreBall", "scoreAction", "break"
    ]

    // MARK: JavaScript (installed once; reads state, never writes storage)

    private static let nativeObserverJavaScript = #"""
    (() => {
      if (window.__polysciasNativeBridgeV3) return true;
      window.__polysciasNativeBridgeV3 = true;
      let timer = 0;
      const post = () => {
        clearTimeout(timer);
        timer = setTimeout(() => window.webkit?.messageHandlers?.polysciasNative?.postMessage('refresh'), 35);
      };
      const observer = new MutationObserver(post);
      observer.observe(document.body, {
        subtree:true, childList:true, characterData:true, attributes:true,
        attributeFilter:['class','hidden','aria-hidden','aria-selected','aria-checked','aria-pressed','disabled','value','style']
      });
      document.addEventListener('click', post, true);
      document.addEventListener('input', post, true);
      document.addEventListener('change', post, true);
      window.addEventListener('resize', post);

      const $ = (selector, root = document) => root.querySelector(selector);
      const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
      const text = element => String(element?.textContent || '').replace(/\s+/g, ' ').trim();
      const PH = '\u0001';
      const t = (key, params, fallback) => {
        try { const value = window.cueT?.(key, params); return value == null || value === key ? (fallback ?? String(key)) : String(value); }
        catch (_) { return fallback ?? String(key); }
      };
      const lexical = (name, fallback) => { try { return (0, eval)(name); } catch (_) { return fallback; } };
      const shown = element => {
        if (!element) return false;
        for (let node = element; node; node = node.parentElement) {
          const style = getComputedStyle(node);
          if (style.display === 'none' || style.visibility === 'hidden' || Number(style.opacity || 1) <= 0.01) return false;
        }
        const rect = element.getBoundingClientRect();
        return rect.width > 0.5 && rect.height > 0.5 && rect.right > 0 && rect.bottom > 0 && rect.left < innerWidth && rect.top < innerHeight;
      };
      const MODALS = '[role="dialog"],[role="alertdialog"],[aria-modal="true"],.cue-menu-layer-v1';
      const openModals = allowed => $$(MODALS).filter(element => !allowed.includes(element) && shown(element));
      let lastHitMiss = '';
      const describe = element => element ? (element.tagName.toLowerCase() + (element.id ? '#' + element.id : '') + (element.className && typeof element.className === 'string' ? '.' + element.className.trim().split(/\s+/).slice(0, 2).join('.') : '')) : '-';
      const hitInside = roots => [[0.5,0.3],[0.5,0.55],[0.22,0.45],[0.78,0.45]].every(([fx, fy]) => {
        const hit = document.elementFromPoint(innerWidth * fx, innerHeight * fy);
        if (!hit || hit === document.body || hit === document.documentElement) return true;
        const inside = roots.some(root => root && root.contains(hit)) || Boolean(hit.closest('.cue-phase1-tab-bar'));
        if (!inside) lastHitMiss = describe(hit) + '<' + describe(hit.parentElement);
        return inside;
      });
      const scalar = value => (value === undefined || (value !== null && typeof value === 'object')) ? null : value;
      const side = data => ({name:scalar(data?.name), score:scalar(data?.score), goal:scalar(data?.goal), registeredPlayerId:scalar(data?.registeredPlayerId)});
      const summary = (record, withDate) => ({
        id:scalar(record.id), matchId:scalar(record.matchId), gameType:scalar(record.gameType), disciplineId:scalar(record.disciplineId),
        ruleId:scalar(record.rulesEngine?.ruleId), endedAt:scalar(record.endedAt), playedAt:scalar(record.playedAt),
        startedAt:scalar(record.startedAt), createdAt:scalar(record.createdAt), winner:scalar(record.winner),
        inProgress:scalar(record.inProgress), status:scalar(record.status), completed:scalar(record.completed),
        players:{1:side(record.players?.[1]), 2:side(record.players?.[2])},
        dateLabel: withDate && typeof formatRecordListDate === 'function' ? formatRecordListDate(record.endedAt || record.playedAt) : null
      });
      const sent = {players:null, history:null};
      const language = () => String(window.CueScoreI18n?.language || '');
      const recordsRaw = () => { try { return localStorage.getItem(activeCueScoreDataKeyV1(MATCH_RECORDS_KEY)) || ''; } catch (_) { return ''; } };
      /* Read-only player list: the same normalization as readPlayerLibrary(), without its write-back. */
      const playersReadOnly = () => {
        try {
          const raw = localStorage.getItem(activeCueScoreDataKeyV1(PLAYER_LIBRARY_KEY));
          if (!raw) return [];
          const parsed = JSON.parse(raw);
          return Array.isArray(parsed) ? window.cueScoreNormalizePlayersToDefaultAvatarV4(parsed) : [];
        } catch (_) { return []; }
      };
      const playerData = player => ({id:String(player.id), name:String(player.name), isPrimary:player.isPrimary === true ? true : null,
        memo:String(player.memo || ''), avatar:player.avatar || null});
      const isPro = () => Boolean(window.CueScoreEntitlement?.isPro?.());

      const homeSnapshot = () => {
        const card = document.getElementById('cueResumeCardV1');
        const attr = (id, name) => document.getElementById(id)?.getAttribute(name) || null;
        const value = id => text(document.getElementById(id));
        const icon = attr('cueResumeIconV1', 'src') || '';
        const discipline = icon.includes('9ball') && !icon.includes('jpa') ? '9ball' :
          icon.includes('10ball') ? '10ball' : icon.includes('jpa-9ball') ? 'jpa9' :
          icon.includes('14-1') ? 'straightPool' : icon.includes('3cushion') ? 'threeCushion' : 'rotation';
        const accessibility = {};
        $$('#cueDisciplineSwitcherV1 [data-discipline]').forEach(button => {
          accessibility[button.dataset.discipline] = button.getAttribute('aria-label') || button.textContent.trim();
        });
        return {
          hasInProgressMatch:Boolean(card && !card.hidden),
          player1Name:value('cueResumePlayer1V1') || 'Player 1',
          player2Name:value('cueResumePlayer2V1') || 'Player 2',
          player1AvatarSource:attr('cueResumePlayer1AvatarV4', 'src'),
          player2AvatarSource:attr('cueResumePlayer2AvatarV4', 'src'),
          inProgressDiscipline:discipline,
          labels:{
            home:t('nav.home', null, 'ホーム'), players:t('nav.player', null, 'プレーヤー'),
            history:t('nav.history', null, '履歴'), settings:t('nav.settings', null, '設定'),
            resumeAction:t('home.resume.action', null, '再開'),
            resumeAccessibilityLabel:card?.getAttribute('aria-label') || t('home.resume.aria', null, '中断中の試合を再開'),
            disciplineAccessibility:accessibility
          }
        };
      };

      const playersPayload = force => {
        const all = playersReadOnly();
        const raw = recordsRaw(), signature = raw + '|' + language();
        const includeRecords = force || sent.players !== signature;
        sent.players = signature;
        const records = includeRecords ? readMatchRecords().map(record => summary(record, false)) : null;
        return {
          isPro:isPro(), players:all.map(playerData), records,
          labels:{
            title:t('player.title'), searchPlaceholder:t('player.search.management'),
            count:t('player.count', {count:all.length}), addAccessibility:t('player.add.aria'),
            primaryBadge:t('player.badge.primary'), emptyLine1:t('player.empty.line1'), emptyLine2:t('player.empty.line2'),
            emptyNoMatch:t('player.empty.noMatch'), rowInfoAccessibility:t('player.row.infoAria', {name:PH}),
            rowEditAccessibility:t('player.row.editAria', {name:PH})
          }
        };
      };

      const historyPayload = force => {
        const all = readMatchRecords();
        const eligible = window.CueScoreRecordAccess?.getEligibleRecords(all) || all;
        const filtered = filteredMatchRecordsV31(eligible).filtered;
        const raw = recordsRaw(), signature = raw + '|' + language();
        const includeRecords = force || sent.history !== signature;
        sent.history = signature;
        const hidden = window.CueScoreMatchSharingUiV1?.hiddenPastCount?.(all, eligible) || 0;
        const receive = document.getElementById('matchSharingReceiveV1');
        return {
          isPro:isPro(), selectedDiscipline:String(lexical('recordsDisciplineV2', 'all') || 'all'),
          receiveVisible:Boolean(receive && !receive.hidden), hiddenPastCount:hidden,
          players:playersReadOnly().map(playerData),
          records:includeRecords ? all.map(record => summary(record, true)) : null,
          labels:{
            title:t('p3.3c64e363'), receive:t('p3.e6ee8921'), receiveAccessibility:t('p3.5b044f8c'),
            filterAccessibility:t('p3.58008e3c'), all:t('p3.c15ccc4d'),
            count:t('p3.d8d0de1a', {length:filtered.length, count:filtered.length}),
            emptyLine1:t('p3.a86a66a4'), emptyLine2:t('p3.f5844caf'), emptyForFilter:t('p3.801b2484'),
            loadMoreTemplate:t('p3.28c2efa1', {min:PH}),
            hiddenPastTitle:hidden ? t('p3.190c8bee', {hiddenPastCountV1:hidden, count:hidden}) : null,
            hiddenPastBody:hidden ? t('p3.f4e7bca8') + '\n' + t('p3.cde99374') : null,
            hiddenPastAction:hidden ? t('p3.8efce958') : null,
            hiddenPastAccessibility:hidden ? t('p3.23ecc146', {hiddenPastCountV1:hidden, count:hidden}) : null
          },
          oracleIds:filtered.map(record => String(record.id || ''))
        };
      };

      const settingsPayload = () => {
        const root = $('.settings-formal-shell-v1');
        if (!root) return null;
        const planState = $('[data-settings-plan-state]', root), planAction = $('[data-settings-plan-action]', root);
        const status = planState?.classList.contains('is-pro') ? 'pro' : planState?.classList.contains('is-unknown') ? 'unknown' : 'free';
        const dataRows = $$('[data-settings-action]', root).filter(button => !button.hidden).map(button => ({
          action:String(button.dataset.settingsAction),
          title:text($('.settings-data-copy-v1 strong', button)),
          subtitle:text($('.settings-data-copy-v1 span', button)),
          proBadge:button.querySelector('.cue-pro-badge-v1') ? (text(button.querySelector('.cue-pro-badge-v1')) || 'Pro') : null,
          disabled:button.getAttribute('aria-disabled') === 'true'
        }));
        const infoRows = [['language','[data-settings-open-language]'],['about','[data-cuescore-about]'],
          ['terms','[data-settings-legal="terms.html"]'],['privacy','[data-settings-legal="privacy.html"]']]
          .map(([kind, selector]) => { const button = $(selector, root); return button ? {kind, title:text(button.querySelector('span'))} : null; })
          .filter(Boolean);
        const sections = $$('.settings-formal-section-title-v1', root).map(text);
        return {
          title:t('settings.title'),
          plan:{sectionTitle:sections[0] || t('p3.8eec3c60'), accessibility:t('p3.6c5da7f9'), label:text(planState), status,
            actionLabel:text($('[data-settings-plan-action-label]', root)), actionEnabled:Boolean(planAction && !planAction.disabled)},
          dataTitle:sections[1] || t('settings.section.data'), dataRows,
          infoTitle:sections[2] || t('settings.section.appInfo'), infoRows,
          legalNote:$('.settings-legal-note-v1', root) ? text($('.settings-legal-note-v1', root)) : null,
          copyright:text($('.settings-copyright-v1', root))
        };
      };

      const setupPayload = () => {
        const selection = window.getCueScoreHomeSelectionV1?.() || {};
        const discipline = String(selection.disciplineId || 'rotation');
        const players = [1, 2].map(n => {
          const name = String(document.getElementById(`p${n}Name`)?.value || '').trim();
          const input = document.getElementById(`p${n}Race`);
          const row = $(`[data-race-target="p${n}Race"]`);
          const target = row?.querySelector('.jpa-target-v1');
          const select = document.getElementById(`p${n}PlayerSearchBtn`);
          const goal = Number(input?.value);
          return {
            slot:n, badge:t(n === 1 ? 'p3.873e0204' : 'p3.890ca109'), name,
            displayName:text(document.getElementById(`p${n}NameDisplayV1`)) || name, isEmpty:!name,
            avatarSource:select?.querySelector('img')?.getAttribute('src') || 'assets/icons/avatar/default/avatar_default_silhouette.png',
            selectAccessibility:select?.getAttribute('aria-label') || '',
            goalLabel:text(row?.querySelector('.goal-label-v1')) || 'Race to',
            goalDisplay:text(document.getElementById(`p${n}RaceDisplayV2`)),
            goalValue:Number.isInteger(goal) ? goal : null,
            jpaSkill:discipline === 'jpa9' ? Number(input?.dataset.jpaSl || 5) : null,
            jpaTarget:target && !target.hidden ? text(target) : null,
            goalAccessibility:row?.getAttribute('aria-label') || ''
          };
        });
        const clockSection = $('.cue-sc-setup'), clockApi = window.CueScoreShotClockV1, clockState = clockApi?.debug?.();
        const shotClock = clockSection && clockApi && clockState ? {
          title:text($('.cue-sc-setup-title', clockSection)), subtitle:text($('.cue-sc-setup-sub', clockSection)),
          enabled:clockState.enabled === true, baseLabel:t('shotclock.baseTime'), extLabel:t('shotclock.extTime'),
          base:Number(clockState.base) || 0, ext:Number(clockState.ext) || 0, unit:t('shotclock.sec'),
          bases:[...(clockApi.BASES || [])], exts:[...(clockApi.EXTS || [])]
        } : null;
        const start = document.getElementById('startGameBtn'), reason = document.getElementById('cueSetupReasonV1');
        return {
          discipline, disciplineName:text(document.getElementById('cueSelectedGameNameV1')), players, shotClock,
          startEnabled:Boolean(start && !start.disabled),
          reason:reason && !reason.hidden ? (reason.getAttribute('aria-label') || text(reason)) : null,
          labels:{
            newMatch:'', back:t('p3.84d5e4af'), swap:t('p3.021ed989'), swapAccessibility:t('p3.f04dfe76'),
            start:t('p3.c3336e35'), raceTitle:t('p3.fff4ccb8'), otherOption:t('p3.7c2281ce'),
            customTitle:discipline === 'threeCushion' ? t('p3.a9b376d6') : discipline === 'straightPool' ? t('p3.46f2b91c') : t('p3.46c98663'),
            customPlaceholder:t('p3.db7b5766'), apply:t('p3.0f8e5b4d'), cancel:t('p3.269b0f92'),
            jpaTargetTemplate:t('p3.08034806', {target:PH})
          }
        };
      };

      const RACK_ACTIONS = ['jpaDeadBtnV1','proPushOutBtnV730','proSafetyBtn','proFoulBtn','proSwitchBtn','proUndoBtn'];
      const scorePayload = () => {
        const type = String(lexical('activeGameTypeV1', 'rotation'));
        const discipline = {nineBall:'9ball', tenBall:'10ball', jpa9Ball:'jpa9', straightPool:'straightPool', threeCushion:'threeCushion'}[type] || 'rotation';
        const scores = lexical('scores', {}), goals = lexical('goals', {}), current = Number(lexical('current', 1)) === 2 ? 2 : 1;
        const rows = lexical('rows', []);
        const playerNameOf = n => { try { return String(playerName(n)); } catch (_) { return text(document.getElementById(`proP${n}Name`)); } };
        const players = [1, 2].map(n => ({
          name:playerNameOf(n), avatarSource:document.getElementById(`proP${n}AvatarV2`)?.getAttribute('src') || 'assets/icons/avatar/default/avatar_default_silhouette.png',
          score:String(scores?.[n] ?? text(document.getElementById(`proP${n}Score`))), goalLabel:text(document.getElementById(`proP${n}GoalLabelV1`)),
          goal:String(goals?.[n] ?? text(document.getElementById(`proP${n}Goal`))), active:current === n
        }));
        const summaryRow = document.getElementById('jpaDeadSummaryV1');
        const status = summaryRow && !summaryRow.hidden && shown(summaryRow) ? {
          rackLabel:t('p3.e03b7761'), rack:text(document.getElementById('proRack')), inningLabel:t('p3.36e33545'),
          inning:text(document.getElementById('proInning')), deadLabel:t('p3.393999a9'), dead:text(document.getElementById('jpaDeadCountV1'))
        } : null;
        const balls = $$('#proBalls button[data-ball-number]').map(button => ({
          number:Number(button.dataset.ballNumber), used:button.classList.contains('used'), disabled:Boolean(button.disabled),
          accessibility:button.getAttribute('aria-label') || button.dataset.ballNumber
        }));
        const actions = RACK_ACTIONS.map(id => document.getElementById(id)).filter(button => button && !button.hidden && shown(button)).map(button => ({
          id:button.id, label:text(button.querySelector('span')) || text(button), disabled:Boolean(button.disabled),
          accessibility:button.getAttribute('aria-label') || text(button.querySelector('span')) || text(button)
        }));
        const item = value => typeof value === 'number' ? {kind:'ball', number:value} :
          (value && typeof value === 'object' && value.type === 'jpa_dead') ? {kind:'dead', number:Number(value.ball)} : {kind:'symbol', symbol:String(value)};
        const log = (Array.isArray(rows) ? rows : []).map((row, index) => ({
          rack:Number(row.rack) || 1, label:String(row.label ?? ''), p1:(row.p1 || []).map(item), p2:(row.p2 || []).map(item), active:index === rows.length - 1
        }));
        const overlay = document.getElementById('breakResultOverlayV61');
        let breakPrompt = null;
        if (overlay && shown(overlay)) {
          const segment = n => document.getElementById(`breakPlayerP${n}V1`);
          breakPrompt = {
            lead:text($('.break-result-lead-v1', overlay)), backAccessibility:document.getElementById('breakResultBackV3')?.getAttribute('aria-label') || '',
            breaker:segment(2)?.getAttribute('aria-checked') === 'true' ? 2 : 1,
            players:[1, 2].map(n => ({slot:n, name:text(document.getElementById(`breakPlayerP${n}NameV1`)),
              avatarSource:document.getElementById(`breakPlayerP${n}AvatarV1`)?.getAttribute('src') || 'assets/icons/avatar/default/avatar_default_silhouette.png',
              selected:segment(n)?.getAttribute('aria-checked') === 'true'})),
            balls:$$('#breakBallGridV696 [data-break-ball]').filter(shown).map(button => ({
              number:Number(button.dataset.breakBall), selected:button.classList.contains('selected-v696'), disabled:Boolean(button.disabled)})),
            scratchLabel:text($('#breakScratchToggleV696 span')), scratchOn:document.getElementById('breakScratchToggleV696')?.getAttribute('aria-pressed') === 'true',
            pushOutVisible:shown(document.getElementById('breakPushOutToggleV695')), pushOutLabel:text(document.getElementById('breakPushOutToggleV695')),
            pushOutOn:document.getElementById('breakPushOutToggleV695')?.getAttribute('aria-pressed') === 'true',
            saveLabel:text(document.getElementById('breakResultSaveV695')) || 'OK', saveEnabled:!document.getElementById('breakResultSaveV695')?.disabled
          };
        }
        return {
          discipline, title:text(document.getElementById('proGameTitleV1')), startTime:text(document.getElementById('proStartTime')),
          backAccessibility:document.getElementById('proGameBackBtn')?.getAttribute('aria-label') || '',
          players, turnArrowToward:current, status, balls, actions, log, breakPrompt,
          ballColors:Object.fromEntries(Object.entries(window.CueScoreBallIcon?.colors || {}).map(([key, value]) => [String(key), String(value)]))
        };
      };

      /* Every visible control on the score screen must be one that the SwiftUI board renders; otherwise the legacy screen is used. */
      const scoreControlsKnown = () => {
        const screen = document.getElementById('proGameScreen');
        const known = new Set(['proGameBackBtn', ...RACK_ACTIONS]);
        const breakKnown = new Set(['breakResultBackV3','breakPlayerP1V1','breakPlayerP2V1','breakScratchToggleV696','breakPushOutToggleV695','breakResultSaveV695']);
        const inGame = $$('button,input,select,textarea,[role="button"],[role="switch"]', screen).filter(shown)
          .every(control => known.has(control.id) || control.closest('#proBalls') || control.closest('#breakResultOverlayV61'));
        const overlay = document.getElementById('breakResultOverlayV61');
        const inBreak = !overlay || !shown(overlay) || $$('button,input,select,textarea', overlay).filter(shown)
          .every(control => breakKnown.has(control.id) || control.hasAttribute('data-break-ball'));
        const extraDock = $$('body > *').some(node => node !== screen && /cue-sc-/.test(String(node.className)) && shown(node));
        return inGame && inBreak && !extraDock;
      };

      const routeOf = () => {
        const nav = window.CueScoreNavigationPhase1;
        const app = $('.app'), home = document.getElementById('cueHomeV1');
        const game = document.getElementById('proGameScreen');
        const gameVisible = shown(game);
        const setupActive = Boolean(home?.classList.contains('match-setup-active-v3'));
        const modalReason = allowed => {
          const open = openModals(allowed);
          return open.length ? 'dialog:' + open.map(element => element.id || String(element.className).slice(0, 40)).join(',') : null;
        };
        if (gameVisible) {
          const breakOverlay = document.getElementById('breakResultOverlayV61');
          if (lexical('activeGameTypeV1', '') === 'threeCushion') return ['legacy', 'score-three-cushion'];
          const modal = modalReason([breakOverlay]);
          if (modal) return ['legacy', 'score-' + modal];
          if (!document.getElementById('proSummary')?.classList.contains('hidden')) return ['legacy', 'score-summary'];
          if (!scoreControlsKnown()) return ['legacy', 'score-unknown-control'];
          return ['score', null];
        }
        const dialogVisible = Boolean(modalReason([]));
        const normalHome = nav?.state?.active === 'home' && home && !setupActive && !gameVisible && !dialogVisible;
        const screen=normalHome?'home':null;
        if (screen === 'home') return hitInside([home, app]) ? ['home', null] : ['legacy', 'home-covered:' + lastHitMiss];
        const playerViewOpen = shown(document.getElementById('playerLibraryOverlay')) || shown(document.getElementById('playerStatsOverlay')) ||
          $$('.player-journey-overlay-v2,.pd12-trends').some(shown);
        const otherRootOpen = app?.classList.contains('records-mode') || app?.classList.contains('settings-mode');
        /* The setup screen lives under the Home root; the tab state can briefly stay on "player" after the opponent picker closes. */
        if (setupActive && !otherRootOpen && (nav?.state?.active === 'home' || !playerViewOpen)) {
          const modal = modalReason([]);
          if (modal) return ['legacy', 'setup-' + modal];
          if (shown(document.getElementById('playerLibraryOverlay'))) return ['legacy', 'setup-player-picker'];
          if (!document.getElementById('newMatchRacePickerV1')?.classList.contains('hidden')) return ['legacy', 'setup-race-sheet'];
          if (shown($('.match-player-guide-v18'))) return ['legacy', 'setup-guide'];
          return hitInside([app, document.getElementById('cueSetupFooterV1')]) ? ['setup', null] : ['legacy', 'setup-covered'];
        }
        if (nav?.state?.active === 'player') {
          const overlay = document.getElementById('playerLibraryOverlay');
          const modal = modalReason([overlay]);
          if (modal) return ['legacy', 'player-' + modal];
          const management = lexical('playerLibraryModeV145', '') === 'management';
          if (management && shown(overlay) && shown(document.getElementById('playerLibraryMain')) && !shown(document.getElementById('playerEditor')) &&
              !shown(document.getElementById('playerStatsOverlay')) && !$$('.player-journey-overlay-v2,.pd12-trends').some(shown) && hitInside([overlay]))
            return ['players', null];
          return ['legacy', 'player-subscreen'];
        }
        if (nav?.state?.active === 'history') {
          const records = document.getElementById('recordsScreen');
          const modal = modalReason([records]);
          if (modal) return ['legacy', 'history-' + modal];
          const defaults = lexical('recordsActiveFilterV31', 'all') === 'all' && !lexical('recordsSearchQueryV31', '') &&
            !lexical('recordsCategoryFilterV38', '') && !lexical('recordsSeasonFilterV38', '');
          if (app?.classList.contains('records-mode') && shown(records) && !shown(document.getElementById('recordDetailOverlay')) && defaults && hitInside([records]))
            return ['history', null];
          return ['legacy', 'history-subscreen'];
        }
        if (nav?.state?.active === 'settings') {
          const settingsScreen = document.getElementById('settingsScreen');
          const modal = modalReason([settingsScreen]);
          if (modal) return ['legacy', 'settings-' + modal];
          const shell = $('.settings-formal-shell-v1');
          if (app?.classList.contains('settings-mode') && shown(shell) && !document.body.classList.contains('cue-legal-open-v1') && hitInside([shell]))
            return ['settings', null];
          return ['legacy', 'settings-subscreen'];
        }
        return ['legacy', dialogVisible ? modalReason([]) : 'unknown'];
      };

      window.__polysciasState = force => {
        const [route, legacyReason] = routeOf();
        const state = {route, legacyReason, home:homeSnapshot(), players:null, history:null, settings:null, setup:null, score:null, toast:null, oracle:null};
        try {
          if (route === 'players') {
            state.players = playersPayload(force);
            if (window.__polysciasDebugOracle) {
              const all = playersReadOnly();
              state.oracle = {playerOrder:(window.CueScorePlayerLibraryOrderV1?.orderPlayers(all, player => recordsForRegisteredPlayer(player)) || all).map(player => String(player.id))};
            }
          } else if (route === 'history') {
            const payload = historyPayload(force);
            if (window.__polysciasDebugOracle) state.oracle = {historyIds:payload.oracleIds};
            delete payload.oracleIds;
            state.history = payload;
          } else if (route === 'settings') state.settings = settingsPayload();
          else if (route === 'setup') state.setup = setupPayload();
          else if (route === 'score') state.score = scorePayload();
        } catch (error) {
          state.route = 'legacy';
          state.legacyReason = 'payload-error:' + String(error?.message || error);
        }
        const toast = $$('.toast.show').filter(shown).pop();
        if (toast && state.route !== 'legacy') state.toast = {title:text(toast.querySelector('strong')), message:text(toast.querySelector('span'))};
        return JSON.stringify(state);
      };

      const click = selector => { const element = typeof selector === 'string' ? $(selector) : selector; if (!element || element.disabled) return false; element.click(); return true; };
      const css = value => (window.CSS?.escape ? CSS.escape(String(value)) : String(value).replace(/["\\]/g, '\\$&'));
      window.__polysciasCommand = (name, argument) => {
        switch (name) {
          case 'playerOpen': return click(`#playerLibraryList [data-stats-player="${css(argument)}"]`);
          case 'playerEdit': return click(`#playerLibraryList [data-edit-player="${css(argument)}"]`);
          case 'playerAdd': return click('#playerLibraryAddBtn');
          case 'historyFilter': return click(`[data-records-discipline-v2="${css(argument)}"]`);
          case 'historyOpen': if (typeof openHistoricalRecord === 'function') { openHistoricalRecord(String(argument)); return true; } return false;
          case 'historyReceive': return click('#matchSharingReceiveV1');
          case 'historyProLimit': return click('[data-pro-history-limit]');
          case 'settings': {
            const map = {plan:'[data-settings-plan-action]', export:'[data-settings-action="export"]', restore:'[data-settings-action="restore"]',
              delete:'[data-settings-action="delete"]', language:'[data-settings-open-language]', about:'[data-cuescore-about]',
              terms:'[data-settings-legal="terms.html"]', privacy:'[data-settings-legal="privacy.html"]'};
            return map[argument] ? click(map[argument]) : false;
          }
          case 'setupBack': return click('#cueMatchSetupBackV3');
          case 'setupPlayer': return ['1','2'].includes(String(argument)) ? click(`#p${argument}PlayerSearchBtn`) : false;
          case 'setupSwap': return click('#starterSwapBtnV1');
          case 'setupShotClock': return click('.cue-sc-setup .cue-sc-switch');
          case 'setupShotClockValue': {
            const [kind, value] = String(argument).split('|');
            const button = $(kind === 'ext' ? '.cue-sc-setup .cue-sc-val-ext' : '.cue-sc-setup .cue-sc-val-base');
            if (!button) return false;
            button.click();
            const unit = t('shotclock.sec');
            const row = $$('.cue-menu-layer-v1 .cue-menu-row-v1').find(candidate => text(candidate.querySelector('.cue-menu-text-v1')) === `${kind === 'ext' ? '+' : ''}${value} ${unit}`);
            if (row) { row.click(); return true; }
            window.CueScoreMenuV1?.close?.();
            return false;
          }
          case 'setupRace': {
            const [slot, raw] = String(argument).split('|');
            const input = document.getElementById(`p${slot === '2' ? 2 : 1}Race`);
            const discipline = window.getCueScoreHomeSelectionV1?.().disciplineId;
            if (!input || typeof openRacePickerV1 !== 'function' || typeof applyRaceValueV1 !== 'function') return {ok:false, message:''};
            if (discipline !== 'jpa9' && typeof validateNewMatchGoalV1 === 'function') {
              const validation = validateNewMatchGoalV1(discipline, raw);
              if (!validation.valid) return {ok:false, message:String(validation.message || '')};
            }
            openRacePickerV1(input);
            applyRaceValueV1(raw);
            if (!document.getElementById('newMatchRacePickerV1')?.classList.contains('hidden') && typeof closeRacePickerV1 === 'function') closeRacePickerV1();
            return {ok:true};
          }
          case 'setupStart': return click('#startGameBtn');
          case 'scoreBall': return click(`#proBalls button[data-ball-number="${Number(argument)}"]`);
          case 'scoreAction': return [...RACK_ACTIONS, 'proGameBackBtn'].includes(String(argument)) ? click(document.getElementById(String(argument))) : false;
          case 'break': {
            const [kind, value] = String(argument).split('|');
            if (kind === 'player') return click(`#breakPlayerP${value === '2' ? 2 : 1}V1`);
            if (kind === 'ball') return click(`#breakBallGridV696 [data-break-ball="${Number(value)}"]`);
            const ids = {scratch:'breakScratchToggleV696', pushout:'breakPushOutToggleV695', save:'breakResultSaveV695', back:'breakResultBackV3'};
            return ids[kind] ? click(document.getElementById(ids[kind])) : false;
          }
          default: return false;
        }
      };
      return true;
    })()
    """#
}

/// Closures the SwiftUI screens use to reach the engine through the allow-listed bridge.
struct PolysciasCommands {
    let tab: (String) -> Void
    let discipline: (String) -> Void
    let resume: () -> Void
    let perform: (String, String?) -> Void
    let race: (Int, String, @escaping (String?) -> Void) -> Void
}
