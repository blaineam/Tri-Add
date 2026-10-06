import XCTest

/// The interactive walkthrough: first-run routing, Skip persistence, and the
/// full six-step flow including the three practice mixes.
final class OnboardingUITests: TriAddUITestCase {

    func testFreshInstallRoutesToTutorial() {
        launch(["-UITestFreshInstall"])
        XCTAssertEqual(wait("tutorial.title").label, "Welcome to Tri-Add")
        XCTAssertEqual(wait("tutorial.pips").value as? String, "1/6")
        XCTAssertEqual(wait("tutorial.continue").label, "Continue")
    }

    func testSkipReturnsToMenuAndPersists() {
        launch(["-UITestFreshInstall"])
        tap("tutorial.skip")
        wait("menu.play")
        app.terminate()
        // Relaunch WITHOUT wiping the test domain: the skip must have been saved.
        launch(["-UITestKeepState"])
        wait("menu.play")
        XCTAssertFalse(element("tutorial.title").exists)
    }

    func testWithoutSkipFreshInstallStillRoutesToTutorialOnRelaunch() {
        launch(["-UITestFreshInstall"])
        wait("tutorial.title")
        app.terminate()
        launch(["-UITestKeepState"])
        XCTAssertEqual(wait("tutorial.title").label, "Welcome to Tri-Add")
    }

    func testFullWalkthrough() {
        launch(["-UITestFreshInstall"])
        let titles = ["Welcome to Tri-Add", "Light Mixing", "Paint Mixing", "Inversions",
                      "Lives, Levels & Time", "You're Ready"]
        for (i, title) in titles.enumerated() {
            waitLabel("tutorial.title", equals: title)
            waitValue("tutorial.pips", equals: "\(i + 1)/6")
            if (1...3).contains(i) {
                // Practice step: no Continue until the hinted pair is mixed.
                XCTAssertFalse(element("tutorial.continue").exists, "practice step \(title) offered Continue early")
                playCorrect()
            }
            let cont = wait("tutorial.continue")
            XCTAssertEqual(cont.label, i == titles.count - 1 ? "Start Playing" : "Continue")
            cont.tap()
        }
        wait("menu.play")
        app.terminate()
        launch(["-UITestKeepState"])
        wait("menu.play")
    }

    func testWrongPairOnPracticeStepDoesNotAdvance() {
        launch(["-UITestFreshInstall"])
        tap("tutorial.continue")
        waitLabel("tutorial.title", equals: "Light Mixing")
        playWrong()
        // Still on the same step, still unsolved, board still accepting input.
        wait("board.solution")
        XCTAssertEqual(element("tutorial.title").label, "Light Mixing")
        XCTAssertEqual(element("tutorial.pips").value as? String, "2/6")
        XCTAssertFalse(element("tutorial.continue").exists)
    }
}
