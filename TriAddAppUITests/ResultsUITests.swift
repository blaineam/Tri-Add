import XCTest

/// Game over / results: reached by actually losing, the New Best path, its
/// buttons, and the share sheet (iPad popover included).
final class ResultsUITests: TriAddUITestCase {

    /// Lose every life by mixing wrong pairs until the results screen shows.
    private func loseAllLives(file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<6 {
            if element("results.title").exists { return }
            playWrong(file: file, line: line)
            // Either the next round unlocks or the game ends.
            let next = element("board.solution"), done = element("results.title")
            let deadline = Date().addingTimeInterval(10)
            while Date() < deadline && !done.exists && !next.waitForExistence(timeout: 0.5) {}
        }
        wait("results.title", file: file, line: line)
    }

    func testLosingAllLivesShowsGameOver() {
        launch(scene: "play")
        wait("hud.level")
        loseAllLives()
        XCTAssertEqual(element("results.title").label, "Game Over")
        waitLabel("results.level", equals: "1")
        XCTAssertEqual(text("results.score"), "0")
        XCTAssertEqual(text("results.max"), "0%")
        XCTAssertEqual(text("results.best"), "Lv \(Fixture.bestLevel)")
        XCTAssertFalse(element("results.crown").exists)
    }

    func testFirstGameWithoutBestIsANewBest() {
        launch(["-UITestNoBest"], scene: "play")
        playCorrect()
        waitLabel("hud.level", equals: "2")
        loseAllLives()
        XCTAssertEqual(element("results.title").label, "New Best!")
        wait("results.crown")
        waitLabel("results.level", equals: "2")
        XCTAssertEqual(text("results.best"), "Lv 2")
        XCTAssertNotEqual(text("results.score"), "0")
    }

    func testPlayAgainStartsFreshGame() {
        launch(scene: "play")
        wait("hud.level")
        loseAllLives()
        tap("results.playAgain")
        waitLabel("hud.level", equals: "1")
        XCTAssertEqual(fullHearts, 3)
        wait("board.solution")
    }

    func testMenuReturnsToMenu() {
        launch(scene: "results")
        tap("results.menu")
        XCTAssertTrue(wait("menu.play").isHittable)
    }

    func testResultsSceneShowsSeededValues() {
        launch(scene: "results")
        // 14 beats the fixture best (12), so the scene reads as a new best.
        XCTAssertEqual(wait("results.title").label, "New Best!")
        waitLabel("results.level", equals: "14")
        XCTAssertEqual(text("results.score"), "1280")
        XCTAssertEqual(text("results.max"), "62%")
        XCTAssertEqual(text("results.best"), "Lv \(Fixture.bestLevel)")
    }

    /// Share presents the system activity sheet (a popover on iOS 27 iPhone and
    /// iPad, which needs a source anchor) carrying the reached level, and
    /// returns to results when dismissed.
    func testShareOpensActivitySheet() {
        launch(scene: "results")
        tap("results.share")
        let sheet = app.otherElements["ActivityListView"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "share sheet never appeared")
        let caption = app.descendants(matching: .any)["LP.CaptionBar.BottomCaption"]
        XCTAssertTrue(caption.waitForExistence(timeout: 10), "share sheet has no preview caption")
        XCTAssertTrue(caption.label.hasPrefix("I reached Level 14 in Tri-Add!"), caption.label)
        // Dismiss: on iPad tap outside the popover; on iPhone the share sheet
        // is a card that is swiped down (taps outside it are ignored).
        if isPad {
            app.otherElements["PopoverDismissRegion"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.05)).tap()
        } else {
            app.popovers.firstMatch.swipeDown(velocity: .fast)
        }
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: sheet)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 10), .completed, "share sheet did not dismiss:\n\(app.debugDescription)")
        XCTAssertTrue(wait("results.playAgain").isHittable)
    }
}
