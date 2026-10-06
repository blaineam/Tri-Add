import XCTest

/// Settings sheet: fixture progress, achievements, audio toggles, About.
final class SettingsUITests: TriAddUITestCase {

    private func openSettings(_ args: [String] = []) {
        launch(args)
        tap("menu.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    func testProgressShowsFixtures() {
        openSettings()
        // Form rows merge LabeledContent's title + value into one element.
        XCTAssertEqual(wait("settings.bestScore").label, "Best Score, \(Fixture.bestScore)")
        XCTAssertEqual(wait("settings.maxDifficulty").label, "Max Difficulty, \(Fixture.maxDifficultyPercent)%")
        XCTAssertTrue(wait("settings.gameCenter").exists)
    }

    func testAchievementsListLockedAndUnlocked() {
        openSettings()
        for id in Fixture.unlockedAchievements {
            let row = element("settings.achievement.\(id)")
            row.scrollIntoView(in: app)
            XCTAssertEqual(row.value as? String, "unlocked", id)
        }
        let locked = element("settings.achievement.\(Fixture.lockedAchievement)")
        locked.scrollIntoView(in: app)
        XCTAssertEqual(locked.value as? String, "locked")
        XCTAssertEqual(locked.label, "Flipped")
    }

    func testMusicToggleFlipsAndPersists() {
        openSettings()
        let music = wait("settings.music")
        XCTAssertEqual(music.value as? String, "1")
        music.switches.firstMatch.exists ? music.switches.firstMatch.tap() : music.tap()
        waitValue("settings.music", equals: "0")
        tap("settings.done")
        tap("menu.settings")
        waitValue("settings.music", equals: "0")
        // Persisted to the (test) defaults: survives a relaunch.
        app.terminate()
        launch(["-UITestKeepState"])
        tap("menu.settings")
        waitValue("settings.music", equals: "0")
    }

    func testSoundEffectsToggle() {
        openSettings()
        let sfx = wait("settings.sfx")
        XCTAssertEqual(sfx.value as? String, "1")
        sfx.switches.firstMatch.exists ? sfx.switches.firstMatch.tap() : sfx.tap()
        waitValue("settings.sfx", equals: "0")
        XCTAssertEqual(element("settings.music").value as? String, "1", "SFX toggle must not touch music")
    }

    func testAboutSectionShowsAppVersion() {
        openSettings()
        let info = Bundle(for: Self.self).infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let expected = build == short ? short : "\(short) (\(build))"
        let version = app.staticTexts[expected]
        version.scrollIntoView(in: app)
        XCTAssertTrue(version.exists, "About row should show \(expected)")
        XCTAssertTrue(app.staticTexts["Version"].exists)
        XCTAssertTrue(app.buttons["Privacy Policy"].exists || app.staticTexts["Privacy Policy"].exists)
    }
}

/// Versus & Co-op lobby (Game Center is stubbed in UI-test mode).
final class LobbyUITests: TriAddUITestCase {

    func testSignedOutShowsSignInCTAAndNote() {
        launch()
        tap("menu.multiplayer")
        XCTAssertEqual(wait("setup.cta").label, "Sign In to Play")
        XCTAssertEqual(text("lobby.signedOutNote"), "Sign into Game Center to play online.")
        // Tapping sign-in with the stub stays in the lobby (no system sheet).
        tap("setup.cta")
        XCTAssertTrue(wait("setup.cta").isHittable)
    }

    func testSignedInShowsFindMatch() {
        launch(["-UITestGameCenterSignedIn"])
        tap("menu.multiplayer")
        XCTAssertEqual(wait("setup.cta").label, "Find Match")
        XCTAssertFalse(element("lobby.signedOutNote").exists)
    }

    func testModeAndRoundSelection() {
        launch()
        tap("menu.multiplayer")
        XCTAssertEqual(wait("setup.mode.competitive").value as? String, "selected")
        XCTAssertEqual(element("setup.mode.coop").value as? String, "unselected")
        XCTAssertEqual(element("setup.rounds.10").value as? String, "selected")
        tap("setup.mode.coop")
        waitValue("setup.mode.coop", equals: "selected")
        XCTAssertEqual(element("setup.mode.competitive").value as? String, "unselected")
        tap("setup.rounds.5")
        waitValue("setup.rounds.5", equals: "selected")
        XCTAssertEqual(element("setup.rounds.10").value as? String, "unselected")
    }

    func testCloseDismisses() {
        launch()
        tap("menu.multiplayer")
        tap("lobby.close")
        waitGone("setup.cta")
        XCTAssertTrue(wait("menu.play").isHittable)
    }
}

extension XCUIElement {
    /// Swipe the app up until this element is hittable (Form rows below the fold).
    func scrollIntoView(in app: XCUIApplication, maxSwipes: Int = 12) {
        var n = 0
        while !(exists && isHittable) && n < maxSwipes {
            app.swipeUp(velocity: .slow)
            n += 1
        }
    }
}
