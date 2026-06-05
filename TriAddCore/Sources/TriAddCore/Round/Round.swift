import Foundation

/// One selectable color "bubble" on the board.
public struct ComponentColor: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let color: ColorValue
    public init(id: UUID, color: ColorValue) {
        self.id = id
        self.color = color
    }
}

/// The two board indices that solve a round.
public struct BubblePair: Codable, Sendable, Equatable {
    public let a: Int
    public let b: Int
    public init(_ a: Int, _ b: Int) {
        self.a = a
        self.b = b
    }
    /// Order-independent equality — (0,1) solves the same as (1,0).
    public func matchesSelection(_ x: Int, _ y: Int) -> Bool {
        (a == x && b == y) || (a == y && b == x)
    }
}

/// A single puzzle: a target color and three bubbles, exactly one pair of which
/// combines (under `mode`, at `step`) to reproduce the target.
public struct Round: Codable, Sendable, Equatable, Identifiable {
    public let id: UUID
    public let index: Int
    public let mode: MixMode
    public let target: ColorValue
    public let bubbles: [ComponentColor]
    public let step: Double
    public let d: Double
    public let isInversionRound: Bool
    /// HARD time limit (seconds) — running out loses a life.
    public let timeLimit: Double
    /// Live previews allowed before the player must commit blind.
    public let previewBudget: Int
    /// The solving pair (for tutorial hints / co-op assist). Recomputed
    /// deterministically, so it is safe to include in `Equatable`.
    public let solutionPair: BubblePair

    public init(id: UUID, index: Int, mode: MixMode, target: ColorValue,
                bubbles: [ComponentColor], step: Double, d: Double,
                isInversionRound: Bool, timeLimit: Double, previewBudget: Int,
                solutionPair: BubblePair) {
        self.id = id
        self.index = index
        self.mode = mode
        self.target = target
        self.bubbles = bubbles
        self.step = step
        self.d = d
        self.isInversionRound = isInversionRound
        self.timeLimit = timeLimit
        self.previewBudget = previewBudget
        self.solutionPair = solutionPair
    }

    /// Does selecting board indices `x` and `y` solve this round?
    public func isSolvedBy(_ x: Int, _ y: Int) -> Bool {
        guard bubbles.indices.contains(x), bubbles.indices.contains(y), x != y else {
            return false
        }
        return MixEngine.isCorrect(bubbles[x].color, bubbles[y].color,
                                   target: target, mode: mode, step: step)
    }

    /// The combined color a selection would produce (for live preview).
    public func preview(_ x: Int, _ y: Int) -> ColorValue? {
        guard bubbles.indices.contains(x), bubbles.indices.contains(y), x != y else {
            return nil
        }
        return MixEngine.combine(bubbles[x].color, bubbles[y].color, mode: mode)
    }
}

/// The outcome of a resolved round.
public struct RoundResult: Codable, Sendable, Equatable {
    public let roundID: UUID
    public let correct: Bool
    public let exact: Bool
    public let chosen: BubblePair
    public let elapsed: Double
    public let scoreAwarded: Int

    public init(roundID: UUID, correct: Bool, exact: Bool, chosen: BubblePair,
                elapsed: Double, scoreAwarded: Int) {
        self.roundID = roundID
        self.correct = correct
        self.exact = exact
        self.chosen = chosen
        self.elapsed = elapsed
        self.scoreAwarded = scoreAwarded
    }
}

extension SeededRNG {
    /// A deterministic UUID drawn from this generator — so a round rebuilt from
    /// the same seed on two devices carries the same id (keeps `Round`
    /// `Equatable` across clients for determinism tests / verification).
    mutating func nextUUID() -> UUID {
        let hi = next()
        let lo = next()
        let bytes: [UInt8] = [
            UInt8((hi >> 56) & 0xFF), UInt8((hi >> 48) & 0xFF),
            UInt8((hi >> 40) & 0xFF), UInt8((hi >> 32) & 0xFF),
            UInt8((hi >> 24) & 0xFF), UInt8((hi >> 16) & 0xFF),
            UInt8((hi >> 8) & 0xFF), UInt8(hi & 0xFF),
            UInt8((lo >> 56) & 0xFF), UInt8((lo >> 48) & 0xFF),
            UInt8((lo >> 40) & 0xFF), UInt8((lo >> 32) & 0xFF),
            UInt8((lo >> 24) & 0xFF), UInt8((lo >> 16) & 0xFF),
            UInt8((lo >> 8) & 0xFF), UInt8(lo & 0xFF)
        ]
        return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3],
                           bytes[4], bytes[5], bytes[6], bytes[7],
                           bytes[8], bytes[9], bytes[10], bytes[11],
                           bytes[12], bytes[13], bytes[14], bytes[15]))
    }
}
