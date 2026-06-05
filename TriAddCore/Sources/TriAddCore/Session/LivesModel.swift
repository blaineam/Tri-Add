import Foundation

/// Lives + the trackers behind the "earn lives through play" rules.
///
/// Start with 3, cap at 5. Lives are earned in five flow-matching ways
/// (`LifeGainReason`); gains over the cap are silently dropped.
public struct LivesModel: Codable, Sendable {
    public static let startingLives = 3
    public static let maxLives = 5
    public static let streakReward = 5          // every N correct → +1
    public static let scoreMilestoneStep = 1_000

    public private(set) var current: Int
    public private(set) var streak: Int
    /// Score boundary already rewarded, so we only grant once per 1,000.
    public private(set) var lastMilestoneAwarded: Int
    /// Calendar day-number of the last first-play bonus.
    public var lastDailyBonusDay: Int

    public init(current: Int = LivesModel.startingLives,
                streak: Int = 0,
                lastMilestoneAwarded: Int = 0,
                lastDailyBonusDay: Int = 0) {
        self.current = current
        self.streak = streak
        self.lastMilestoneAwarded = lastMilestoneAwarded
        self.lastDailyBonusDay = lastDailyBonusDay
    }

    public var isGameOver: Bool { current <= 0 }

    /// Apply a correct answer and return every life-gain reason it triggered
    /// (already added to `current`, capped).
    public mutating func registerCorrect(exact: Bool,
                                         survivedInversion: Bool,
                                         totalScore: Int,
                                         today: Int) -> [LifeGainReason] {
        streak += 1
        var reasons: [LifeGainReason] = []

        if streak % Self.streakReward == 0 { reasons.append(.streak5) }
        if exact { reasons.append(.perfectExact) }
        if survivedInversion { reasons.append(.survivedInversion) }

        let milestone = (totalScore / Self.scoreMilestoneStep) * Self.scoreMilestoneStep
        if milestone > lastMilestoneAwarded {
            lastMilestoneAwarded = milestone
            reasons.append(.scoreMilestone)
        }
        if today != lastDailyBonusDay {
            lastDailyBonusDay = today
            reasons.append(.firstPlayOfDay)
        }

        // Apply, honoring the cap; drop reasons that would exceed it.
        var granted: [LifeGainReason] = []
        for reason in reasons where current < Self.maxLives {
            current += 1
            granted.append(reason)
        }
        return granted
    }

    /// Apply an incorrect answer. Resets the streak, removes a life. Returns
    /// `true` if this ended the game.
    public mutating func registerIncorrect() -> Bool {
        streak = 0
        current = max(0, current - 1)
        return isGameOver
    }
}
