import XCTest

/// Solo play: correct / wrong mixes, lives, the preview meter, inversions, pause.
final class GameplayUITests: TriAddUITestCase {

    func testCorrectPairAdvancesLevelAndFirstWinOfDayGrantsALife() {
        launch(scene: "play")
        XCTAssertEqual(wait("hud.level").label, "1")
        XCTAssertEqual(fullHearts, 3)
        playCorrect()
        // The first correct answer of a day also grants "Welcome back!" +1 life,
        // so that celebration is the last banner of the burst. With the fixed
        // UI-test seed the first answer is also an exact ("Perfect mix!") match,
        // worth another life: 3 → 5.
        waitLabel("feedback.headline", equals: "Extra Life!")
        XCTAssertEqual(element("feedback.subline").label, "Welcome back!")
        waitLabel("hud.level", equals: "2")
        XCTAssertEqual(fullHearts, 5)
        // The next round is playable.
        wait("board.solution")
        XCTAssertEqual(roundIndex(), 1)
    }

    func testWrongPairCostsALife() {
        launch(scene: "play")
        wait("hud.level")
        playWrong()
        waitLabel("feedback.headline", equals: "Missed")
        XCTAssertEqual(element("feedback.subline").label, "2 lives left")
        XCTAssertEqual(fullHearts, 2)
        XCTAssertEqual(element("hud.level").label, "1", "a miss must not change the level")
        wait("board.solution")
        playWrong()
        waitLabel("feedback.headline", equals: "Missed")
        XCTAssertEqual(element("feedback.subline").label, "1 life left")
        XCTAssertEqual(fullHearts, 1)
    }

    func testPreviewMeterShowsTwoPreviewsAtStart() {
        launch(scene: "play")
        XCTAssertEqual(wait("board.previewMeter").value as? String, "2/2")
    }

    func testNoPreviewsAtHighDifficulty() {
        launch(["-UITestStartD", "0.5"], scene: "play")
        XCTAssertEqual(wait("board.previewMeter").value as? String, "0/0")
        // The game still plays normally at high difficulty.
        playCorrect()
        waitLabel("hud.level", equals: "2")
    }

    func testInversionFlipsMode() {
        launch(["-UITestNextRoundInverts"], scene: "play")
        XCTAssertEqual(wait("hud.level").label, "10")
        XCTAssertEqual(wait("hud.mode").value as? String, "LIGHT")
        playCorrect()
        waitLabel("feedback.headline", equals: "Flipped!")
        XCTAssertEqual(element("feedback.subline").label, "Now mixing PAINT")
        waitValue("hud.mode", equals: "PAINT inverted")
        waitLabel("hud.level", equals: "11")
        // Still playable after the flip.
        wait("board.solution")
    }

    func testPauseHidesBoardAndResumeRestoresIt() {
        launch(scene: "play")
        playCorrect()
        waitLabel("hud.level", equals: "2")
        wait("board.solution")
        tap("hud.pause")
        XCTAssertEqual(wait("pause.title").label, "Paused")
        XCTAssertEqual(wait("pause.level").label, "Level 2")
        // The puzzle is not visible while paused.
        XCTAssertFalse(element("board.target").exists)
        XCTAssertFalse(element("board.bubble.0").exists)
        tap("pause.resume")
        waitGone("pause.title")
        XCTAssertEqual(wait("hud.level").label, "2")
        wait("board.target")
        wait("board.solution")
    }

    func testPauseQuitToMenu() {
        launch(scene: "play")
        wait("board.solution")
        tap("hud.pause")
        tap("pause.quit")
        XCTAssertTrue(wait("menu.play").isHittable)
        XCTAssertEqual(element("menu.bestLevel").label, "Best: Level \(Fixture.bestLevel)",
                       "quitting must not commit a game over")
    }
}
