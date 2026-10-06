import XCTest

/// The turn-based multiplayer surface and every iMessage-extension screen,
/// rendered in-app by the DEBUG iMessage host scene with seeded match states
/// (driving the real Messages app is not deterministic). Callbacks a screen
/// fires show up in the scene's `imsg.callback` marker.
final class MultiplayerSceneUITests: TriAddUITestCase {

    private func waitCallback(_ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        waitLabel("imsg.callback", equals: expected, file: file, line: line)
    }

    // MARK: - MultiplayerGameView (shared by Game Center turns + the iMessage bubble)

    func testCompetitiveTurnShowsRoundAndScores() {
        launch(scene: "imessage")
        XCTAssertEqual(wait("mp.round").label, "ROUND 4/8")
        XCTAssertEqual(wait("mp.score.you").label, "480")
        XCTAssertEqual(wait("mp.score.other").label, "610")
        wait("board.target")
        wait("board.solution")
    }

    func testCoopShowsSharedStreak() {
        launch(scene: "imessageCoop")
        // Co-op shares one round sequence: 2 + 1 rounds played → round 4.
        XCTAssertEqual(wait("mp.round").label, "ROUND 4/8")
        XCTAssertEqual(wait("mp.score.you").label, "360")
        XCTAssertEqual(wait("mp.score.other").label, "7", "co-op shows the shared streak")
    }

    func testCorrectTurnHandsOffWithSendTurn() {
        launch(scene: "imessage")
        playCorrect()
        let commit = wait("mp.commit")
        XCTAssertEqual(commit.label, "Send Turn")
        let title = wait("mp.handoffTitle").label
        XCTAssertTrue(title.hasPrefix("Nice — +") || title.hasPrefix("Perfect — +"), title)
        XCTAssertFalse(element("board.target").exists, "one round per turn")
        commit.tap()
        waitCallback("commit")
        XCTAssertFalse(commit.isEnabled, "a turn can only be sent once")
    }

    func testWrongTurnIsAMiss() {
        launch(scene: "imessage")
        playWrong()
        waitLabel("mp.handoffTitle", equals: "Missed!")
        XCTAssertEqual(element("mp.commit").label, "Send Turn")
    }

    /// A co-op miss breaks the shared streak, which ends the match on the spot.
    func testCoopWrongTurnEndsMatch() {
        launch(scene: "imessageCoop")
        playWrong()
        waitLabel("mp.outcome", equals: "Streak broke at 7")
        XCTAssertEqual(wait("mp.commit").label, "Post Final Result")
        XCTAssertFalse(element("mp.handoffTitle").exists)
    }

    func testFinishedMatchShowsOutcomeAndPostButton() {
        launch(scene: "imessageFinished")
        XCTAssertEqual(wait("mp.outcome").label, "You win! 🎉")
        XCTAssertEqual(wait("mp.commit").label, "Post Final Result")
    }

    func testCompactCardRequestsExpand() {
        launch(scene: "imessageCompact")
        tap("mp.expand")
        waitCallback("expand")
    }

    // MARK: - iMessage extension screens

    func testNewMatchSetupStartsWithChosenOptions() {
        launch(scene: "imessageNewMatch")
        XCTAssertEqual(wait("setup.cta").label, "Take the First Turn")
        XCTAssertEqual(element("setup.rounds.8").value as? String, "selected")
        tap("setup.mode.coop")
        tap("setup.rounds.5")
        tap("setup.cta")
        waitCallback("start:coop:5")
    }

    func testNewMatchCompactAsksToExpand() {
        launch(scene: "imessageNewMatchCompact")
        let start = wait("imsg.newMatch.start")
        XCTAssertTrue(start.label.contains("Start a Match"), start.label)
        start.tap()
        waitCallback("expand")
    }

    func testWaitingViewIsReadOnly() {
        launch(scene: "imessageWaiting")
        XCTAssertEqual(wait("imsg.waiting.title").label, "Waiting for your opponent")
        XCTAssertEqual(wait("imsg.waiting.you").label, "960")
        XCTAssertEqual(wait("imsg.waiting.them").label, "1,200")
        XCTAssertFalse(element("board.target").exists)
        XCTAssertEqual(app.buttons.matching(identifier: "mp.commit").count, 0)
    }

    func testPendingTurnOffersResend() {
        launch(scene: "imessagePending")
        XCTAssertEqual(wait("imsg.pending.title").label, "Your turn's ready to send")
        tap("imsg.pending.resend")
        waitCallback("resend")
    }

    func testMatchOverShowsWinnerAndRematch() {
        launch(scene: "imessageMatchOver")
        XCTAssertEqual(wait("imsg.matchOver.headline").label, "You win! 🎉")
        XCTAssertEqual(wait("imsg.matchOver.you").label, "1,820")
        XCTAssertEqual(wait("imsg.matchOver.them").label, "1,460")
        tap("imsg.matchOver.rematch")
        waitCallback("rematch")
    }

    func testMatchOverCoopHeadline() {
        launch(scene: "imessageMatchOverCoop")
        XCTAssertEqual(wait("imsg.matchOver.headline").label, "Co-op win! Streak 5")
        XCTAssertFalse(element("imsg.matchOver.you").exists, "co-op has no versus scores")
    }

    /// The compact "match complete" card must be tappable anywhere, like the
    /// in-progress compact card.
    func testMatchOverCompactRequestsExpand() {
        launch(scene: "imessageMatchOverCompact")
        tap("imsg.matchOver.expand")
        waitCallback("expand")
    }

    func testRematchInviteAcceptAndDecline() {
        launch(scene: "imessageRematchInvite")
        XCTAssertEqual(wait("imsg.rematch.title").label, "Rematch?")
        XCTAssertEqual(wait("imsg.rematch.detail").label, "Co-op · 8 rounds")
        tap("imsg.rematch.decline")
        waitCallback("decline")
        tap("imsg.rematch.accept")
        waitCallback("accept")
    }

    func testRematchDeclinedOffersNewMatch() {
        launch(scene: "imessageRematchDeclined")
        XCTAssertEqual(wait("imsg.rematchResult.title").label, "Rematch declined")
        tap("imsg.rematchResult.newMatch")
        waitCallback("newMatch")
    }

    func testRematchSentWaits() {
        launch(scene: "imessageRematchWaiting")
        XCTAssertEqual(wait("imsg.rematchResult.title").label, "Rematch sent!")
        XCTAssertFalse(element("imsg.rematchResult.newMatch").exists)
    }
}
