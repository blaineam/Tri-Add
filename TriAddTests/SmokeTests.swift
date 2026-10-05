import XCTest
import TriAddCore
@testable import Tri_Add

/// App-target smoke tests. The deep engine coverage lives in the TriAddCore
/// package tests; this just confirms the app target links and key types wire up.
final class SmokeTests: XCTestCase {
    @MainActor
    func testGameStoreInitializes() {
        // Strengthened from a tautological `bestScore >= 0`: the default
        // initializer must load from the App Group store the watch and iMessage
        // targets share (deep coverage lives in GameStoreTests).
        let store = GameStore()
        XCTAssertEqual(store.bestScore, SharedDefaults.resolved.integer(forKey: SharedDefaults.kBestScore))
        XCTAssertEqual(store.maxDifficulty, SharedDefaults.resolved.double(forKey: SharedDefaults.kMaxDifficulty))
    }

    func testTutorialScriptHasSteps() {
        XCTAssertFalse(TutorialScript.steps().isEmpty)
    }
}
