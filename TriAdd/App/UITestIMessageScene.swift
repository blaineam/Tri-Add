#if DEBUG
import SwiftUI
import TriAddCore

/// DEBUG-only: renders one iMessage-extension screen in-app with a seeded match
/// (`-UITestMode -UITestScene imessage…`), so the UI tests can cover every
/// screen the extension shows without driving the real Messages app. Each
/// callback the screen fires is echoed into the `imsg.callback` marker.
struct UITestIMessageScene: View {
    let scene: String
    @State private var lastCallback = ""

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(white: 0.09), Color(white: 0.04)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            screen
            Text(verbatim: lastCallback.isEmpty ? "-" : lastCallback)
                .font(.caption2.monospaced()).foregroundStyle(.white.opacity(0.6))
                .accessibilityIdentifier("imsg.callback")
        }
    }

    private func record(_ name: String) { lastCallback = name }

    @ViewBuilder private var screen: some View {
        switch scene {
        case "imessage", "imessageCoop", "imessageCompact":
            game(IMessageHostScene.seededState(coop: scene == "imessageCoop"),
                 expanded: scene != "imessageCompact")
        case "imessageFinished":
            game(UITestFixtures.finishedMatch(coop: false), expanded: true)
        case "imessageNewMatch", "imessageNewMatchCompact":
            NewMatchView(isExpanded: scene == "imessageNewMatch",
                         onRequestExpand: { record("expand") },
                         onStart: { mode, rounds in
                             record("start:\(mode == .coop ? "coop" : "versus"):\(rounds)")
                         })
        case "imessageWaiting":
            WaitingView(state: UITestFixtures.waitingMatch(), localSlot: .one)
        case "imessagePending":
            PendingTurnView(state: UITestFixtures.waitingMatch(), localSlot: .one,
                            onResend: { record("resend") })
        case "imessageMatchOver", "imessageMatchOverCoop", "imessageMatchOverCompact":
            MatchOverView(state: UITestFixtures.finishedMatch(coop: scene == "imessageMatchOverCoop"),
                          localSlot: .one,
                          isExpanded: scene != "imessageMatchOverCompact",
                          onRequestExpand: { record("expand") },
                          onRematch: { record("rematch") })
        case "imessageRematchInvite":
            RematchInviteView(state: UITestFixtures.rematchInvite(),
                              onAccept: { record("accept") },
                              onDecline: { record("decline") })
        case "imessageRematchDeclined", "imessageRematchWaiting":
            RematchResultView(declined: scene == "imessageRematchDeclined",
                              onNewMatch: { record("newMatch") })
        default:
            Text(verbatim: "unknown scene \(scene)")
        }
    }

    private func game(_ state: MatchState, expanded: Bool) -> some View {
        MultiplayerGameView(initialState: state, localSlot: .one, isExpanded: expanded,
                            onRequestExpand: { record("expand") },
                            onCommit: { _ in record("commit") })
            .frame(maxWidth: .infinity)
            .padding(.top, 24)
    }
}
#endif
