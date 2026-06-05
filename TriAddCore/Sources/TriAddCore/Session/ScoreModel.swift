import Foundation

/// Scoring + the retained "Lumens" currency carried over from the original.
///
/// Round score = base × difficultyMult × speedMult × streakMult × exactBonus.
/// Higher difficulty, faster answers, longer streaks and perfect mixes all pay
/// more, so the score curve naturally steepens the deeper you get.
public struct ScoreModel: Codable, Sendable {
    public private(set) var score: Int
    public private(set) var bestScore: Int
    public private(set) var lumens: Int

    public init(score: Int = 0, bestScore: Int = 0, lumens: Int = 0) {
        self.score = score
        self.bestScore = bestScore
        self.lumens = lumens
    }

    @discardableResult
    public mutating func award(exact: Bool, d: Double, elapsed: Double,
                               softLimit: Double, streak: Int) -> Int {
        let base = 100.0
        let diffMult = 1 + d * 2                                  // 1× … 3×
        let speedMult = max(0.5, 1 - (elapsed / max(0.001, softLimit)) * 0.5) // 0.5× … 1×
        let streakMult = 1 + Double(min(streak, 10)) * 0.1        // up to 2×
        let exactBonus = exact ? 1.25 : 1.0
        let pts = Int((base * diffMult * speedMult * streakMult * exactBonus).rounded())
        score += pts
        bestScore = max(bestScore, score)
        return pts
    }

    public mutating func addLumens(_ n: Int) {
        lumens = max(0, lumens + n)
    }

    public mutating func resetForNewGame() {
        score = 0
    }
}
