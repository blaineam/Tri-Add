import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// The iMessage extension's non-game screens and the shared match-setup UI.
/// Each is mounted in a real window with fixture state so `body` and the layout
/// pass execute; wording / outcome rules are asserted through the views'
/// derived properties rather than pixels.
@MainActor
final class IMessageScreensTests: XCTestCase {

    private func assertRenders<V: View>(_ view: V, _ what: String,
                                        file: StaticString = #filePath, line: UInt = #line) {
        let hosted = host(view)
        let fit = hosted.fittingSize()
        XCTAssertGreaterThan(fit.width, 0, "\(what) has no width", file: file, line: line)
        XCTAssertGreaterThan(fit.height, 0, "\(what) has no height", file: file, line: line)
    }

    // MARK: NewMatchView

    func testNewMatchViewRendersExpandedAndCompact() {
        assertRenders(NewMatchView(isExpanded: true, onRequestExpand: {}, onStart: { _, _ in }), "expanded setup")
        assertRenders(NewMatchView(isExpanded: false, onRequestExpand: {}, onStart: { _, _ in }), "compact card")
    }

    // MARK: WaitingView / PendingTurnView

    func testWaitingViewRendersVersusAndCoop() {
        assertRenders(WaitingView(state: MatchFixtures.match(p1Rounds: 3, p2Rounds: 2, p1Score: 960, p2Score: 1200),
                                  localSlot: .one), "waiting versus")
        assertRenders(WaitingView(state: MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 2, streak: 5),
                                  localSlot: .two), "waiting coop")
    }

    func testPendingTurnViewRendersVersusAndCoop() {
        assertRenders(PendingTurnView(state: MatchFixtures.match(p1Rounds: 2, p1Score: 300), localSlot: .one,
                                      onResend: {}), "pending versus")
        assertRenders(PendingTurnView(state: MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 2, streak: 2),
                                      localSlot: .one, onResend: {}), "pending coop")
    }

    // MARK: MatchOverView

    private func over(_ s: MatchState, _ slot: PlayerSlot, expanded: Bool = true) -> MatchOverView {
        MatchOverView(state: s, localSlot: slot, isExpanded: expanded, onRequestExpand: {}, onRematch: {})
    }

    func testMatchOverHeadlineAndTintForEveryResult() {
        let p1Wins = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400)
        XCTAssertEqual(over(p1Wins, .one).didLocalWin, true)
        XCTAssertEqual(over(p1Wins, .one).headline, String(localized: "You win! 🎉"))
        XCTAssertEqual(over(p1Wins, .one).tint, .yellow)
        XCTAssertEqual(over(p1Wins, .two).didLocalWin, false)
        XCTAssertEqual(over(p1Wins, .two).headline, String(localized: "They win"))
        XCTAssertEqual(over(p1Wins, .two).tint, .pink)

        let p2Wins = MatchFixtures.finishedVersus(p1Score: 100, p2Score: 400)
        XCTAssertEqual(over(p2Wins, .two).didLocalWin, true)
        XCTAssertEqual(over(p2Wins, .one).didLocalWin, false)

        let tie = MatchFixtures.finishedVersus(p1Score: 500, p2Score: 500)
        XCTAssertNil(over(tie, .one).didLocalWin)
        XCTAssertEqual(over(tie, .one).headline, String(localized: "Tie game"))
        XCTAssertEqual(over(tie, .one).tint, .gray)

        let coopWin = MatchFixtures.finishedCoopWin
        XCTAssertEqual(over(coopWin, .one).headline, String(localized: "Co-op win! Streak 4"))
        XCTAssertEqual(over(coopWin, .one).tint, .green)
        let coopLoss = MatchFixtures.finishedCoopLoss
        XCTAssertEqual(over(coopLoss, .one).headline, String(localized: "Streak broke at 2"))
        XCTAssertEqual(over(coopLoss, .one).tint, .red)
    }

    func testMatchOverRendersEveryVariant() {
        for expanded in [true, false] {
            assertRenders(over(MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400), .one, expanded: expanded),
                          "versus win expanded=\(expanded)")
            assertRenders(over(MatchFixtures.finishedVersus(p1Score: 100, p2Score: 400), .one, expanded: expanded),
                          "versus loss expanded=\(expanded)")
            assertRenders(over(MatchFixtures.finishedVersus(p1Score: 5, p2Score: 5), .one, expanded: expanded),
                          "tie expanded=\(expanded)")
            assertRenders(over(MatchFixtures.finishedCoopWin, .one, expanded: expanded), "coop win expanded=\(expanded)")
            assertRenders(over(MatchFixtures.finishedCoopLoss, .two, expanded: expanded), "coop loss expanded=\(expanded)")
        }
    }

    // MARK: Rematch

    func testRematchInviteAndResultViewsRender() {
        assertRenders(RematchInviteView(state: MatchFixtures.match(mode: .coop, rounds: 8, invite: true),
                                        onAccept: {}, onDecline: {}), "invite coop")
        assertRenders(RematchInviteView(state: MatchFixtures.match(rounds: 10, invite: true),
                                        onAccept: {}, onDecline: {}), "invite versus")
        assertRenders(RematchResultView(declined: true, onNewMatch: {}), "declined")
        assertRenders(RematchResultView(declined: false, onNewMatch: {}), "waiting")
    }

    // MARK: Landing chrome

    func testLandingChromeRendersCompactAndFull() {
        assertRenders(IMessageLandingBackground(), "landing background")
        assertRenders(TriAddWordmark(compact: false), "wordmark")
        assertRenders(TriAddWordmark(compact: true), "compact wordmark")
        let reduce = host(IMessageLandingBackground().environment(\._accessibilityReduceMotion, true))
        XCTAssertGreaterThan(reduce.fittingSize().width, 0, "orbs also render with reduced motion")
    }

    // MARK: MatchSetupView

    private struct SetupHarness: View {
        @State var mode: MatchMode = .competitive
        @State var rounds = 8
        var enabled = true
        var body: some View {
            MatchSetupView(mode: $mode, rounds: $rounds, ctaTitle: "Go", ctaIcon: "play.fill",
                           ctaEnabled: enabled) {}
        }
    }

    func testMatchSetupRendersEnabledAndDisabledCTA() {
        assertRenders(SetupHarness(), "setup enabled")
        assertRenders(SetupHarness(mode: .coop, rounds: 20, enabled: false), "setup disabled coop")
        assertRenders(AccentButton(title: "Start", icon: "play.fill", enabled: false) {}, "disabled accent button")
        assertRenders(SetupSectionLabel("MODE"), "section label")
    }

    func testMatchSetupDefaultRoundOptions() {
        var mode = MatchMode.competitive, rounds = 8
        let view = MatchSetupView(mode: .init(get: { mode }, set: { mode = $0 }),
                                  rounds: .init(get: { rounds }, set: { rounds = $0 }),
                                  ctaTitle: "Go", ctaIcon: "play.fill") {}
        XCTAssertEqual(view.roundOptions, [5, 8, 10, 15, 20])
        XCTAssertTrue(view.ctaEnabled)
    }

    // MARK: Test-mode scene (DEBUG)

    func testUITestSceneRendersEveryIMessageScreen() {
        let scenes = ["imessage", "imessageCoop", "imessageCompact", "imessageFinished",
                      "imessageNewMatch", "imessageNewMatchCompact", "imessageWaiting", "imessagePending",
                      "imessageMatchOver", "imessageMatchOverCoop", "imessageMatchOverCompact",
                      "imessageRematchInvite", "imessageRematchDeclined", "imessageRematchWaiting",
                      "nonsense"]
        for scene in scenes {
            assertRenders(UITestIMessageScene(scene: scene), "scene \(scene)")
        }
    }

    func testIMessageHostSceneSeededStates() {
        let versus = IMessageHostScene.seededState(coop: false)
        XCTAssertEqual(versus.mode, .competitive)
        XCTAssertEqual(versus.p1.score, 480)
        XCTAssertEqual(versus.p2.roundsCompleted, 8)
        let coop = IMessageHostScene.seededState(coop: true)
        XCTAssertEqual(coop.mode, .coop)
        XCTAssertEqual(coop.sharedStreak, 7)
        assertRenders(IMessageHostScene(coop: false), "host scene")
    }

    func testUITestFixturesDescribeTheDocumentedMatches() {
        let versus = UITestFixtures.finishedMatch(coop: false)
        XCTAssertEqual(versus.outcome, .player1Won)
        XCTAssertEqual(versus.p1.score, 1820)
        XCTAssertEqual(UITestFixtures.finishedMatch(coop: true).outcome, .coopSucceeded)
        let waiting = UITestFixtures.waitingMatch()
        XCTAssertEqual(waiting.p1.score, 960)
        XCTAssertEqual(waiting.p2.score, 1200)
        XCTAssertTrue(UITestFixtures.rematchInvite().rematchInvite)
    }
}
