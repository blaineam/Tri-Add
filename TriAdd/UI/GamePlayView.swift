import SwiftUI
import TriAddCore

/// The live single-player screen. Owns the `GameSession`, renders the HUD +
/// board + feedback overlay, drives audio, and flips the app appearance during
/// inversion stages.
struct GamePlayView: View {
    @Binding var appearanceOverride: AppearanceOverride
    var onGameOver: (_ score: Int, _ maxD: Double) -> Void
    var onQuit: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var session = GameSession(seed: UInt64.random(in: .min ... .max))
    @State private var banner: FeedbackBanner?
    @State private var roundStart = Date()
    @State private var started = false

    var body: some View {
        VStack(spacing: 12) {
            HUDView(
                lives: session.state.lives.current,
                maxLives: LivesModel.maxLives,
                score: session.state.score.score,
                difficulty: session.state.d,
                mode: session.state.mode,
                isInverted: session.state.isInverted,
                onQuit: { audio.playMenuTap(); onQuit() }
            )
            Spacer(minLength: 0)
            if let round = session.current {
                MixBoardView(round: round) { i, j in
                    submit(i, j)
                }
                .padding(.horizontal)
                .id(round.id)
                .transition(reduceMotion ? .opacity : .asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .scale.combined(with: .opacity)))
            }
            Spacer(minLength: 0)
        }
        .overlay { FeedbackOverlayView(banner: banner) }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: session.current?.id)
        .task { await runEventLoop() }
        .onAppear {
            guard !started else { return }
            started = true
            session.start()
            roundStart = Date()
        }
    }

    // MARK: - Submit

    private func submit(_ i: Int, _ j: Int) {
        guard let played = session.current else { return }
        audio.playColorJoin()
        let livesBefore = session.state.lives.current
        let elapsed = Date().timeIntervalSince(roundStart)

        guard let result = session.submit(pair: BubblePair(i, j), elapsed: elapsed) else { return }

        let livesAfter = session.state.lives.current
        store.recordRound(
            result: result,
            mode: played.mode,
            dReached: session.state.maxDReached,
            streak: session.state.lives.streak,
            survivedInversion: played.isInversionRound && result.correct,
            sawInversion: played.isInversionRound,
            gainedLife: livesAfter > livesBefore)

        roundStart = Date()

        // Game over: session clears current and emitted .gameOver.
        if session.current == nil {
            store.commitGameOver(finalScore: session.state.score.score,
                                 maxD: session.state.maxDReached)
        }
    }

    // MARK: - Event loop (audio + banners + appearance flip)

    private func runEventLoop() async {
        for await event in session.events {
            audio.handle(event)
            appearanceOverride = session.state.appearanceOverride
            updateBanner(for: event)
            if case .gameOver(let score, let maxD) = event {
                // brief pause so the player registers the result
                try? await Task.sleep(nanoseconds: 700_000_000)
                onGameOver(score, maxD)
            }
        }
    }

    private func updateBanner(for event: FeedbackEvent) {
        let new: FeedbackBanner?
        switch event {
        case .correct(let exact, let streak):
            new = FeedbackBanner(kind: exact ? .perfect : .success,
                                 headline: exact ? "Perfect!" : "Correct!",
                                 subline: streak >= 3 ? "Streak \(streak)" : nil)
        case .incorrect(let lives):
            new = FeedbackBanner(kind: .failure, headline: "Not quite",
                                 subline: "\(lives) \(lives == 1 ? "life" : "lives") left")
        case .lifeGained(let reason, _):
            new = FeedbackBanner(kind: .lifeGained, headline: "Extra Life!", subline: reason.headline)
        case .inversionBegan(let to):
            new = FeedbackBanner(kind: .inversion, headline: "Inverted!",
                                 subline: "Now mixing \(to.shortLabel)")
        default:
            new = nil
        }
        guard let new else { return }
        banner = new
        let token = new.id
        Task {
            try? await Task.sleep(nanoseconds: reduceMotion ? 700_000_000 : 950_000_000)
            if banner?.id == token { banner = nil }
        }
    }
}
