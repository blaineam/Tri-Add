import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// `UITestMode` is DEBUG launch-flag plumbing; in a normal run it must be
/// completely inert, and its fixture domain must seed what the UI suites rely on.
@MainActor
final class UITestModeTests: XCTestCase {

    func testFlagsAreInertOutsideALaunchWithUITestMode() {
        XCTAssertFalse(UITestMode.isActive)
        XCTAssertFalse(UITestMode.freshInstall)
        XCTAssertFalse(UITestMode.keepState)
        XCTAssertFalse(UITestMode.noBest)
        XCTAssertFalse(UITestMode.gameCenterSignedIn)
        XCTAssertFalse(UITestMode.nextRoundInverts)
        XCTAssertNil(UITestMode.scene)
        XCTAssertNil(UITestMode.startDifficulty)
        XCTAssertEqual(UITestMode.seed, 0xA11CE, "default solo seed")
    }

    func testSharedDefaultsIgnoreTheTestDomainWhenInactive() {
        XCTAssertFalse(SharedDefaults.resolved === UITestMode.defaults)
    }

    func testFixtureDomainSeedsBestsTutorialAndAchievements() throws {
        let d = UITestMode.defaults
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestScore), 1480)
        XCTAssertEqual(d.integer(forKey: SharedDefaults.kBestLevel), 12)
        XCTAssertEqual(d.double(forKey: SharedDefaults.kMaxDifficulty), 0.62, accuracy: 1e-12)
        XCTAssertTrue(d.bool(forKey: SharedDefaults.kTutorialDone), "not a fresh install by default")

        // The hand-written JSON must keep decoding into the real model — if the
        // Codable shape drifts, the Settings UI tests would silently see none.
        let data = try XCTUnwrap(d.data(forKey: SharedDefaults.kAchievementProgress))
        let progress = try JSONDecoder().decode(AchievementProgress.self, from: data)
        XCTAssertEqual(Set(progress.unlocked), Set(UITestMode.unlockedFixtureIDs))
    }

    func testViewHelpersAreTransparentOutsideTestMode() {
        let decorated = Text("x").uiTestElement("id", value: "v").uiTestValue("selected")
        let hosted = host(decorated)
        XCTAssertGreaterThan(hosted.fittingSize().width, 0)
    }
}
