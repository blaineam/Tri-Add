import Foundation

/// The single continuous difficulty value `d ∈ [0, 1]` that replaces the old
/// game's discrete levels. It rises smoothly during normal play and drives
/// every difficulty-dependent parameter:
///   * `channelStep`              — color granularity (coarse → fine)
///   * `paletteSize`              — how many component colors the pool draws from
///   * `distractorMaxChannelGap`  — how close wrong options sit to the answer
///   * `minPerceptualDelta`       — the ΔE floor keeping options visibly distinct
///   * `softTimeLimit`            — gentle time pressure (score decay, never fail)
///
/// Defaults are tuned so d≈0.5 feels like the old "level 30" and d≈0.9 like
/// "level 60+", but the ramp is continuous.
public struct DifficultyCurve: Codable, Sendable {

    // MARK: Progression tunables
    public var perCorrectGain: Double = 0.012
    public var perSecondGain: Double = 0.0009
    public var streakBonusGain: Double = 0.004
    public var missEaseFactor: Double = 0.5
    public var maxD: Double = 1.0

    public init() {}

    /// Advance `d` after a round. `elapsed` is seconds spent on the round.
    public func advanced(_ d: Double, correct: Bool, streak: Int, elapsed: Double) -> Double {
        var nd = d + perSecondGain * elapsed
        if correct {
            nd += perCorrectGain
            if streak > 3 { nd += streakBonusGain * Double(streak - 3) }
        } else {
            nd -= perCorrectGain * missEaseFactor
        }
        return min(maxD, max(0, nd))
    }

    /// A *purely positional* difficulty used by deterministic multiplayer, where
    /// both clients must agree on `d` at round N without sharing live state.
    /// Mirrors the felt pace of solo play (~0.012/correct) assuming steady
    /// success, capped at `maxD`.
    public func deterministicD(atRound index: Int) -> Double {
        min(maxD, Double(index) * 0.014)
    }

    // MARK: d → parameters

    /// Quantization step per channel: 0.25 (5 levels) at d=0 shrinking
    /// exponentially to 0.02 (51 levels) at d=1. Exponential so the early ramp
    /// stays gentle.
    public func channelStep(_ d: Double) -> Double {
        let coarse = 0.25, fine = 0.02
        return coarse * pow(fine / coarse, clamp(d))
    }

    /// Size of the color pool the generator samples components/distractors from.
    public func paletteSize(_ d: Double) -> Int {
        Int((6 + clamp(d) * 10).rounded())
    }

    /// How near (max-channel distance) a distractor's resulting mix may sit to
    /// the correct answer. Shrinks 0.45 → 0.12 so high-d rounds demand precision.
    public func distractorMaxChannelGap(_ d: Double) -> Double {
        let near = 0.45, far = 0.12
        return near * pow(far / near, clamp(d))
    }

    /// The perceptual floor (CIE76 ΔE) every option must keep from the answer,
    /// regardless of channel gap. 22 at d=0 down to 6.5 at d=1 — never invisible.
    public func minPerceptualDelta(_ d: Double) -> Double {
        let easy = 22.0, hard = 6.5
        return easy + (hard - easy) * clamp(d)
    }

    /// Seconds before the round's score multiplier starts decaying. Never a hard
    /// fail: 20s generous at d=0 tightening to 6s at d=1.
    public func softTimeLimit(_ d: Double) -> Double {
        let generous = 20.0, tight = 6.0
        return generous + (tight - generous) * clamp(d)
    }

    private func clamp(_ d: Double) -> Double { min(1, max(0, d)) }
}
