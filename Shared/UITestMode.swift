import Foundation
import SwiftUI

/// DEBUG-only deterministic mode for the XCUITest suites (TriAddUITests,
/// TriAddWatchUITests). Launching with `-UITestMode` makes the app:
///   * read/write an isolated `triadd.uitest` defaults domain, wiped and
///     re-seeded with fixtures on every launch (never the App Group / real data);
///   * skip Game Center, the rating prompt, and audio-session activation;
///   * seed every solo game deterministically and expose the solution pair as a
///     hidden accessibility element so tests can play correct / wrong pairs.
///
/// Release builds compile `isActive` to a constant `false`, so none of this is
/// reachable in a shipped binary. The App Store screenshot arguments
/// (`-screens*`, see `ScreenshotMode`) are separate and unchanged.
enum UITestMode {
    #if DEBUG
    static let isActive: Bool = CommandLine.arguments.contains("-UITestMode")
    #else
    static let isActive = false
    #endif

    /// `-UITestSeed <n>`: the solo game seed (default 0xA11CE).
    static var seed: UInt64 { value(after: "-UITestSeed").flatMap { UInt64($0) } ?? 0xA11CE }
    /// `-UITestFreshInstall`: fixtures without `tutorialDone`, so the first-run
    /// route lands in the walkthrough.
    static var freshInstall: Bool { flag("-UITestFreshInstall") }
    /// `-UITestKeepState`: don't wipe/re-seed the test domain — lets a test
    /// relaunch and observe what the previous launch persisted.
    static var keepState: Bool { flag("-UITestKeepState") }
    /// `-UITestNoBest`: fixtures with no best level/score (first game is a best).
    static var noBest: Bool { flag("-UITestNoBest") }
    /// `-UITestGameCenterSignedIn`: the Game Center stub reports signed in.
    static var gameCenterSignedIn: Bool { flag("-UITestGameCenterSignedIn") }
    /// `-UITestPacksLocked`: run the optional packs as the free app sees them
    /// (everything locked, a fake store selling each pack for $1.99). Without
    /// it the packs are all unlocked.
    static var packsLocked: Bool { flag("-UITestPacksLocked") }
    /// `-UITestScene <name>`: land directly on a screen (see RootView).
    static var scene: String? { value(after: "-UITestScene") }
    /// `-UITestStartD <0…1>`: start the solo game at this difficulty.
    static var startDifficulty: Double? { value(after: "-UITestStartD").flatMap { Double($0) } }
    /// `-UITestNextRoundInverts`: pick a seed whose first correct answer
    /// triggers an inversion flip.
    static var nextRoundInverts: Bool { flag("-UITestNextRoundInverts") }

    static let suiteName = "triadd.uitest"

    /// The isolated defaults domain used for everything in test mode. Wiped and
    /// seeded with fixtures once per launch (unless `-UITestKeepState`).
    nonisolated(unsafe) static let defaults: UserDefaults = {
        let d = UserDefaults(suiteName: suiteName) ?? .standard
        guard !keepState else { return d }
        d.removePersistentDomain(forName: suiteName)
        if !noBest {
            d.set(1480, forKey: SharedDefaults.kBestScore)
            d.set(12, forKey: SharedDefaults.kBestLevel)
            d.set(0.62, forKey: SharedDefaults.kMaxDifficulty)
        }
        d.set(!freshInstall, forKey: SharedDefaults.kTutorialDone)
        d.set(fixtureAchievementsJSON, forKey: SharedDefaults.kAchievementProgress)
        return d
    }()

    /// `AchievementProgress` JSON with a few unlocked ids (hand-written so this
    /// file needs no TriAddCore import — it also compiles into the watch app).
    /// Keys mirror the synthesized Codable shape; decode falls back to empty
    /// progress if that ever drifts, which the Settings UI test would catch.
    static let unlockedFixtureIDs = ["FirstMovie", "ExtraLife", "triadd.subtractive.first"]
    private static var fixtureAchievementsJSON: Data {
        let ids = unlockedFixtureIDs.map { "\"\($0)\"" }.joined(separator: ",")
        let json = """
        {"unlocked":[\(ids)],"wrongStreak":0,"exactStreak":0,"subtractiveCorrect":1,\
        "inversionsSurvived":0,"competitiveWins":0,"consecutiveDays":0,"lastPlayDay":0}
        """
        return Data(json.utf8)
    }

    // MARK: - Argument helpers

    private static func flag(_ name: String) -> Bool {
        isActive && CommandLine.arguments.contains(name)
    }

    private static func value(after name: String) -> String? {
        guard isActive else { return nil }
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

extension View {
    /// UI-test only: expose this (otherwise decorative) view as an accessibility
    /// element with an identifier and optional value. A no-op outside
    /// `-UITestMode`, so VoiceOver is unchanged for players.
    @ViewBuilder
    func uiTestElement(_ id: String, value: String? = nil) -> some View {
        #if DEBUG
        if UITestMode.isActive {
            self.accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(verbatim: id))
                .accessibilityIdentifier(id)
                .accessibilityValue(Text(verbatim: value ?? ""))
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// UI-test only: attach a machine-readable accessibility value (e.g.
    /// "locked" / "selected") to an existing element. No-op outside test mode.
    @ViewBuilder
    func uiTestValue(_ value: String) -> some View {
        #if DEBUG
        if UITestMode.isActive {
            self.accessibilityValue(Text(verbatim: value))
        } else {
            self
        }
        #else
        self
        #endif
    }
}
