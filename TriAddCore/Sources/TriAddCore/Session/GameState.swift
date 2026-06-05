import Foundation

/// A fully Codable snapshot of a solo game — persisted to the App Group so a
/// game can be resumed exactly (including the RNG position), and used to seed
/// high-score / max-difficulty reporting.
public struct GameState: Codable, Sendable {
    public var d: Double
    /// The mode a non-inverted stage uses (the player's "home" mode).
    public var baseMode: MixMode
    /// Whether an inversion stage is currently active.
    public var isInverted: Bool
    public var roundIndex: Int
    /// The player-facing progression metric: starts at 1, +1 per correct answer,
    /// effectively infinite. Reported to the legacy "Rankings" leaderboard.
    public var level: Int
    public var maxDReached: Double
    public var lives: LivesModel
    public var score: ScoreModel
    public var scheduler: InversionScheduler
    public var rng: SeededRNG
    public var seed: UInt64
    /// Calendar day-number for the first-play-of-day life bonus.
    public var currentDay: Int

    public init(d: Double = 0,
                baseMode: MixMode = .additive,
                isInverted: Bool = false,
                roundIndex: Int = 0,
                level: Int = 1,
                maxDReached: Double = 0,
                lives: LivesModel = LivesModel(),
                score: ScoreModel = ScoreModel(),
                scheduler: InversionScheduler = InversionScheduler(),
                rng: SeededRNG,
                seed: UInt64,
                currentDay: Int) {
        self.d = d
        self.baseMode = baseMode
        self.isInverted = isInverted
        self.roundIndex = roundIndex
        self.level = level
        self.maxDReached = maxDReached
        self.lives = lives
        self.score = score
        self.scheduler = scheduler
        self.rng = rng
        self.seed = seed
        self.currentDay = currentDay
    }

    /// The currently active mixing mode.
    public var mode: MixMode { isInverted ? baseMode.inverted : baseMode }

    /// How the app should present Light/Dark right now.
    public var appearanceOverride: AppearanceOverride {
        isInverted ? .inverted : .respectSystem
    }
}
