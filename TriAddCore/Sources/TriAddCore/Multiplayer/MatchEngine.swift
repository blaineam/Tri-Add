import Foundation

/// Pure transition functions for turn-based matches. Both clients run this same
/// code over the same `MatchState`, so play stays in lockstep without a server.
public enum MatchEngine {

    /// Magic constant mixed into the per-round inversion sub-stream so flip
    /// decisions are independent of the round-generation RNG.
    private static let inversionSalt: UInt64 = 0xD1B54A32D192ED03

    /// Rebuild the deterministic round at `index` for a match. Identical inputs
    /// → identical round on both devices. This is the seeding guarantee that
    /// makes competitive races fair: both players solve the exact same puzzles.
    public static func round(for match: MatchState, index: Int,
                             curve: DifficultyCurve = DifficultyCurve()) -> Round {
        var rng = SeededRNG(seed: match.seed &+ (UInt64(index) &* 0x9E3779B97F4A7C15))
        let d = curve.deterministicD(atRound: index)
        let inv = inversionState(for: match, atRound: index, curve: curve)
        return RoundGenerator(curve: curve).makeRound(index: index, d: d, mode: inv.mode,
                                                      isInversionRound: inv.isFlipRound, rng: &rng)
    }

    /// Replays inversion decisions deterministically from round 0 up to `index`,
    /// returning the active mode and whether `index` is itself a flip round.
    /// Both clients compute this identically (no shared state needed).
    static func inversionState(for match: MatchState, atRound index: Int,
                               curve: DifficultyCurve) -> (mode: MixMode, isFlipRound: Bool) {
        var scheduler = InversionScheduler()
        var inverted = false
        var isFlipRound = false
        if index >= 1 {
            for i in 1...index {
                var stepRng = SeededRNG(seed: (match.seed ^ inversionSalt) &+ UInt64(i))
                let dAtI = curve.deterministicD(atRound: i)
                if scheduler.shouldFlip(d: dAtI, roundIndex: i, rng: &stepRng) {
                    inverted.toggle()
                    scheduler.noteFlip(at: i)
                    if i == index { isFlipRound = true }
                }
            }
        }
        let mode = inverted ? match.baseMode.inverted : match.baseMode
        return (mode, isFlipRound)
    }

    /// Apply a player's round result and hand the turn over. Pure — returns the
    /// next `MatchState`.
    public static func apply(_ result: RoundResultLite, by slot: PlayerSlot,
                             to match: MatchState) -> MatchState {
        var m = match
        m.turnCounter += 1

        switch m.mode {
        case .coop:
            // Shared streak built by alternating turns. A miss breaks it and
            // ends the match.
            if result.correct {
                m.sharedStreak += 1
            } else {
                m.sharedStreakBroken = true
            }
            var p = m.progress(for: slot)
            p.roundsCompleted += 1
            if result.correct { p.correctCount += 1 }
            p.score += result.scoreAwarded
            setProgress(p, for: slot, in: &m)
            m.currentTurn = slot.opponent

        case .competitive:
            var p = m.progress(for: slot)
            p.roundsCompleted += 1
            if result.correct { p.correctCount += 1 }
            p.score += result.scoreAwarded
            setProgress(p, for: slot, in: &m)
            if slot == .one { m.resultsP1.append(result) } else { m.resultsP2.append(result) }
            m.currentTurn = slot.opponent
        }

        m.outcome = resolvedOutcome(m)
        return m
    }

    public static func isComplete(_ m: MatchState) -> Bool {
        resolvedOutcome(m) != .inProgress
    }

    public static func resolvedOutcome(_ m: MatchState) -> MatchOutcome {
        switch m.mode {
        case .coop:
            if m.sharedStreakBroken {
                return m.sharedStreak >= m.totalRounds ? .coopSucceeded : .coopFailed
            }
            let combined = m.p1.roundsCompleted + m.p2.roundsCompleted
            if m.sharedStreak >= m.totalRounds { return .coopSucceeded }
            if combined >= m.totalRounds { return .coopSucceeded }
            return .inProgress

        case .competitive:
            guard m.p1.roundsCompleted >= m.totalRounds,
                  m.p2.roundsCompleted >= m.totalRounds else { return .inProgress }
            if m.p1.score > m.p2.score { return .player1Won }
            if m.p2.score > m.p1.score { return .player2Won }
            // Tiebreak: more exact/correct answers.
            if m.p1.correctCount != m.p2.correctCount {
                return m.p1.correctCount > m.p2.correctCount ? .player1Won : .player2Won
            }
            return .tied
        }
    }

    private static func setProgress(_ p: PlayerProgress, for slot: PlayerSlot, in m: inout MatchState) {
        if slot == .one { m.p1 = p } else { m.p2 = p }
    }
}
