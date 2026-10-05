import Foundation
import SwiftUI
import TriAddCore

/// Persistent meta-progression: best score, max difficulty, lumens, achievement
/// progress, tutorial completion. Persists to the App Group and forwards
/// unlocks / scores to Game Center via the injected reporter.
@MainActor
final class GameStore: ObservableObject {
    @Published var bestScore: Int
    /// Set for the duration of a game-over that beat the previous best. This is
    /// the app's only genuine success moment — a plain game over means the
    /// player just lost every life, and asking for a review there earns one star.
    @Published var didJustSetPersonalBest = false
    @Published var bestLevel: Int
    @Published var maxDifficulty: Double
    @Published var lumens: Int
    @Published var tutorialDone: Bool
    @Published private(set) var achievements: AchievementProgress

    /// Set by the app once Game Center is ready, so round results report out.
    var reporter: GameCenterReporting?

    private let defaults: UserDefaults
    /// Safety-net store for the tutorial flag (see `init`). Injectable so tests
    /// never touch the host app's real `.standard` domain.
    private let standard: UserDefaults

    init(defaults: UserDefaults = SharedDefaults.resolved, standard: UserDefaults = .standard) {
        self.defaults = defaults
        self.standard = standard
        bestScore = defaults.integer(forKey: SharedDefaults.kBestScore)
        bestLevel = defaults.integer(forKey: SharedDefaults.kBestLevel)
        maxDifficulty = defaults.double(forKey: SharedDefaults.kMaxDifficulty)
        lumens = defaults.integer(forKey: SharedDefaults.kLumens)
        // Read from the shared suite OR standard — the App Group suite can fail to
        // persist until the group is provisioned, so standard is the safety net.
        tutorialDone = defaults.bool(forKey: SharedDefaults.kTutorialDone)
            || standard.bool(forKey: SharedDefaults.kTutorialDone)
        if let data = defaults.data(forKey: SharedDefaults.kAchievementProgress),
           let decoded = try? JSONDecoder().decode(AchievementProgress.self, from: data) {
            achievements = decoded
        } else {
            achievements = AchievementProgress()
        }
    }

    func markTutorialDone() {
        tutorialDone = true
        defaults.set(true, forKey: SharedDefaults.kTutorialDone)
        standard.set(true, forKey: SharedDefaults.kTutorialDone)
    }

    /// Record a resolved round and report any new unlocks to Game Center.
    func recordRound(result: RoundResult, mode: MixMode, dReached: Double,
                     streak: Int, survivedInversion: Bool, sawInversion: Bool,
                     gainedLife: Bool) {
        let newIDs = achievements.recordRound(
            correct: result.correct, exact: result.exact, mode: mode,
            dReached: dReached, currentStreak: streak,
            survivedInversion: survivedInversion, sawInversion: sawInversion,
            gainedLife: gainedLife)
        persistAchievements()
        reporter?.report(achievements: newIDs)
    }

    func recordDailyPlay() {
        let ids = achievements.recordDailyPlay(today: GameSession.dayNumber())
        persistAchievements()
        reporter?.report(achievements: ids)
    }

    func recordShare() {
        let ids = achievements.recordShare()
        persistAchievements()
        reporter?.report(achievements: ids)
    }

    func achievementsRecordCoop() {
        let ids = achievements.recordCoopComplete()
        persistAchievements()
        reporter?.report(achievements: ids)
    }

    func achievementsRecordWin() {
        let ids = achievements.recordCompetitiveWin()
        persistAchievements()
        reporter?.report(achievements: ids)
    }

    /// Called at game over to commit best level + score + max difficulty. The
    /// legacy "Rankings" leaderboard is level-based (highest level reached), so
    /// that's what we report there.
    func commitGameOver(finalScore: Int, level: Int, maxD: Double, paintOnly: Bool = false) {
        if level > bestLevel {
            bestLevel = level
            defaults.set(bestLevel, forKey: SharedDefaults.kBestLevel)
        }
        didJustSetPersonalBest = finalScore > bestScore
        if finalScore > bestScore {
            bestScore = finalScore
            defaults.set(bestScore, forKey: SharedDefaults.kBestScore)
        }
        if maxD > maxDifficulty {
            maxDifficulty = maxD
            defaults.set(maxDifficulty, forKey: SharedDefaults.kMaxDifficulty)
        }
        // Paint-only is a separate mechanic → its own dedicated leaderboard.
        // Classic play reports to the legacy Rankings board + max-difficulty.
        if paintOnly {
            reporter?.report(score: level, leaderboard: Leaderboards.paintScore)
        } else {
            reporter?.report(score: level, leaderboard: Leaderboards.highScore)
            reporter?.report(score: Int(maxD * 1000), leaderboard: Leaderboards.maxDifficulty)
        }
    }

    /// Record a finished turn-based match from the local player's side:
    /// co-op success / competitive win achievements, the lifetime-wins board,
    /// and the co-op shared-streak board.
    func recordMatchCompletion(_ s: MatchState, localSlot: PlayerSlot) {
        switch s.outcome {
        case .coopSucceeded:
            achievementsRecordCoop()
        case .player1Won where localSlot == .one,
             .player2Won where localSlot == .two:
            achievementsRecordWin()
            reporter?.report(score: 1, leaderboard: Leaderboards.multiplayerWins)
        default:
            break
        }
        if s.mode == .coop {
            reporter?.report(score: s.sharedStreak, leaderboard: Leaderboards.coopBestStreak)
        }
    }

    func addLumens(_ n: Int) {
        lumens = max(0, lumens + n)
        defaults.set(lumens, forKey: SharedDefaults.kLumens)
    }

    private func persistAchievements() {
        if let data = try? JSONEncoder().encode(achievements) {
            defaults.set(data, forKey: SharedDefaults.kAchievementProgress)
        }
    }
}

/// What `GameStore` needs from Game Center — abstracted so Core/UI don't import
/// GameKit. The real implementation is `GameCenterManager`.
@MainActor
protocol GameCenterReporting: AnyObject {
    func report(achievements ids: [String])
    func report(score: Int, leaderboard: String)
}
