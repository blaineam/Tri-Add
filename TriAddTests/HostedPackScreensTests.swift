import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// Renders the pack screens in a real window so their bodies, `onAppear`s and
/// tasks run under the environment the app injects.
@MainActor
final class HostedPackScreensTests: XCTestCase {
    private var store: GameStore!

    override func setUp() async throws {
        store = GameStore(defaults: makeIsolatedDefaults(), standard: makeIsolatedDefaults())
    }

    private func env<V: View>(_ v: V) -> some View {
        v.environmentObject(ViewHost.audio)
            .environmentObject(store!)
            .environmentObject(ViewHost.gameCenter)
    }

    func testPackSheetRendersOnPhoneAndPad() {
        assertRenders(env(PackSheet(isPresented: .constant(true))))
        assertRenders(env(PackSheet(isPresented: .constant(true))), size: CGSize(width: 1180, height: 820), dark: true)
    }

    func testChallengesListRenders() {
        assertRenders(env(ChallengesView()))
    }

    func testEveryChallengeBoardRenders() {
        for pack in GamePack.challengePacks {
            assertRenders(env(ChallengePlayView(pack: pack, onClose: {})))
        }
    }

    func testSettingsRendersTheLookSection() {
        assertRenders(env(SettingsView()))
    }

    func testBackdropRendersEveryPalette() {
        for pack in GamePack.lookPacks {
            assertRenders(AnimatedSpectrumBackground().environment(\.spectrumPalette, pack.palette))
        }
    }

    func testPlayerWonRefreshWithoutStoreIsInactive() async {
        await PlayerWon.shared.refresh()
        XCTAssertFalse(PlayerWon.shared.isActive || PlayerWon.shared.isWorking)
    }

    func testChallengeProgressPersistsBests() {
        let d = makeIsolatedDefaults()
        let p = ChallengeProgress(defaults: d)
        XCTAssertNil(p.best(for: .painter))
        let result = ChallengeResult(challengeID: "painter", correct: 17, exact: 3, roundCount: 20, score: 1850)
        XCTAssertTrue(p.record(result))
        XCTAssertFalse(p.record(ChallengeResult(challengeID: "painter", correct: 5, exact: 0, roundCount: 20, score: 500)))
        XCTAssertEqual(ChallengeProgress(defaults: d).best(for: .painter), result, "bests survive a relaunch")
        XCTAssertNil(ChallengeProgress(defaults: d).best(for: .precision))
    }
}
