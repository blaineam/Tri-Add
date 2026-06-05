import SwiftUI
import TriAddCore

enum AppRoute: Equatable {
    case menu
    case playing
    case tutorial
    case results(finalScore: Int, level: Int, maxD: Double)
}

struct RootView: View {
    @Binding var appearanceOverride: AppearanceOverride
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @State private var route: AppRoute = .menu

    var body: some View {
        ZStack {
            switch route {
            case .menu:
                MenuView(
                    onPlay: { startGame() },
                    onTutorial: { route = .tutorial }
                )
            case .playing:
                GamePlayView(
                    appearanceOverride: $appearanceOverride,
                    onGameOver: { score, level, maxD in
                        appearanceOverride = .respectSystem
                        route = .results(finalScore: score, level: level, maxD: maxD)
                    },
                    onQuit: {
                        appearanceOverride = .respectSystem
                        route = .menu
                    }
                )
            case .tutorial:
                WalkthroughView(onDone: {
                    store.markTutorialDone()
                    route = .menu
                })
            case .results(let score, let level, let maxD):
                ResultsView(finalScore: score, level: level, maxD: maxD,
                            onPlayAgain: { startGame() },
                            onMenu: { route = .menu })
            }
        }
        .onAppear {
            // Screenshot/UI hooks (harmless in production; only via launch args).
            if CommandLine.arguments.contains("-screensPlay") { route = .playing; return }
            if CommandLine.arguments.contains("-screensTutorial") { route = .tutorial; return }
            // First-run players go straight into the interactive walkthrough.
            if !store.tutorialDone && route == .menu {
                route = .tutorial
            }
        }
    }

    private func startGame() {
        appearanceOverride = .respectSystem
        route = .playing
    }
}
