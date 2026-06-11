import SwiftUI

@main
struct TriAddWatchApp: App {
    var body: some Scene {
        WindowGroup {
            WatchMixView()
        }
    }
}

/// Gated screenshot-capture flow for the watch app, mirroring the phone's
/// `ScreenshotMode` (RootView.swift): the capture pipeline launches the app
/// with `-screensBoard` / `-screensDrag` / `-screensGameOver` to land on a
/// deterministic, PII-free demo scene (fixed-seed engine, no real best
/// scores). Reading only launch arguments keeps this side-effect-free and
/// harmless in production.
enum WatchScreenshotMode {
    static var isActive: Bool { scene != nil }

    /// The requested scene ("board" / "drag" / "gameover"), if any.
    static var scene: String? {
        if CommandLine.arguments.contains("-screensBoard") { return "board" }
        if CommandLine.arguments.contains("-screensDrag") { return "drag" }
        if CommandLine.arguments.contains("-screensGameOver") { return "gameover" }
        return nil
    }
}
