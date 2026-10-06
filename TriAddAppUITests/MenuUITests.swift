import XCTest

/// The main menu: fixture-driven best level, every entry point, and the
/// small-window scrolling fallback.
final class MenuUITests: TriAddUITestCase {

    func testMenuShowsTitleBestLevelAndAllButtons() {
        launch()
        XCTAssertEqual(wait("menu.title").label, "Tri-Add")
        XCTAssertEqual(wait("menu.bestLevel").label, "Best: Level \(Fixture.bestLevel)")
        for id in ["menu.play", "menu.paint", "menu.multiplayer", "menu.tutorial", "menu.gameCenter", "menu.settings"] {
            XCTAssertTrue(wait(id).isHittable, "\(id) not hittable")
        }
        XCTAssertEqual(element("menu.play").label, "Play")
        XCTAssertEqual(element("menu.paint").label, "Paint Mode")
        XCTAssertEqual(element("menu.multiplayer").label, "Versus & Co-op")
        XCTAssertEqual(element("menu.tutorial").label, "How to Play")
    }

    func testNoBestLevelHidesBestLine() {
        launch(["-UITestNoBest"])
        wait("menu.play")
        XCTAssertFalse(element("menu.bestLevel").exists)
    }

    func testPlayStartsClassicGameAtLevelOne() {
        launch()
        tap("menu.play")
        XCTAssertEqual(wait("hud.level").label, "1")
        XCTAssertEqual(fullHearts, 3)
        XCTAssertEqual(wait("hud.mode").value as? String, "LIGHT")
        XCTAssertEqual(element("board.target").exists, true)
        for i in 0..<3 { wait("board.bubble.\(i)") }
    }

    func testPaintModeStartsSubtractive() {
        launch()
        tap("menu.paint")
        XCTAssertEqual(wait("hud.level").label, "1")
        XCTAssertEqual(wait("hud.mode").value as? String, "PAINT")
    }

    func testHowToPlayOpensTutorialAndSkipReturns() {
        launch()
        tap("menu.tutorial")
        XCTAssertEqual(wait("tutorial.title").label, "Welcome to Tri-Add")
        XCTAssertEqual(wait("tutorial.pips").value as? String, "1/6")
        tap("tutorial.skip")
        wait("menu.play")
    }

    func testSettingsOpensAndDoneDismisses() {
        launch()
        tap("menu.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
        tap("settings.done")
        waitGone("settings.done")
        XCTAssertTrue(wait("menu.play").isHittable)
    }

    func testMultiplayerOpensLobby() {
        launch()
        tap("menu.multiplayer")
        XCTAssertEqual(wait("setup.cta").label, "Sign In to Play")
        tap("lobby.close")
        waitGone("lobby.close")
        XCTAssertTrue(wait("menu.play").isHittable)
    }

    /// The Game Center button is stubbed in UI-test mode (signed out → no
    /// sign-in sheet); the menu must stay usable.
    func testGameCenterButtonDoesNotLeaveMenu() {
        launch()
        tap("menu.gameCenter")
        XCTAssertTrue(wait("menu.play").isHittable)
    }

    /// Landscape is shorter than the menu: ViewThatFits falls back to a
    /// ScrollView, so every button must still be reachable. iPad only — the
    /// iPhone app is portrait-locked (Info.plist), so it never rotates there.
    func testMenuReachableInLandscape() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .phone, "iPhone is portrait-only")
        launch()
        wait("menu.play")
        rotate(to: .landscapeLeft)
        let settings = wait("menu.settings")
        // Let the re-layout settle: the same frame on two consecutive reads.
        waitUntil { let a = settings.frame; return a == settings.frame }
        // Scroll the lowest row into view if the compact layout needs it.
        if !settings.isHittable { app.swipeUp() }
        XCTAssertTrue(settings.isHittable, "Settings unreachable in landscape")
        settings.tap()
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }
}
