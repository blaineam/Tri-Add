import Foundation
import Observation
import TriAddCore

/// Best result per challenge pack, persisted with the rest of the game's
/// progress. Challenges never touch the solo leaderboards, lives or
/// achievements: they have their own bests and nothing else.
@Observable
@MainActor
final class ChallengeProgress {
    static let shared = ChallengeProgress()

    private(set) var bests: ChallengeBests
    @ObservationIgnored private let defaults: UserDefaults
    static let key = "triadd.challenge.bests"

    init(defaults: UserDefaults = SharedDefaults.resolved) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let decoded = try? JSONDecoder().decode(ChallengeBests.self, from: data) {
            bests = decoded
        } else {
            bests = ChallengeBests()
        }
    }

    func best(for pack: GamePack) -> ChallengeResult? { bests.best(for: pack.rawValue) }

    /// Records a finished run; returns true when it is a new best.
    @discardableResult
    func record(_ result: ChallengeResult) -> Bool {
        let isBest = bests.record(result)
        if isBest, let data = try? JSONEncoder().encode(bests) { defaults.set(data, forKey: Self.key) }
        return isBest
    }
}
