import SwiftUI
import TriAddCore

enum AppRoute: Equatable {
    case menu
    case playing
    case tutorial
    case results(finalScore: Int, level: Int, maxD: Double)
    case imessage(coop: Bool)
    #if DEBUG
    /// A UI-test-only iMessage screen rendered in-app (see `UITestIMessageScene`).
    case uiTestIMessage(String)
    #endif
}

struct RootView: View {
    @Binding var appearanceOverride: AppearanceOverride
    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @Environment(\.colorScheme) private var colorScheme
    /// The real system scheme, captured only while fully un-overridden (so our own
    /// `.preferredColorScheme` can't pollute it). Read here in a View — reliable,
    /// unlike reading colorScheme in the App struct.
    @State private var trueSystem: ColorScheme = .dark
    /// The scheme actually applied — switched behind a fading scrim so the flip is
    /// a smooth cross-dissolve, not a flash-bang.
    @State private var appliedOverride: AppearanceOverride = .respectSystem
    @State private var flipFade: Double = 0
    @State private var flipScrim: Color = .black
    @State private var route: AppRoute = .menu
    /// Bumped on every new game so SwiftUI gives `GamePlayView` a fresh identity
    /// (and thus a fresh randomly-seeded `GameSession`) — otherwise a "Play
    /// Again" can reuse the prior @State and replay the same color sequence.
    @State private var gameID = UUID()
    @State private var paintOnly = false
    /// Screenshot capture only (`-screensPacks`): presents the pack sheet over the menu.
    @State private var screenshotPacks = false

    var body: some View {
        ZStack {
            switch route {
            case .menu:
                MenuView(
                    onPlay: { startGame(paint: false) },
                    onPlayPaint: { startGame(paint: true) },
                    onTutorial: { route = .tutorial }
                )
            case .playing:
                GamePlayView(
                    appearanceOverride: $appearanceOverride,
                    paintOnly: paintOnly,
                    onGameOver: { score, level, maxD in
                        appearanceOverride = .respectSystem
                        route = .results(finalScore: score, level: level, maxD: maxD)
                    },
                    onQuit: {
                        appearanceOverride = .respectSystem
                        route = .menu
                    }
                )
                .id(gameID)
            case .tutorial:
                WalkthroughView(onDone: {
                    store.markTutorialDone()
                    route = .menu
                })
            case .imessage(let coop):
                IMessageHostScene(coop: coop)
            #if DEBUG
            case .uiTestIMessage(let scene):
                UITestIMessageScene(scene: scene)
            #endif
            case .results(let score, let level, let maxD):
                ResultsView(finalScore: score, level: level, maxD: maxD,
                            onPlayAgain: { startGame() },
                            onMenu: { route = .menu })
            }
        }
        .preferredColorScheme(resolvedScheme)
        // The owned Look & Sound pack (or the free classic look). Decorative
        // only: bubbles, targets and scoring never read it.
        .environment(\.spectrumPalette, PackStore.shared.effectiveLook?.palette ?? .classic)
        .onChange(of: PackStore.shared.effectiveLook) { _, look in
            audio.setMusicStyle(look?.musicStyle ?? .synthwave)
        }
        .sheet(isPresented: $screenshotPacks) { PackSheet(isPresented: $screenshotPacks) }
        .overlay {
            // Cross-dissolve scrim: covers the instant scheme switch so the
            // light↔paint flip fades in gently instead of flashing.
            flipScrim.opacity(flipFade).ignoresSafeArea().allowsHitTesting(false)
        }
        .onChange(of: colorScheme) { _, s in
            if appearanceOverride == .respectSystem && appliedOverride == .respectSystem { trueSystem = s }
        }
        .onChange(of: appearanceOverride) { _, new in
            crossDissolve(to: new)
        }
        .onAppear {
            audio.setMusicStyle(PackStore.shared.effectiveLook?.musicStyle ?? .synthwave)
            trueSystem = colorScheme   // first read = true system (no override yet)
            appliedOverride = appearanceOverride
            #if DEBUG
            if let scene = UITestMode.scene, routeUITestScene(scene) { return }
            #endif
            // Screenshot capture hook (harmless in production; only via launch args).
            switch ScreenshotMode.scene {
            case "play": route = .playing; return
            case "tutorial": route = .tutorial; return
            case "menu": route = .menu; return
            case "packs", "packsPlayerWon", "packsLifetime": route = .menu; screenshotPacks = true; return
            case "results": route = .results(finalScore: 1280, level: 14, maxD: 0.62); return
            case "imessage": route = .imessage(coop: false); return
            case "imessageCoop": route = .imessage(coop: true); return
            default: break
            }
            // First-run players go straight into the interactive walkthrough.
            route = Self.firstRunRoute(tutorialDone: store.tutorialDone, current: route)
        }
    }

    /// First-run players go straight into the interactive walkthrough; anyone
    /// who has finished it (or is already past the menu) stays put.
    static func firstRunRoute(tutorialDone: Bool, current: AppRoute) -> AppRoute {
        !tutorialDone && current == .menu ? .tutorial : current
    }

    /// The scheme to force for an override — inversion forces the opposite of
    /// the real system scheme; `nil` means respect the system.
    static func forcedScheme(for o: AppearanceOverride, trueSystem: ColorScheme) -> ColorScheme? {
        switch o {
        case .respectSystem: return nil
        case .inverted:      return trueSystem == .dark ? .light : .dark
        }
    }

    /// The scheme actually applied.
    private var resolvedScheme: ColorScheme? {
        Self.forcedScheme(for: appliedOverride, trueSystem: trueSystem)
    }

    private func targetScheme(_ o: AppearanceOverride) -> ColorScheme {
        Self.forcedScheme(for: o, trueSystem: trueSystem) ?? trueSystem
    }

    /// Fade a scrim of the destination background in, switch the scheme behind
    /// it, then fade back out — a gentle cross-dissolve for the theme flip.
    private func crossDissolve(to new: AppearanceOverride) {
        guard new != appliedOverride else { return }
        flipScrim = targetScheme(new) == .dark ? Color(white: 0.05) : .white
        withAnimation(.easeInOut(duration: 0.32)) { flipFade = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
            appliedOverride = new   // switch scheme while hidden under the scrim
            withAnimation(.easeInOut(duration: 0.5)) { flipFade = 0 }
        }
    }

    #if DEBUG
    /// `-UITestScene <name>` (UI-test mode only): land directly on a screen.
    private func routeUITestScene(_ scene: String) -> Bool {
        switch scene {
        case "menu": route = .menu
        case "play": startGame(paint: false)
        case "paint": startGame(paint: true)
        case "tutorial": route = .tutorial
        case "results": route = .results(finalScore: 1280, level: 14, maxD: 0.62)
        case let s where s.hasPrefix("imessage"): route = .uiTestIMessage(s)
        default: return false
        }
        return true
    }
    #endif

    private func startGame(paint: Bool = false) {
        paintOnly = paint
        gameID = UUID()            // fresh GameSession (new random seed) every play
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
    #if DEBUG
    /// The purchase the pack sheet opens on, for its App Review screenshot: `-screensPacksFocus <product id>`.
    static var focusProductID: String? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-screensPacksFocus"), i + 1 < args.count { return args[i + 1] }
        switch scene {
        case "packsLifetime": return PlayerWonConfig.productIDs.first { $0.hasSuffix(".ultimate.lifetime") }
        case "packsPlayerWon": return PlayerWonConfig.productIDs.first { $0.hasSuffix(".playerwon.yearly") }
        default: return nil
        }
    }
    #endif
    /// The requested ScreenshotScene ("play" / "tutorial"), if any.
    static var scene: String? {
        if CommandLine.arguments.contains("-screensPlay") { return "play" }
        if CommandLine.arguments.contains("-screensTutorial") { return "tutorial" }
        if CommandLine.arguments.contains("-screensMenu") { return "menu" }
        if CommandLine.arguments.contains("-screensPacksLifetime") { return "packsLifetime" }
        if CommandLine.arguments.contains("-screensPacksPlayerWon") { return "packsPlayerWon" }
        if CommandLine.arguments.contains("-screensPacks") { return "packs" }
        if CommandLine.arguments.contains("-screensResults") { return "results" }
        if CommandLine.arguments.contains("-screensIMessageCoop") { return "imessageCoop" }
        if CommandLine.arguments.contains("-screensIMessage") { return "imessage" }
        return nil
    }
}

/// Hosts `InMessageGameView` inside a Messages-style bubble on a chat backdrop —
/// used to capture App Store iMessage screenshots reliably (the live extension
/// renders black under headless simulator capture). Same views the real
/// extension uses, with a seeded mid-turn match.
struct IMessageHostScene: View {
    let coop: Bool
    private static let localID = "11111111-1111-1111-1111-111111111111"

    private var state: MatchState { Self.seededState(coop: coop) }

    /// The seeded mid-turn match the screenshot scene shows (also reused by the
    /// DEBUG UI-test scenes).
    static func seededState(coop: Bool) -> MatchState {
        let p1: PlayerProgress
        let p2: PlayerProgress
        if coop {
            p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"), roundsCompleted: 2, correctCount: 2, score: 360)
            p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 1, correctCount: 1, score: 180)
        } else {
            p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"), roundsCompleted: 3, correctCount: 3, score: 480)
            p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 8, correctCount: 6, score: 610)
        }
        var s = MatchState(mode: coop ? .coop : .competitive, seed: 0xC0FFEE_1234,
                           totalRounds: 8, p1: p1, p2: p2, iMessageOriginatorId: Self.localID)
        s.sharedStreak = 7
        return s
    }

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.09), Color(white: 0.04)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack {
                Spacer(minLength: 0)
                MultiplayerGameView(initialState: state, localSlot: .one,
                                    isExpanded: true, onRequestExpand: {}, onCommit: { _ in })
                    .frame(maxWidth: .infinity)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(12)
                Spacer(minLength: 0)
            }
        }
    }
}
