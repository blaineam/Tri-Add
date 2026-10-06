import SwiftUI
import TriAddCore

#if DEBUG

/// DEBUG-only fixtures behind `-UITestMode` (see `UITestMode`): deterministic
/// solo sessions and the seeded match states the in-app iMessage host scene
/// renders for the UI tests. Never compiled into Release.
@MainActor
enum UITestFixtures {

    /// The solo session for a UI-test game: fixed seed, optionally started at a
    /// given difficulty, or on a seed whose first correct answer flips mixing.
    static func session(paintOnly: Bool) -> GameSession {
        let base: MixMode = paintOnly ? .subtractive : .additive
        if UITestMode.nextRoundInverts && !paintOnly {
            return GameSession(restoring: inversionReadyState(seed: inversionSeed()))
        }
        if let d = UITestMode.startDifficulty {
            // Never flip in these games: whether a flip lands is seed-dependent,
            // and the starting-difficulty tests are about previews, not modes.
            var scheduler = InversionScheduler()
            scheduler.unlockD = 2.0
            let s = GameState(d: d, baseMode: base, level: 1, maxDReached: d,
                              scheduler: scheduler, rng: SeededRNG(seed: UITestMode.seed),
                              seed: UITestMode.seed, currentDay: GameSession.dayNumber())
            return GameSession(restoring: s)
        }
        return GameSession(seed: UITestMode.seed, baseMode: base, inversionsEnabled: !paintOnly)
    }

    /// A mid-game state (level 10, past the inversion unlock gate) with the
    /// minimum spacing satisfied, so the next round MAY flip.
    private static func inversionReadyState(seed: UInt64) -> GameState {
        GameState(d: 0.5, level: 10, maxDReached: 0.5,
                  rng: SeededRNG(seed: seed), seed: seed,
                  currentDay: GameSession.dayNumber())
    }

    /// The first seed (from the test seed upward) whose first correct answer
    /// from `inversionReadyState` flips the mode. Computed by actually playing
    /// it, so it stays correct if round generation ever changes.
    private static func inversionSeed() -> UInt64 {
        var s = UITestMode.seed
        for _ in 0..<5_000 {
            let probe = GameSession(restoring: inversionReadyState(seed: s))
            probe.start()
            if let r = probe.current {
                probe.submit(pair: r.solutionPair)
                if probe.state.isInverted { return s }
            }
            s &+= 1
        }
        return UITestMode.seed
    }

    // MARK: - iMessage screens (in-app host scene)

    static let localID = "11111111-1111-1111-1111-111111111111"

    /// A completed match. Competitive: You 1820 vs Alex 1460 (you win).
    /// Co-op: a full shared streak (success).
    static func finishedMatch(coop: Bool) -> MatchState {
        var p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"))
        var p2 = PlayerProgress(slot: .two, displayName: "Alex")
        p1.roundsCompleted = coop ? 3 : 5; p1.correctCount = coop ? 3 : 5; p1.score = coop ? 540 : 1820
        p2.roundsCompleted = coop ? 2 : 5; p2.correctCount = coop ? 2 : 4; p2.score = coop ? 360 : 1460
        var s = MatchState(mode: coop ? .coop : .competitive, seed: 0xC0FFEE_1234,
                           totalRounds: 5, p1: p1, p2: p2, iMessageOriginatorId: localID)
        s.sharedStreak = coop ? 5 : 0
        s.outcome = MatchEngine.resolvedOutcome(s)
        return s
    }

    /// An in-progress competitive match where the local player (slot one) has
    /// already played this turn's round: You 960 vs Alex 1200, 5 rounds.
    static func waitingMatch() -> MatchState {
        let p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"),
                                roundsCompleted: 3, correctCount: 3, score: 960)
        let p2 = PlayerProgress(slot: .two, displayName: "Alex",
                                roundsCompleted: 2, correctCount: 2, score: 1200)
        return MatchState(mode: .competitive, seed: 0xC0FFEE_1234, totalRounds: 5,
                          p1: p1, p2: p2, iMessageOriginatorId: localID)
    }

    /// A co-op rematch invite (no game yet), 8 rounds.
    static func rematchInvite() -> MatchState {
        MatchState(mode: .coop, seed: 0xC0FFEE_1234, totalRounds: 8,
                   p1: PlayerProgress(slot: .one, displayName: String(localized: "You")),
                   p2: PlayerProgress(slot: .two, displayName: "Alex"),
                   iMessageOriginatorId: localID, rematchInvite: true)
    }
}
#endif

extension View {
    /// UI-test determinism for the whole app: reduced motion (no idle drift, no
    /// count-up / particle animations, shorter input lock) and no implicit
    /// animations. Identity outside `-UITestMode`; absent from Release.
    @ViewBuilder
    func uiTestDeterminism() -> some View {
        #if DEBUG
        if UITestMode.isActive {
            self.environment(\._accessibilityReduceMotion, true)
                .transaction { $0.disablesAnimations = true }
                .onAppear { UIView.setAnimationsEnabled(false) }
        } else {
            self
        }
        #else
        self
        #endif
    }
}
