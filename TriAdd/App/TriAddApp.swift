import SwiftUI
import TriAddCore
import MillerKit

@main
struct TriAddApp: App {
    @StateObject private var audio = AudioManager()
    // Under the DEBUG-only UI-test mode the tutorial safety-net flag must come
    // from the isolated test domain too, not the real `.standard` one.
    @StateObject private var store = GameStore(
        standard: UITestMode.isActive ? SharedDefaults.resolved : .standard)
    @StateObject private var gameCenter = GameCenterManager()
    // .game gates: 5 launches / 2 days / 5 completed games. A round survived
    // isn't the milestone — finishing a game is.
    @StateObject private var rating = RatingManager(gates: .game)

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
                .environmentObject(rating)
                .uiTestDeterminism()
                .task { if !UITestMode.isActive { rating.recordLaunch() } }
                .task {
                    // Optional packs: the App Store facts, then Player Won, whose
                    // cached answer plugs into the pack seam.
                    PlayerWon.shared.onChange = { PackStore.shared.bundlesDidChange() }
                    PackStore.shared.bundles = [PlayerWon.shared.flag]
                    guard !UnitTestHost.isActive else { return }
                    PackStore.shared.start()
                    PlayerWon.shared.start()
                }
                .onAppear {
                    store.reporter = gameCenter
                    if ProcessInfo.processInfo.environment["PROBE_NO_GC"] == nil { gameCenter.authenticate() }
                    store.recordDailyPlay()
                    audio.startAmbient()
                }
                .onChange(of: scenePhase) { _, phase in
                    // Only suspend on a true background — .inactive fires during
                    // launch transitions and the Game Center sign-in prompt, which
                    // was silencing the music on the way in.
                    switch phase {
                    case .active:
                        audio.resume()
                        if !UnitTestHost.isActive {
                            Task { await PackStore.shared.refresh(); await PlayerWon.shared.refresh() }
                        }
                    case .background: audio.suspend()
                    default: break
                    }
                }
        }
    }
}
