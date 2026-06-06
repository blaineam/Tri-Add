import SwiftUI
import TriAddCore

@main
struct TriAddApp: App {
    @StateObject private var audio = AudioManager()
    @StateObject private var store = GameStore()
    @StateObject private var gameCenter = GameCenterManager()

    /// Drives the inversion-stage Light/Dark flip. nil = respect system.
    /// Appearance resolution lives in RootView (a View) — reading
    /// `@Environment(\.colorScheme)` here in the App struct does NOT reflect the
    /// real system scheme, which is why forcing light never worked.
    @State private var appearanceOverride: AppearanceOverride = .respectSystem
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView(appearanceOverride: $appearanceOverride)
                .environmentObject(audio)
                .environmentObject(store)
                .environmentObject(gameCenter)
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
}
