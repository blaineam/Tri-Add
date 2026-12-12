import Foundation

/// A curated, fixed set of puzzles. Every player who opens a challenge sees the
/// same rounds in the same order, so results are comparable and a pack can be
/// described exactly ("20 near-identical pigments"). Nothing here helps a score:
/// a challenge is variety, not advantage, and it never touches the solo
/// leaderboards or lives.
///
/// Rounds are derived from `(seed, index)` alone — round 7 never depends on how
/// rounds 1…6 were answered — so any round can be reproduced, tested, or
/// resumed independently, and the same definition yields byte-identical boards
/// on every device (it runs through the same `RoundGenerator` as solo and
/// versus play).
public struct ChallengeDefinition: Sendable, Equatable, Identifiable {
    /// Stable slug, also the pack slug in the store (`challenge-<slug>` product).
    public let id: String
    public let seed: UInt64
    public let roundCount: Int
    /// Difficulty at the first and last round; linear in between.
    public let startD: Double
    public let endD: Double
    /// Mixing mode per round, cycled. One entry = a fixed mode; two = alternating.
    public let modePattern: [MixMode]

    public init(id: String, seed: UInt64, roundCount: Int = 20, startD: Double, endD: Double,
                modePattern: [MixMode]) {
        precondition(!modePattern.isEmpty && roundCount > 0)
        self.id = id; self.seed = seed; self.roundCount = roundCount
        self.startD = startD; self.endD = endD; self.modePattern = modePattern
    }

    public func mode(at index: Int) -> MixMode { modePattern[index % modePattern.count] }

    public func difficulty(at index: Int) -> Double {
        guard roundCount > 1 else { return startD }
        let t = Double(min(max(index, 0), roundCount - 1)) / Double(roundCount - 1)
        return min(1, max(0, startD + (endD - startD) * t))
    }

    /// The round at `index` (0-based). Pure function of this definition and `index`.
    public func round(at index: Int, curve: DifficultyCurve = DifficultyCurve()) -> Round {
        var rng = SeededRNG(seed: seed &+ UInt64(index + 1) &* 0x9E37_79B9_7F4A_7C15)
        let m = mode(at: index)
        let flipped = index > 0 && mode(at: index - 1) != m
        return RoundGenerator(curve: curve).makeRound(index: index, d: difficulty(at: index), mode: m,
                                                       isInversionRound: flipped, rng: &rng)
    }

    public var rounds: [Round] { (0..<roundCount).map { round(at: $0) } }
}

/// The shipped challenge packs. Add a definition here (plus its `GamePack` case
/// in the app) to ship a new one; nothing else changes.
public enum ChallengeCatalog {
    /// 20 rounds of light mixing from a gentle start to hair-thin differences.
    public static let precision = ChallengeDefinition(
        id: "precision", seed: 0x7001_C0DE_0001, startD: 0.55, endD: 0.97, modePattern: [.additive])
    /// 20 rounds of pigment mixing, the harder half of the game.
    public static let painter = ChallengeDefinition(
        id: "painter", seed: 0x7001_C0DE_0002, startD: 0.45, endD: 0.95, modePattern: [.subtractive])
    /// Light and paint trade places every round, like an inversion stage that never ends.
    public static let gauntlet = ChallengeDefinition(
        id: "gauntlet", seed: 0x7001_C0DE_0003, startD: 0.40, endD: 0.90, modePattern: [.additive, .subtractive])

    public static let all: [ChallengeDefinition] = [precision, painter, gauntlet]

    public static func definition(id: String) -> ChallengeDefinition? { all.first { $0.id == id } }
}

/// How well a finished run went.
public struct ChallengeResult: Codable, Sendable, Equatable {
    public let challengeID: String
    public let correct: Int
    public let exact: Int
    public let roundCount: Int
    public let score: Int

    public init(challengeID: String, correct: Int, exact: Int, roundCount: Int, score: Int) {
        self.challengeID = challengeID; self.correct = correct; self.exact = exact
        self.roundCount = roundCount; self.score = score
    }

    /// 0…3. One star for 60% right, two for 80%, three for 95% (19 of 20).
    public var stars: Int {
        guard roundCount > 0 else { return 0 }
        let f = Double(correct) / Double(roundCount)
        return f >= 0.95 ? 3 : f >= 0.8 ? 2 : f >= 0.6 ? 1 : 0
    }
}

/// A live run through one challenge. No lives and no timer: a miss costs the
/// round, never the run, so a pack is always played to the end.
public struct ChallengeRun: Sendable {
    public let definition: ChallengeDefinition
    public private(set) var index = 0
    public private(set) var correct = 0
    public private(set) var exact = 0
    public private(set) var score = 0

    public static let pointsPerCorrect = 100
    public static let exactBonus = 50

    public init(_ definition: ChallengeDefinition) { self.definition = definition }

    public var isFinished: Bool { index >= definition.roundCount }
    public var current: Round? { isFinished ? nil : definition.round(at: index) }

    /// Resolve the current round with the player's chosen pair. Returns whether it was right.
    @discardableResult
    public mutating func submit(pair: BubblePair) -> Bool {
        guard let round = current else { return false }
        let ok = round.isSolvedBy(pair.a, pair.b)
        if ok {
            correct += 1
            score += Self.pointsPerCorrect
            if MixEngine.isExact(round.bubbles[pair.a].color, round.bubbles[pair.b].color,
                                 target: round.target, mode: round.mode) {
                exact += 1
                score += Self.exactBonus
            }
        }
        index += 1
        return ok
    }

    public var result: ChallengeResult {
        ChallengeResult(challengeID: definition.id, correct: correct, exact: exact,
                        roundCount: definition.roundCount, score: score)
    }
}

/// Best result per challenge. Higher score wins; ties keep the earlier record.
public struct ChallengeBests: Codable, Sendable, Equatable {
    public private(set) var byID: [String: ChallengeResult] = [:]
    public init() {}

    public func best(for id: String) -> ChallengeResult? { byID[id] }

    /// Records `result`; returns true when it is a new best.
    @discardableResult
    public mutating func record(_ result: ChallengeResult) -> Bool {
        if let old = byID[result.challengeID], old.score >= result.score { return false }
        byID[result.challengeID] = result
        return true
    }
}
