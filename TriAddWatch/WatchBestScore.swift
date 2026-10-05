import Foundation

/// Watch best-score persistence + tap-to-pair selection, kept free of
/// SwiftUI/WatchKit so they can be unit-tested off-device (compiled into
/// TriAddTests, like `PairDragModel`).
enum WatchBestScore {
    static let bestScoreKey = "triadd.bestScore"   // == SharedDefaults.kBestScore
    static let bestLevelKey = "triadd.bestLevel"   // == SharedDefaults.kBestLevel

    /// Persist the finished game's score / level, each only if it beats the
    /// stored best (a worse game never overwrites a personal best).
    static func commit(score: Int, level: Int, to defaults: UserDefaults) {
        if score > defaults.integer(forKey: bestScoreKey) {
            defaults.set(score, forKey: bestScoreKey)
        }
        if level > defaults.integer(forKey: bestLevelKey) {
            defaults.set(level, forKey: bestLevelKey)
        }
    }
}

/// Tap-to-pair fallback: tap one bubble, then another to submit; tapping the
/// same bubble again deselects it.
struct TapPairSelection: Equatable, Sendable {
    enum Result: Equatable, Sendable {
        case selectedFirst(Int)
        case deselected
        case pair(Int, Int)
    }

    private(set) var firstPick: Int?

    mutating func pick(_ idx: Int) -> Result {
        guard let first = firstPick else {
            firstPick = idx
            return .selectedFirst(idx)
        }
        firstPick = nil
        return first == idx ? .deselected : .pair(first, idx)
    }

    mutating func reset() { firstPick = nil }
}
