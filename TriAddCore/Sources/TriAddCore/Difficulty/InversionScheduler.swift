import Foundation

/// Decides when an *inversion stage* fires — the moment gameplay flips between
/// additive and subtractive mixing. Inversions are gated until the player has
/// ramped up a little, then become gradually more frequent, with a minimum
/// spacing so the mode never whiplashes round-to-round.
///
/// All decisions go through a `SeededRNG` so a competitive match's two clients
/// flip on exactly the same rounds.
public struct InversionScheduler: Codable, Sendable {

    /// Inversions don't appear until `d` crosses this gate.
    public var unlockD: Double = 0.20
    /// Minimum number of rounds between flips.
    public var minSpacing: Int = 6
    /// Round index of the last flip (so spacing can be enforced across calls).
    public var lastFlipRound: Int = -1_000

    public init() {}

    /// Per-round flip probability: 0 below the unlock gate, ramping from ~2%
    /// just past it to ~12% near d=1.
    public func flipProbability(_ d: Double) -> Double {
        guard d >= unlockD else { return 0 }
        let t = (min(1, d) - unlockD) / (1 - unlockD)
        return 0.02 + 0.10 * t
    }

    /// Decide whether `roundIndex` should flip. Deterministic given `rng`.
    /// Enforces `minSpacing` since `lastFlipRound`.
    public func shouldFlip(d: Double, roundIndex: Int, rng: inout SeededRNG) -> Bool {
        guard roundIndex - lastFlipRound >= minSpacing else { return false }
        return rng.nextUnit() < flipProbability(d)
    }

    /// Record that a flip happened at `roundIndex` (mutates spacing state).
    public mutating func noteFlip(at roundIndex: Int) {
        lastFlipRound = roundIndex
    }
}
