import SwiftUI
import TriAddCore

@main
struct TriAddApp: App {
    @StateObject private var audio = AudioManager()
    @StateObject private var store = GameStore()
    @StateObject private var gameCenter = GameCenterManager()

    /// Drives the inversion-stage Light/Dark flip. nil = respect system.
    @State private var appearanceOverride: AppearanceOverride = .respectSystem
    /// The TRUE system scheme, captured only while we're NOT overriding — so our
    /// own `.preferredColorScheme` can't pollute the "opposite of system"
    /// computation (which made dark→light flip straight back to dark).
    @State private var trueSystem: ColorScheme = .dark
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(appearanceOverride: $appearanceOverride)
                .environmentObject(audio)
                .environmentObject(store)
                .environmentObject(gameCenter)
                .preferredColorScheme(resolvedScheme)
                .onAppear {
                    trueSystem = systemScheme
                    store.reporter = gameCenter
                    gameCenter.authenticate()
                    store.recordDailyPlay()
                    audio.startAmbient()
                }
                // Keep the true-system reference fresh only while respecting the
                // system (when overriding, `systemScheme` is our own value).
                .onChange(of: systemScheme) { _, s in
                    if appearanceOverride == .respectSystem { trueSystem = s }
                }
                .onChange(of: appearanceOverride) { _, o in
                    if o == .respectSystem { trueSystem = systemScheme }
                }
                .onChange(of: scenePhase) { _, phase in
                    // Only suspend on a true background — .inactive fires during
                    // launch transitions and the Game Center sign-in prompt, which
                    // was silencing the music on the way in.
                    switch phase {
                    case .active: audio.resume()
                    case .background: audio.suspend()
                    default: break
                    }
                }
        }
    }

    /// During an inversion stage, force the opposite of the system scheme as an
    /// unmissable signal. Otherwise return nil to respect the user's setting.
    private var resolvedScheme: ColorScheme? {
        switch appearanceOverride {
        case .respectSystem: return nil
        case .inverted:      return trueSystem == .dark ? .light : .dark
        }
    }
}
