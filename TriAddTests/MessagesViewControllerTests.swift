import XCTest
import Messages
import TriAddCore
@testable import Tri_Add

/// The iMessage extension controller: conversation state → screen routing,
/// the pending-turn re-send flow, and the bubble that gets composed on send.
/// `MessagesViewController.swift` is compiled into this bundle (the appex has
/// no test host); conversations are `FakeConversation`s.
///
/// NOTE: on the Simulator the controller deliberately treats whoever opens the
/// bubble as the player whose turn it is (`resolveLocalSlot`), so these tests —
/// which run on the Simulator — pin that behaviour; the identity-based rule is
/// covered by `IMessageTurnRouterTests` / `MultiplayerRoutingTests`.
@MainActor
final class MessagesViewControllerTests: XCTestCase {

    nonisolated private static let screenshotKey = "triaddIMessageScreenshotMode"

    override func setUp() {
        super.setUp()
        IMessageMatchBridge.storeOverride = makeIsolatedDefaults()
        UserDefaults.standard.removeObject(forKey: Self.screenshotKey)
    }

    override func tearDown() {
        IMessageMatchBridge.storeOverride = nil
        UserDefaults.standard.removeObject(forKey: Self.screenshotKey)
        super.tearDown()
    }

    private func inserted(_ conv: FakeConversation, at i: Int = 0,
                          file: StaticString = #filePath, line: UInt = #line) throws -> (MSMessage, MSMessageTemplateLayout, MatchState) {
        let msg = try XCTUnwrap(conv.inserted[safe: i], file: file, line: line)
        let layout = try XCTUnwrap(msg.layout as? MSMessageTemplateLayout, file: file, line: line)
        let state = try XCTUnwrap(MessagesViewController().decodeState(from: msg), file: file, line: line)
        return (msg, layout, state)
    }

    // MARK: Routing

    func testNoBubbleOffersANewMatch() {
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: nil), style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .newMatch)
        XCTAssertFalse(vc.isPlayingTurn)
    }

    func testMyTurnBubblePlaysAndTracksTheExpandedBoard() {
        let state = MatchFixtures.match(p1Rounds: 1, p2Rounds: 1, p1Score: 100, p2Score: 80)
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: state), style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .playTurn)
        XCTAssertTrue(vc.isPlayingTurn, "expanded mid-turn is tracked so a tray collapse bounces back")

        let compact = MessagesViewController()
        compact.present(for: FakeConversation.with(bubble: state), style: .compact)
        XCTAssertEqual(compact.displayedScreen, .playTurn)
        XCTAssertFalse(compact.isPlayingTurn, "compact is the tap-to-expand card, not a turn in progress")
    }

    func testFinishedMatchShowsMatchOver() {
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400)),
                   style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .matchOver)
        XCTAssertFalse(vc.isPlayingTurn)
    }

    func testRematchInviteAndDeclineScreens() {
        let invite = MatchFixtures.match(invite: true)
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: invite), style: .expanded)
        #if targetEnvironment(simulator)
        // One identity in the sim: always allowed to accept / decline.
        XCTAssertEqual(vc.displayedScreen, .rematchInvite)
        #else
        XCTAssertEqual(vc.displayedScreen, .rematchWaiting, "the requester just waits")
        #endif

        let declined = MessagesViewController()
        declined.present(for: FakeConversation.with(bubble: MatchFixtures.match(declined: true)), style: .expanded)
        XCTAssertEqual(declined.displayedScreen, .rematchDeclined)
    }

    func testSendThenReopenShowsWaitingUntilNextActivation() {
        let state = MatchFixtures.match(p1Rounds: 1, p2Rounds: 1, p1Score: 100, p2Score: 80)
        let conv = FakeConversation.with(bubble: state)
        let vc = MessagesViewController()
        vc.send(state, in: conv)
        XCTAssertTrue(vc.didJustSendTurn)

        // selectedMessage lags behind: re-presenting must NOT re-offer the turn.
        vc.present(for: conv, style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .waiting)

        // A fresh activation clears the flag and plays again.
        vc.willBecomeActive(with: conv)
        XCTAssertFalse(vc.didJustSendTurn)
    }

    func testPendingTurnIsOfferedForResendWhenTheChatNeverGotIt() throws {
        let pending = MatchFixtures.match(p1Rounds: 2, p2Rounds: 1, p1Score: 200, p2Score: 90, currentTurn: .two)
        IMessageMatchBridge.savePendingTurn(pending)
        let conv = FakeConversation.with(bubble: nil)
        let vc = MessagesViewController()
        vc.present(for: conv, style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .pendingTurn)
        XCTAssertFalse(vc.isPlayingTurn)
        XCTAssertNotNil(IMessageMatchBridge.loadPendingTurn(), "offering a re-send must not discard the pending turn")
    }

    func testPendingTurnAlreadyInTheChatIsClearedAndPlayContinues() {
        let pending = MatchFixtures.match(p1Rounds: 1, p2Rounds: 1, p1Score: 100, p2Score: 80)
        IMessageMatchBridge.savePendingTurn(pending)
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: pending), style: .expanded)
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
        XCTAssertEqual(vc.displayedScreen, .playTurn)
    }

    func testPendingTurnForADifferentMatchIsKeptWhileTheBubbleIsPlayed() {
        IMessageMatchBridge.savePendingTurn(MatchFixtures.match(p1Rounds: 2, p2Rounds: 1))
        let other = MatchFixtures.match(p1Rounds: 1, p2Rounds: 1)   // fresh id
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: other), style: .expanded)
        XCTAssertNotNil(IMessageMatchBridge.loadPendingTurn())
        XCTAssertEqual(vc.displayedScreen, .playTurn)
    }

    func testReplayedOlderBubbleSnapsToTheHighestProgressSeen() {
        let advanced = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400)
        IMessageMatchBridge.recordMatchProgress(advanced)
        // An older bubble of the SAME match (anti-cheat replay) — same id.
        var older = advanced
        older.p1.roundsCompleted = 1
        older.p2.roundsCompleted = 1
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: older), style: .expanded)
        XCTAssertEqual(vc.displayedScreen, .matchOver, "a deleted-then-replayed bubble must not reopen play")
    }

    func testScreenshotModesRenderSeededScenes() {
        UserDefaults.standard.set("menu", forKey: Self.screenshotKey)
        let menu = MessagesViewController()
        menu.present(for: FakeConversation.with(bubble: nil), style: .compact)
        XCTAssertEqual(menu.displayedScreen, .screenshotMenu)

        for mode in ["versus", "coop"] {
            UserDefaults.standard.set(mode, forKey: Self.screenshotKey)
            let vc = MessagesViewController()
            vc.present(for: FakeConversation.with(bubble: nil), style: .compact)
            XCTAssertEqual(vc.displayedScreen, .screenshotGame, mode)
            XCTAssertFalse(vc.isPlayingTurn)
        }
    }

    func testDecodeStateRejectsForeignAndMalformedBubbles() {
        let vc = MessagesViewController()
        XCTAssertNil(vc.decodeState(from: nil))
        let noURL = MSMessage()
        XCTAssertNil(vc.decodeState(from: noURL))
        let junk = MSMessage()
        junk.url = URL(string: "https://example.com/?s=not-a-payload")
        XCTAssertNil(vc.decodeState(from: junk))
        let wrongKey = MSMessage()
        wrongKey.url = URL(string: "https://example.com/?x=abc")
        XCTAssertNil(vc.decodeState(from: wrongKey))

        let state = MatchFixtures.match(p1Rounds: 1)
        XCTAssertEqual(vc.decodeState(from: FakeConversation.bubble(for: state)), state)
    }

    // MARK: Lifecycle

    func testWillBecomeActiveRoutesFromTheConversation() {
        let vc = MessagesViewController()
        vc.willBecomeActive(with: FakeConversation.with(bubble: nil))
        XCTAssertEqual(vc.displayedScreen, .newMatch)
    }

    func testCollapsingMidTurnDoesNotAbandonThePlayerState() {
        let vc = MessagesViewController()
        vc.present(for: FakeConversation.with(bubble: MatchFixtures.match(p1Rounds: 1, p2Rounds: 1)), style: .expanded)
        XCTAssertTrue(vc.isPlayingTurn)
        vc.willTransition(to: .compact)
        RunLoop.main.run(mode: .default, before: Date())
        XCTAssertTrue(vc.isPlayingTurn, "the bounce-back re-expands; it never clears the in-progress flag")
        vc.willTransition(to: .expanded)
    }

    func testDidStartSendingClearsThePendingTurn() {
        IMessageMatchBridge.savePendingTurn(MatchFixtures.match(p1Rounds: 1))
        let vc = MessagesViewController()
        vc.didStartSending(MSMessage(), conversation: FakeConversation())
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
    }

    // MARK: Starting / sending

    func testStartMatchDropsStraightIntoTheOriginatorsFirstTurn() {
        IMessageMatchBridge.savePendingTurn(MatchFixtures.match(p1Rounds: 1))
        let vc = MessagesViewController()
        vc.startMatch(mode: .coop, rounds: 8, localID: MatchFixtures.localID, in: FakeConversation())
        XCTAssertEqual(vc.displayedScreen, .startedMatch)
        XCTAssertTrue(vc.isPlayingTurn)
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn(), "a fresh match drops any stale pending turn")
    }

    func testSendComposesTheBubbleAndStagesAPendingTurn() throws {
        let state = MatchFixtures.match(p1Rounds: 1, p2Rounds: 0, p1Score: 480, currentTurn: .two)
        let conv = FakeConversation()
        let vc = MessagesViewController()
        vc.send(state, in: conv)

        XCTAssertEqual(conv.inserted.count, 1)
        let (msg, layout, decoded) = try inserted(conv)
        XCTAssertEqual(decoded, state, "the bubble carries the exact state")
        XCTAssertEqual(layout.caption, String(localized: "Beat my 480! 🎨"))
        XCTAssertEqual(layout.subcaption, String(localized: "Score to beat: 480"))
        XCTAssertEqual(layout.trailingCaption, String(localized: "Versus"))
        XCTAssertEqual(msg.summaryText, layout.caption)
        XCTAssertNotNil(layout.image)
        XCTAssertEqual(IMessageMatchBridge.loadPendingTurn(), state, "staged so a deleted draft can be re-sent")
        XCTAssertTrue(vc.didJustSendTurn)
        XCTAssertFalse(vc.isPlayingTurn)
    }

    func testSendReusesTheSelectedBubblesSession() throws {
        let state = MatchFixtures.match(p1Rounds: 1)
        let conv = FakeConversation()
        let session = MSSession()
        let prior = MSMessage(session: session)
        prior.url = FakeConversation.bubble(for: state).url
        conv.selected = prior
        MessagesViewController().send(state, in: conv)
        XCTAssertEqual(conv.inserted.first?.session, session, "turns update the same bubble in place")
    }

    func testRematchInviteBubble() throws {
        let prior = MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 4, p2Rounds: 4, streak: 8)
        let conv = FakeConversation()
        MessagesViewController().sendRematchInvite(of: prior, localID: MatchFixtures.localID, in: conv)
        let (_, layout, invite) = try inserted(conv)
        XCTAssertTrue(invite.rematchInvite)
        XCTAssertFalse(invite.rematchDeclined)
        XCTAssertEqual(invite.mode, .coop)
        XCTAssertEqual(invite.totalRounds, 8)
        XCTAssertEqual(invite.iMessageOriginatorId, MatchFixtures.localID)
        XCTAssertNotEqual(invite.id, prior.id, "a rematch is a new match")
        XCTAssertEqual(layout.caption, String(localized: "Rematch? 🎨"))
        XCTAssertEqual(layout.subcaption, String(localized: "Tap to accept or decline"))
        XCTAssertEqual(layout.trailingCaption, String(localized: "Co-op"))
    }

    func testRematchDeclineBubble() throws {
        let invite = MatchFixtures.match(rounds: 10, invite: true)
        let conv = FakeConversation()
        MessagesViewController().sendRematchDecline(invite, localID: MatchFixtures.localID, in: conv)
        let (_, layout, declined) = try inserted(conv)
        XCTAssertTrue(declined.rematchDeclined)
        XCTAssertFalse(declined.rematchInvite)
        XCTAssertEqual(declined.id, invite.id)
        XCTAssertEqual(layout.caption, String(localized: "Maybe next time! 🎨"))
        XCTAssertEqual(layout.subcaption, String(localized: "Rematch declined"))
        XCTAssertEqual(layout.trailingCaption, String(localized: "Versus"))
    }

    // MARK: Captions

    func testCaptionsForEveryOutcome() {
        let vc = MessagesViewController()
        let coopWin = MatchFixtures.finishedCoopWin
        XCTAssertEqual(vc.caption(for: coopWin, senderSlot: .one), String(localized: "We did it! Co-op streak 4 🎨"))
        XCTAssertEqual(vc.caption(for: MatchFixtures.finishedCoopLoss, senderSlot: .one),
                       String(localized: "Streak broke at 2 — rematch?"))
        let p1Wins = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400)
        XCTAssertEqual(vc.caption(for: p1Wins, senderSlot: .one), String(localized: "I win! 🏆 Rematch?"))
        XCTAssertEqual(vc.caption(for: p1Wins, senderSlot: .two), String(localized: "You win! 🏆"))
        let tie = MatchFixtures.finishedVersus(p1Score: 500, p2Score: 500)
        XCTAssertEqual(vc.caption(for: tie, senderSlot: .one), String(localized: "Dead tie — rematch? 🎨"))
        let coopMid = MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 1, streak: 3)
        XCTAssertEqual(vc.caption(for: coopMid, senderSlot: .one), String(localized: "Streak 3 — your move! 🎨"))
        let versusMid = MatchFixtures.match(p1Rounds: 1, p1Score: 123)
        XCTAssertEqual(vc.caption(for: versusMid, senderSlot: .one), String(localized: "Beat my 123! 🎨"))
    }

    func testSubcaptions() {
        let vc = MessagesViewController()
        let coop = MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 2, p2Rounds: 1, streak: 3)
        let coopTotal = coop.p1.score + coop.p2.score
        XCTAssertEqual(vc.subcaption(for: coop, senderSlot: .one), String(localized: "Together: \(coopTotal) pts"))
        let first = MatchFixtures.match(p1Rounds: 1, p1Score: 250)
        XCTAssertEqual(vc.subcaption(for: first, senderSlot: .one), String(localized: "Score to beat: 250"))
        let reply = MatchFixtures.match(p1Rounds: 1, p2Rounds: 1, p1Score: 250, p2Score: 410)
        XCTAssertEqual(vc.subcaption(for: reply, senderSlot: .one),
                       String(localized: "Score to beat: 250  (they had 410)"))
    }

    // MARK: Bubble artwork

    func testBubbleArtworkIsTheDocumentedSizeAndReflectsTheState() throws {
        let versus = MatchFixtures.match(p1Rounds: 1, p1Score: 480)
        let art = BubbleArtwork.render(for: versus, senderSlot: .one)
        XCTAssertEqual(art.size, CGSize(width: 540, height: 360))

        let other = BubbleArtwork.render(for: MatchFixtures.match(p1Rounds: 1, p1Score: 9_999), senderSlot: .one)
        let a = try XCTUnwrap(art.pngData())
        XCTAssertNotEqual(a, other.pngData(), "the headline score is drawn into the card")

        // Every headline branch renders (co-op live, co-op done, versus done, tie).
        for s in [MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 1, streak: 2),
                  MatchFixtures.finishedCoopWin, MatchFixtures.finishedCoopLoss,
                  MatchFixtures.finishedVersus(p1Score: 9, p2Score: 1),
                  MatchFixtures.finishedVersus(p1Score: 5, p2Score: 5)] {
            XCTAssertEqual(BubbleArtwork.render(for: s, senderSlot: .two).size, CGSize(width: 540, height: 360))
        }
    }
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
