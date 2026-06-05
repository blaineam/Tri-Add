import SwiftUI
import TriAddCore

@main
struct TriAddApp: App {
    @StateObject private var audio = AudioManager()
    @StateObject private var store = GameStore()
    @StateObject private var gameCenter = GameCenterManager()

    /// Drives the inversion-stage Light/Dark flip. nil = respect system.
    @State private var appearanceOverride: AppearanceOverride = .respectSystem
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
                    store.reporter = gameCenter
                    gameCenter.authenticate()
                    store.recordDailyPlay()
                    audio.startAmbient()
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
        case .inverted:      return systemScheme == .dark ? .light : .dark
        }
    }
}
