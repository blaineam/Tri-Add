import XCTest
import TriAddCore
@testable import Tri_Add

/// App-target smoke tests. The deep engine coverage lives in the TriAddCore
/// package tests; this just confirms the app target links and key types wire up.
final class SmokeTests: XCTestCase {
    @MainActor
    func testGameStoreInitializes() {
        let store = GameStore()
        XCTAssertGreaterThanOrEqual(store.bestScore, 0)
    }

    func testTutorialScriptHasSteps() {
        XCTAssertFalse(TutorialScript.steps().isEmpty)
    }
}
