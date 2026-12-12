import XCTest

/// The optional packs: Look & Sound in Settings, the pack sheet (free pick,
/// purchase, support note), and the Challenges flow. The hermetic app has no App
/// Store, so by default every pack is unlocked; `-UITestPacksLocked` shows the
/// free app with a fake store selling each pack for $1.99.
final class PacksUITests: TriAddUITestCase {

    private func openSettings(_ args: [String] = []) {
        launch(args)
        tap("menu.settings")
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 5))
    }

    /// A Settings row below the fold: scroll to it (the Form renders lazily), then return it.
    private func settingsRow(_ id: String) -> XCUIElement {
        let e = element(id)
        e.scrollIntoView(in: app)
        XCTAssertTrue(e.exists, "\(id) never appeared")
        return e
    }

    // MARK: Look & Sound

    func testClassicLookIsSelectedAndFree() {
        openSettings()
        let classic = settingsRow("settings.look.classic")
        XCTAssertEqual(classic.value as? String, "selected")
    }

    func testUnlockedPackCanBeSelectedAndPersists() {
        openSettings()
        let neon = settingsRow("settings.look.neon")
        XCTAssertEqual(neon.value as? String, "available")
        neon.tap()
        waitValue("settings.look.neon", equals: "selected")
        XCTAssertEqual(element("settings.look.classic").value as? String, "available")
        app.terminate()
        launch(["-UITestKeepState"])
        tap("menu.settings")
        _ = settingsRow("settings.look.neon")
        waitValue("settings.look.neon", equals: "selected")
    }

    func testLockedLookOpensThePackSheetInsteadOfSelecting() {
        openSettings(["-UITestPacksLocked"])
        let neon = settingsRow("settings.look.neon")
        XCTAssertEqual(neon.value as? String, "locked")
        neon.tap()
        XCTAssertTrue(wait("PacksTitle").exists)
        tap("PacksDoneButton")
        _ = settingsRow("settings.look.classic")
        waitValue("settings.look.classic", equals: "selected")
        XCTAssertEqual(element("settings.look.neon").value as? String, "locked")
    }

    // MARK: Pack sheet

    func testPackSheetCarriesTheSupportNoteAndRestore() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        wait("PacksTitle")
        let note = element("PacksSupportNote")
        note.scrollIntoView(in: app)
        XCTAssertTrue(note.label.contains("completely optional"))
        XCTAssertTrue(note.label.contains("more than 24 apps"))
        XCTAssertTrue(element("PacksRestoreButton").exists)
        for pack in ["neon", "pastel", "earth", "retro", "precision", "painter", "gauntlet"] {
            let buy = element("PackBuy.\(pack)")
            buy.scrollIntoView(in: app)
            XCTAssertTrue(buy.label.contains("$1.99"), "\(pack): \(buy.label)")
        }
    }

    func testBuyingAPackUnlocksIt() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        let buy = element("PackBuy.earth")
        buy.scrollIntoView(in: app)
        buy.tap()
        let unlocked = element("PackUnlocked.earth")
        unlocked.scrollIntoView(in: app)
        XCTAssertTrue(unlocked.waitForExistence(timeout: 5))
        XCTAssertFalse(element("PackBuy.earth").exists)
        XCTAssertTrue(element("PackBuy.retro").exists, "other packs stay locked")
    }

    func testFreePickIsOneTimeOnly() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        XCTAssertTrue(wait("PacksFreePickBanner").exists)
        let claim = element("PackClaim.pastel")
        claim.scrollIntoView(in: app)
        claim.tap()
        tap("PacksClaimConfirm")
        let unlocked = element("PackUnlocked.pastel")
        unlocked.scrollIntoView(in: app)
        XCTAssertTrue(unlocked.waitForExistence(timeout: 5))
        XCTAssertFalse(element("PacksFreePickBanner").exists, "the pick is spent")
        XCTAssertFalse(element("PackClaim.neon").exists, "no second free pack")
        XCTAssertTrue(element("PackBuy.neon").exists, "the rest are still for sale")
    }

    // MARK: Challenges

    func testChallengesListShowsAllPacksUnlockedInHermeticMode() {
        launch()
        tap("menu.challenges")
        for id in ["precision", "painter", "gauntlet"] {
            let row = wait("challenge.row.\(id)")
            XCTAssertEqual(row.value as? String, "unlocked")
        }
    }

    func testLockedChallengeOpensThePackSheet() {
        launch(["-UITestPacksLocked"])
        tap("menu.challenges")
        let row = wait("challenge.row.painter")
        XCTAssertEqual(row.value as? String, "locked")
        row.tap()
        XCTAssertTrue(wait("PacksTitle").exists)
    }

    func testChallengeRunsRoundsAndShowsStarsAtTheEnd() {
        launch()
        tap("menu.challenges")
        tap("challenge.row.precision")
        XCTAssertEqual(wait("challenge.round").label, "1 / 20")
        XCTAssertEqual(wait("challenge.mode").value as? String, "LIGHT")
        for round in 0..<20 {
            XCTAssertTrue(waitUntil(timeout: 15) { roundIndex() == round }, "round \(round) never presented")
            playCorrect()
        }
        XCTAssertEqual(wait("challenge.result.stars", timeout: 15).value as? String, "3")
        XCTAssertEqual(element("challenge.result.correct").label, "20 of 20 right")
        tap("challenge.back")
        let best = wait("challenge.best.precision")
        XCTAssertTrue(best.exists)
    }

    func testGauntletAlternatesModes() {
        launch()
        tap("menu.challenges")
        tap("challenge.row.gauntlet")
        XCTAssertEqual(wait("challenge.mode").value as? String, "LIGHT")
        playCorrect()
        XCTAssertTrue(waitUntil(timeout: 15) { roundIndex() == 1 })
        waitValue("challenge.mode", equals: "PAINT")
    }

    func testMissedRoundDoesNotEndTheRun() {
        launch()
        tap("menu.challenges")
        tap("challenge.row.painter")
        _ = wait("board.solution")
        playWrong()
        XCTAssertTrue(waitUntil(timeout: 15) { roundIndex() == 1 })
        XCTAssertEqual(element("challenge.round").label, "2 / 20")
    }
}
