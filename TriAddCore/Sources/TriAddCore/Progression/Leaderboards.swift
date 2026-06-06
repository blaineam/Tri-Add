import Foundation

/// Game Center leaderboard identifiers. The legacy high-score board id is kept
/// verbatim so historical scores on the existing app record carry over.
public enum Leaderboards {
    /// Legacy high-score board — exact live vendor identifier (no group prefix),
    /// verified via the ASC API on app 860253889.
    public static let highScore = "Rankings"
    /// New: highest difficulty reached, scaled ×1000 (so 1.0 → 1000).
    public static let maxDifficulty = "triadd.max.difficulty"
    /// New: best completed co-op shared streak.
    public static let coopBestStreak = "triadd.coop.streak"
    /// New: lifetime competitive wins.
    public static let multiplayerWins = "triadd.global.wins"
    /// Dedicated board for Paint-only mode (subtractive-only, no inversions) —
    /// a different mechanic, so it gets its own ranking. Level-based.
    public static let paintScore = "triadd.paint.score"

    public static let allIDs = [highScore, maxDifficulty, coopBestStreak, multiplayerWins, paintScore]
}
