import XCTest
import TriAddCore
@testable import Tri_Add

#if DEBUG
/// The DEBUG-only deterministic fixtures behind `-UITestMode`. Nothing here
/// depends on launch arguments being present — they must be inert by default.
@MainActor
final class UITestFixturesTests: XCTestCase {

    func testDefaultSoloSessionsAreSeededAndModeMatchesTheGameKind() throws {
        XCTAssertFalse(UITestMode.isActive)
        let classic = UITestFixtures.session(paintOnly: false)
        let paint = UITestFixtures.session(paintOnly: true)
        classic.start(); paint.start()
        XCTAssertEqual(try XCTUnwrap(classic.current).mode, .additive)
        XCTAssertEqual(try XCTUnwrap(paint.current).mode, .subtractive)
        let again = UITestFixtures.session(paintOnly: false)
        again.start()
        XCTAssertEqual(try XCTUnwrap(again.current).target, try XCTUnwrap(classic.current).target,
                       "same fixed seed, same first round")
    }

    func testFinishedCompetitiveMatchHasTheLocalPlayerWinning() {
        let s = UITestFixtures.finishedMatch(coop: false)
        XCTAssertEqual(s.mode, .competitive)
        XCTAssertEqual(s.p1.score, 1820)
        XCTAssertEqual(s.p2.score, 1460)
        XCTAssertEqual(s.outcome, .player1Won)
    }

    func testFinishedCoopMatchSucceedsWithAFullSharedStreak() {
        let s = UITestFixtures.finishedMatch(coop: true)
        XCTAssertEqual(s.mode, .coop)
        XCTAssertEqual(s.sharedStreak, 5)
        XCTAssertEqual(s.outcome, .coopSucceeded)
    }

    func testWaitingMatchAndRematchInvite() {
        let w = UITestFixtures.waitingMatch()
        XCTAssertEqual(w.p1.roundsCompleted, 3)
        XCTAssertEqual(w.p2.roundsCompleted, 2)
        XCTAssertEqual(w.outcome, .inProgress)
        XCTAssertEqual(w.iMessageOriginatorId, UITestFixtures.localID)

        let r = UITestFixtures.rematchInvite()
        XCTAssertTrue(r.rematchInvite)
        XCTAssertEqual(r.mode, .coop)
        XCTAssertEqual(r.totalRounds, 8)
    }
}
#endif
