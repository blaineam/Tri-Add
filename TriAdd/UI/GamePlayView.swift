import MillerSuite
import SwiftUI
import MillerKit
import TriAddCore

/// The live single-player screen. Owns the `GameSession`, renders the HUD +
/// board, enforces the preview budget (which fades with difficulty), fires rich
/// celebration/awareness effects, flips the app appearance during inversions,
/// and supports pause. No per-round timer — difficulty comes from subtler colors
/// and the shrinking preview help, not a clock.
struct GamePlayView: View {
    @EnvironmentObject private var rating: RatingManager
    @Binding var appearanceOverride: AppearanceOverride
    let paintOnly: Bool
    let onGameOver: (_ score: Int, _ level: Int, _ maxD: Double) -> Void
    let onQuit: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var session: GameSession
    @State private var started = false
    @State private var inputLocked = false
    @State private var paused = false

    // Effects
    @State private var banner: FeedbackBanner?
    @State private var burst: BurstSpec?
    @State private var flash: FlashSpec?
    @State private var shake: CGFloat = 0
    @State private var lockToken = UUID()

    /// Build the session ONCE, here, so there is a single `GameSession` whose
    /// `events` stream the `.task` event loop binds to. (Previously the session
    /// was created throwaway then *reassigned* in `onAppear` to apply the mode,
    /// which left the event loop listening to a dead stream — so `inputLocked`
    /// never cleared and the board froze after the very first round.)
    init(appearanceOverride: Binding<AppearanceOverride>,
         paintOnly: Bool = false,
         session injected: GameSession? = nil,
         onGameOver: @escaping (_ score: Int, _ level: Int, _ maxD: Double) -> Void,
         onQuit: @escaping () -> Void) {
        self._appearanceOverride = appearanceOverride
        self.paintOnly = paintOnly
        self.onGameOver = onGameOver
        self.onQuit = onQuit
        // Test seam: a caller-owned session whose events drive this view.
        if let injected {
            _session = State(initialValue: injected)
            return
        }
        #if DEBUG
        if UITestMode.isActive {
            // Deterministic game for the UI tests (fixed seed / start state).
            _session = State(initialValue: UITestFixtures.session(paintOnly: paintOnly))
            return
        }
        #endif
        _session = State(initialValue: GameSession(
            seed: UInt64.random(in: .min ... .max),
            baseMode: paintOnly ? .subtractive : .additive,
            inversionsEnabled: !paintOnly))
    }

    var body: some View {
        ZStack {
            if paused {
                PauseOverlay(level: session.state.level,
                             onResume: { resume() },
                             onQuit: { audio.playMenuTap(); onQuit() })
                    .transition(.opacity)
            } else {
                gameContent
                    .background(AnimatedSpectrumBackground(opacity: 0.14))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: paused)
        // Only on a personal best — a plain game over means the player just
        // lost every life, and asking there is how you earn one star.
        .requestReviewAfterSuccess(rating, when: store.didJustSetPersonalBest && !UITestMode.isActive
                                    && PlansOffer.center.mayAskForReview)
        .task { await runEventLoop() }
        .onAppear {
            guard !started else { return }
            started = true
            // Session already built (correctly, for the chosen mode) in init —
            // just present the first round. View identity is fresh per game via
            // .id(gameID), so init ran once with a new seed for this play.
            session.start()
        }
    }

    private var gameContent: some View {
        VStack(spacing: 12) {
            HUDView(level: session.state.level,
                    lives: session.state.lives.current,
                    maxLives: LivesModel.maxLives,
                    mode: session.state.mode,
                    isInverted: session.state.isInverted,
                    onPause: { pause() })
            Spacer(minLength: 0)
            if let round = session.current {
                MixBoardView(round: round, interactive: !inputLocked,
                             previewBudget: round.previewBudget) { i, j in
                    submit(i, j)
                }
                .padding(.horizontal)
                .id(round.id)
                .modifier(ShakeEffect(animatableData: shake))
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .scale.combined(with: .opacity)))
            }
            Spacer(minLength: 0)
        }
        .overlay { if let flash { ScreenFlash(color: flash.color).id(flash.id) } }
        // Darken the whole game behind a result flourish for contrast.
        .overlay {
            Color.black
                .opacity(banner == nil ? 0 : 0.6)
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .animation(.easeInOut(duration: 0.18), value: banner?.id)
        }
        .overlay {
            if let burst {
                ParticleBurst(colors: burst.colors, count: burst.count,
                              spread: burst.spread, shapeKind: burst.kind)
                    .id(burst.id)
            }
        }
        .overlay { CelebrationBanner(banner: banner) }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: session.current?.id)
    }

    private func pause() {
        guard session.current != nil else { return }
        audio.playMenuTap()
        paused = true
    }

    private func resume() {
        audio.playMenuTap()
        paused = false
    }

    // MARK: - Submit

    private func submit(_ i: Int, _ j: Int) {
        guard session.current != nil, !inputLocked else { return }
        inputLocked = true
        audio.playColorJoin()
        guard let outcome = Self.play(pair: BubblePair(i, j), in: session,
                                      store: store, paintOnly: paintOnly) else { return }
        if outcome.gameEnded {
            // A finished game is the completed, valuable outcome — counted on
            // the way out, regardless of score. Individual correct rounds are
            // too cheap to qualify.
            if !UITestMode.isActive { rating.recordSignificantAction() }
            PlansOffer.center.finishedSomething()
        }
    }

    /// What one submitted pair did.
    struct PlayOutcome {
        let result: RoundResult
        let gameEnded: Bool
    }

    /// Submit `pair` to the session, record the round with the store (achievements,
    /// Game Center), and — when that was the last life — commit the game over.
    @MainActor
    static func play(pair: BubblePair, in session: GameSession, store: GameStore,
                     paintOnly: Bool) -> PlayOutcome? {
        guard let played = session.current else { return nil }
        let livesBefore = session.state.lives.current

        guard let result = session.submit(pair: pair) else { return nil }

        let livesAfter = session.state.lives.current
        store.recordRound(
            result: result, mode: played.mode, dReached: session.state.maxDReached,
            streak: session.state.lives.streak,
            survivedInversion: played.isInversionRound && result.correct,
            sawInversion: played.isInversionRound,
            gainedLife: livesAfter > livesBefore)

        let ended = session.current == nil
        if ended {
            store.commitGameOver(finalScore: session.state.score.score,
                                 level: session.state.level,
                                 maxD: session.state.maxDReached,
                                 paintOnly: paintOnly)
        }
        return PlayOutcome(result: result, gameEnded: ended)
    }

    // MARK: - Events → effects

    private func runEventLoop() async {
        for await event in session.events {
            audio.handle(event)
            appearanceOverride = session.state.appearanceOverride
            react(to: event)
            if case .gameOver(let score, let level, let maxD) = event {
                try? await Task.sleep(nanoseconds: 800_000_000)
                onGameOver(score, level, maxD)
            }
        }
    }

    /// The visual response to a feedback event: an optional banner, an optional
    /// particle burst, and whether to shake the board / flash the screen red.
    struct Reaction {
        var banner: FeedbackBanner?
        var burst: (colors: [Color], count: Int, spread: CGFloat, kind: ParticleBurst.Shape)?
        var shake = false
        var redFlash = false
        var lockBriefly = false
    }

    /// Pure event → effects mapping. `livesLeft` is the session's lives after
    /// the event (used by the "Missed" subline).
    static func reaction(to event: FeedbackEvent, livesLeft: Int) -> Reaction {
        var r = Reaction()
        switch event {
        case .roundPresented:
            // Brief input lock so a celebration reads before the next round.
            r.lockBriefly = true
        case .correct(let exact, let streak):
            if exact {
                r.banner = .init(kind: .perfect, headline: String(localized: "Perfect!"), subline: streak >= 3 ? String(localized: "Streak \(streak)") : nil)
                r.burst = ([.yellow, .orange, .white, .pink], 36, 220, .spark)
            } else {
                r.banner = .init(kind: .success, headline: String(localized: "Nice!"), subline: streak >= 3 ? String(localized: "Streak \(streak)") : nil)
                r.burst = ([.green, .mint, .cyan, .blue], 26, 180, .confetti)
            }
        case .incorrect:
            r.banner = .init(kind: .failure, headline: String(localized: "Missed"),
                             subline: livesLeft == 1
                                 ? String(localized: "1 life left")
                                 : String(localized: "\(livesLeft) lives left"))
            r.shake = true
            r.redFlash = true
        case .lifeGained(let reason, _):
            r.banner = .init(kind: .lifeGained, headline: String(localized: "Extra Life!"), subline: reason.headline)
            r.burst = ([.red, .pink, .white], 22, 160, .circle)
        case .inversionBegan(let to):
            r.banner = .init(kind: .inversion, headline: String(localized: "Flipped!"), subline: String(localized: "Now mixing \(to.shortLabel)"))
            r.burst = ([.purple, .indigo, .white], 30, 240, .spark)
            r.shake = true   // a jolt + the gentle theme cross-dissolve (no flash-bang)
        default:
            break
        }
        return r
    }

    private func react(to event: FeedbackEvent) {
        let r = Self.reaction(to: event, livesLeft: session.state.lives.current)
        if r.lockBriefly { lockBriefly() }
        if let b = r.banner { showBanner(b) }
        if let burst = r.burst {
            spawnBurst(colors: burst.colors, count: burst.count, spread: burst.spread, kind: burst.kind)
        }
        if r.shake { triggerShake() }
        if r.redFlash { flash = .init(color: .red) }
    }

    private func lockBriefly() {
        inputLocked = true
        let token = UUID()
        lockToken = token
        Task {
            try? await Task.sleep(nanoseconds: reduceMotion ? 250_000_000 : 500_000_000)
            if lockToken == token { inputLocked = false }
        }
    }

    private func showBanner(_ b: FeedbackBanner) {
        banner = b
        let token = b.id
        Task {
            // UI-test mode holds the banner longer so tests can read it reliably
            // (it never blocks input — the board unlocks on its own timer).
            try? await Task.sleep(nanoseconds: UITestMode.isActive ? 3_000_000_000 : 900_000_000)
            if banner?.id == token { banner = nil }
        }
    }

    private func spawnBurst(colors: [Color], count: Int, spread: CGFloat, kind: ParticleBurst.Shape) {
        guard !reduceMotion else { return }
        burst = BurstSpec(colors: colors, count: count, spread: spread, kind: kind)
    }

    private func triggerShake() {
        guard !reduceMotion else { return }
        withAnimation(.easeInOut(duration: 0.4)) { shake += 1 }
    }
}

private struct BurstSpec: Equatable {
    let id = UUID()
    let colors: [Color]
    let count: Int
    let spread: CGFloat
    let kind: ParticleBurst.Shape
    static func == (l: BurstSpec, r: BurstSpec) -> Bool { l.id == r.id }
}

private struct FlashSpec: Equatable {
    let id = UUID()
    let color: Color
}

/// Pause: the board and target are NOT rendered while paused, so you can't study
/// the puzzle with play suspended.
private struct PauseOverlay: View {
    let level: Int
    var onResume: () -> Void
    var onQuit: () -> Void
    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "pause.circle.fill").font(.system(size: 64)).foregroundStyle(.secondary)
                Text("Paused").font(.largeTitle.weight(.heavy))
                    .accessibilityIdentifier("pause.title")
                Text("Level \(level)").font(.headline).foregroundStyle(.secondary)
                    .accessibilityIdentifier("pause.level")
                VStack(spacing: 12) {
                    Button(action: onResume) {
                        Label("Resume", systemImage: "play.fill")
                            .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 16))
                            .foregroundStyle(.white)
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("pause.resume")
                    Button(action: onQuit) {
                        Label("Quit to Menu", systemImage: "house.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                    .accessibilityIdentifier("pause.quit")
                }
                .padding(.horizontal, 40)
            }
        }
    }
}
