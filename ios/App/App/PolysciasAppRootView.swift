import SwiftUI

/// Root of the Polyscias SwiftUI app. Each route with a dedicated screen is rendered natively;
/// other routes are shown by the legacy WebView (the bridge hides this layer for them).
struct PolysciasNativeRootView: View {
    @ObservedObject var model: PolysciasAppModel
    @ObservedObject var homeModel: PolysciasHomeModel
    let commands: PolysciasCommands

    var body: some View {
        ZStack(alignment: .top) {
            PolysciasTheme.background.ignoresSafeArea()
            screen
            if let toast = model.state.toast, model.hasDedicatedScreen {
                PolysciasToastView(toast: toast)
                    .padding(.top, 18)
                    .transition(.opacity)
                    .allowsHitTesting(false)
                    .zIndex(10)
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.state.toast)
        .preferredColorScheme(.light)
        .accessibilityIdentifier("polyscias.native.root.\(model.state.route)")
    }

    @ViewBuilder
    private var screen: some View {
        let labels = homeModel.snapshot.labels
        switch model.state.route {
        case "players":
            if let payload = model.state.players {
                PolysciasPlayersView(
                    payload: payload, records: model.playerRecords, tabLabels: labels, onTab: commands.tab,
                    onOpen: { commands.perform("playerOpen", $0) },
                    onEdit: { commands.perform("playerEdit", $0) },
                    onAdd: { commands.perform("playerAdd", nil) }
                )
            }
        case "history":
            if let payload = model.state.history {
                PolysciasHistoryView(
                    payload: payload, records: model.historyRecords, tabLabels: labels, onTab: commands.tab,
                    onFilter: { commands.perform("historyFilter", $0) },
                    onOpen: { commands.perform("historyOpen", $0) },
                    onReceive: { commands.perform("historyReceive", nil) },
                    onProLimit: { commands.perform("historyProLimit", nil) }
                )
            }
        case "settings":
            if let payload = model.state.settings {
                PolysciasSettingsView(payload: payload, tabLabels: labels, onTab: commands.tab,
                                      onAction: { commands.perform("settings", $0) })
            }
        case "setup":
            if let payload = model.state.setup {
                PolysciasMatchSetupView(
                    payload: payload, tabLabels: labels, onTab: commands.tab,
                    onBack: { commands.perform("setupBack", nil) },
                    onSelectPlayer: { commands.perform("setupPlayer", String($0)) },
                    onSwap: { commands.perform("setupSwap", nil) },
                    onRace: commands.race,
                    onShotClockToggle: { commands.perform("setupShotClock", nil) },
                    onShotClockValue: { kind, value in commands.perform("setupShotClockValue", "\(kind)|\(value)") },
                    onStart: { commands.perform("setupStart", nil) }
                )
            }
        case "score":
            if let payload = model.state.score {
                PolysciasScoreView(
                    payload: payload,
                    onBall: { commands.perform("scoreBall", String($0)) },
                    onAction: { commands.perform("scoreAction", $0) },
                    onBreak: { kind, value in commands.perform("break", value.map { "\(kind)|\($0)" } ?? kind) }
                )
            }
        case "home":
            PolysciasHomeView(
                model: homeModel,
                onDiscipline: commands.discipline,
                onResume: commands.resume,
                onTab: commands.tab
            )
        default:
            Color.clear
        }
    }
}
