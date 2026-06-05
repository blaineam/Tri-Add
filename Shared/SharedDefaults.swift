import Foundation

/// Single source of truth for the App Group-shared `UserDefaults` suite, shared
/// by the main app, the TriAddMessages extension, and the TriAddWatch app.
///
/// The id matches `IMessageMatchBridge.appGroupID` and the App Group declared
/// in all entitlements.
enum SharedDefaults {

    /// Must match the App Group capability on developer.apple.com and listed in
    /// every `.entitlements` file.
    static let appGroupID = "group.com.cenode.Tri-Add"

    /// Shared suite — nil if the App Group isn't entitled at runtime.
    /// `UserDefaults` is internally thread-safe but not marked `Sendable`;
    /// `nonisolated(unsafe)` opts this immutable reference out of the check.
    nonisolated(unsafe) static let store: UserDefaults? = UserDefaults(suiteName: appGroupID)

    /// Resolved store — shared suite if available, else `.standard`.
    static var resolved: UserDefaults { store ?? .standard }

    // Keys
    static let kBestScore = "triadd.bestScore"
    static let kBestLevel = "triadd.bestLevel"
    static let kMaxDifficulty = "triadd.maxDifficulty"
    static let kLumens = "triadd.lumens"
    static let kAchievementProgress = "triadd.achievementProgress"
    static let kTutorialDone = "triadd.tutorialDone"
    static let kMusicEnabled = "triadd.musicEnabled"
    static let kSFXEnabled = "triadd.sfxEnabled"
    static let kSavedGame = "triadd.savedGame"
}
