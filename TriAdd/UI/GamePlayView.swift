import SwiftUI
import TriAddCore

/// The live single-player screen. Owns the `GameSession`, renders the HUD +
/// board, runs a hard per-round countdown (timeout = lost life), enforces the
/// preview budget, fires rich celebration/awareness effects, flips the app
/// appearance during inversions, and supports an anti-cheat pause.
struct GamePlayView: View {
    @Binding var appearanceOverride: AppearanceOverride
    var onGameOver: (_ score: Int, _ level: Int, _ maxD: Double) -> Void
    var onQuit: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var session = GameSession(seed: UInt64.random(in: .min ... .max))
    @State private var started = false

    // Timer
    @State private var timeRemaining: Double = 1
    @State private var roundDuration: Double = 1
    @State private var inputLocked = false
    @State private var paused = false

    // Effects
    @State private var banner: FeedbackBanner?
    @State private var burst: BurstSpec?
    @State private var flash: FlashSpec?
    @State private var shake: CGFloat = 0

    private let tick = Timer.publish(every: 0.05, on: .main, in: .common).autoconnect()

    private var timeFraction: Double { roundDuration > 0 ? timeRemaining / roundDuration : 0 }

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
        .task { await runEventLoop() }
        .onReceive(tick) { _ in onTick() }
        .onAppear {
            guard !started else { return }
            started = true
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
                    timeFraction: timeFraction,
                    secondsRemaining: timeRemaining,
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
        // Darken the whole game behind a result flourish so it reads with strong
        // contrast — a brief, deliberate interrupt rather than a boxy card.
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

    // MARK: - Timer

    private func onTick() {
        guard !paused, !inputLocked, session.current != nil else { return }
        timeRemaining = max(0, timeRemaining - 0.05)
        if timeRemaining <= 0 {
            inputLocked = true
            session.timeUp()
        }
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
        guard let played = session.current, !inputLocked else { return }
        inputLocked = true
        audio.playColorJoin()
        let livesBefore = session.state.lives.current
        let elapsed = roundDuration - timeRemaining

        guard let result = session.submit(pair: BubblePair(i, j), elapsed: max(0, elapsed)) else { return }

        let livesAfter = session.state.lives.current
        store.recordRound(
            result: result, mode: played.mode, dReached: session.state.maxDReached,
            streak: session.state.lives.streak,
            survivedInversion: played.isInversionRound && result.correct,
            sawInversion: played.isInversionRound,
            gainedLife: livesAfter > livesBefore)

        if session.current == nil {
            store.commitGameOver(finalScore: session.state.score.score,
                                 level: session.state.level,
                                 maxD: session.state.maxDReached)
        }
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

    private func react(to event: FeedbackEvent) {
        switch event {
        case .roundPresented(let round):
            roundDuration = round.timeLimit
            timeRemaining = round.timeLimit
            // Brief interrupt so a celebration reads before the clock restarts.
            lockBriefly()
        case .correct(let exact, let streak):
            if exact {
                showBanner(.init(kind: .perfect, headline: "Perfect!", subline: streak >= 3 ? "Streak \(streak)" : nil))
                spawnBurst(colors: [.yellow, .orange, .white, .pink], count: 36, spread: 220, kind: .spark)
            } else {
                showBanner(.init(kind: .success, headline: "Nice!", subline: streak >= 3 ? "Streak \(streak)" : nil))
                spawnBurst(colors: [.green, .mint, .cyan, .blue], count: 26, spread: 180, kind: .confetti)
            }
        case .incorrect, .timeout:
            let isTimeout = { if case .timeout = event { return true } else { return false } }()
            showBanner(.init(kind: .failure, headline: isTimeout ? "Time!" : "Missed",
                             subline: "\(session.state.lives.current) \(session.state.lives.current == 1 ? "life" : "lives") left"))
            triggerShake()
            flash = .init(color: .red)
        case .lifeGained(let reason, _):
            showBanner(.init(kind: .lifeGained, headline: "Extra Life!", subline: reason.headline))
            spawnBurst(colors: [.red, .pink, .white], count: 22, spread: 160, kind: .circle)
        case .inversionBegan(let to):
            showBanner(.init(kind: .inversion, headline: "Inverted!", subline: "Now mixing \(to.shortLabel)"))
            spawnBurst(colors: [.purple, .indigo, .white], count: 30, spread: 240, kind: .spark)
            flash = .init(color: .purple)
        default:
            break
        }
    }

    private func lockBriefly() {
        inputLocked = true
        let token = UUID()
        lockToken = token
        Task {
            try? await Task.sleep(nanoseconds: reduceMotion ? 250_000_000 : 550_000_000)
            if lockToken == token { inputLocked = false }
        }
    }
    @State private var lockToken = UUID()

    private func showBanner(_ b: FeedbackBanner) {
        banner = b
        let token = b.id
        Task {
            try? await Task.sleep(nanoseconds: 900_000_000)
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

/// Anti-cheat pause: the board and target are NOT rendered while paused, and the
/// clock is frozen — so you can't study the puzzle with the timer stopped.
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
                Text("Level \(level)").font(.headline).foregroundStyle(.secondary)
                VStack(spacing: 12) {
                    Button(action: onResume) {
                        Label("Resume", systemImage: "play.fill")
                            .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 14)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 16))
                            .foregroundStyle(.white)
                    }.buttonStyle(.plain)
                    Button(action: onQuit) {
                        Label("Quit to Menu", systemImage: "house.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
                .padding(.horizontal, 40)
            }
        }
    }
}
