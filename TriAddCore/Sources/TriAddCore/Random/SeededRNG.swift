import Foundation

/// Splitmix64 — small, fast, deterministic generation. Not for security.
///
/// The same algorithm the sibling games use (Ridgeshot's `SeededRNG`). Every
/// piece of procedural generation in Tri-Add — round colors, distractor
/// placement, inversion scheduling — is driven through one of these so that
/// two devices given the same seed produce byte-identical rounds. That is the
/// foundation of fair turn-based competitive play.
public struct SeededRNG: RandomNumberGenerator, Sendable, Codable {
    private var state: UInt64

    public init(seed: UInt64) {
        self.state = seed == 0 ? 0x9E3779B97F4A7C15 : seed
    }

    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }

    /// A double in [0, 1) using the top 53 bits — avoids the low-bit bias of
    /// `next() % N` style draws.
    public mutating func nextUnit() -> Double {
        Double(next() >> 11) * (1.0 / 9007199254740992.0)
    }

    /// Integer in `0..<n` (n > 0).
    public mutating func nextInt(_ n: Int) -> Int {
        precondition(n > 0)
        return Int(nextUnit() * Double(n))
    }

    /// Double in `low...high`.
    public mutating func nextDouble(in range: ClosedRange<Double>) -> Double {
        range.lowerBound + nextUnit() * (range.upperBound - range.lowerBound)
    }
}
