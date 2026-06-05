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
            // Screenshot capture hook (harmless in production; only via launch args).
            switch ScreenshotMode.scene {
            case "play": route = .playing; return
            case "tutorial": route = .tutorial; return
            case "menu": route = .menu; return
            case "results": route = .results(finalScore: 1280, level: 14, maxD: 0.62); return
            default: break
            }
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

/// Gated screenshot-capture flow. The capture pipeline launches the app with
/// `-screensPlay` / `-screensTutorial` to land on a specific App Store screen.
/// Reading only a launch argument keeps this side-effect-free: no keychain,
/// network, or real user state is touched.
enum ScreenshotMode {
    static var isActive: Bool { scene != nil }
    /// The requested ScreenshotScene ("play" / "tutorial"), if any.
    static var scene: String? {
        if CommandLine.arguments.contains("-screensPlay") { return "play" }
        if CommandLine.arguments.contains("-screensTutorial") { return "tutorial" }
        if CommandLine.arguments.contains("-screensMenu") { return "menu" }
        if CommandLine.arguments.contains("-screensResults") { return "results" }
        return nil
    }
}
