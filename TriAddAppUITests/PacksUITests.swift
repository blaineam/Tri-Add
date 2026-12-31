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

    // MARK: Main menu

    func testMenuPlansButtonOpensThePackSheet() {
        launch(["-UITestPacksLocked"])
        tap("SuitePlansButton")
        XCTAssertTrue(wait("SuiteShowcaseHeadline").exists)
        tap("SuiteShowcaseClose")
        XCTAssertTrue(wait("menu.play").exists)
    }

    /// Pictures of the menu with the gem, light and dark, before and after a purchase. CI uploads the folder.
    func testMenuPlansButtonPictures() throws {
        let folder = URL(fileURLWithPath: "/tmp/triadd-menu-shots", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let device = XCUIDevice.shared
        let before = device.appearance
        defer { device.appearance = before }
        for (state, args) in [("unpaid", ["-UITestPacksLocked"]), ("paid", [])] {
            for (name, look) in [("light", XCUIDevice.Appearance.light), ("dark", .dark)] {
                device.appearance = look
                launch(args)
                _ = wait("SuitePlansButton")
                let shot = XCUIScreen.main.screenshot()
                let file = "menu-\(state)-\(name)-\(Int(app.frame.width))w"
                try? shot.pngRepresentation.write(to: folder.appendingPathComponent(file + ".png"))
                let kept = XCTAttachment(screenshot: shot)
                kept.name = file
                kept.lifetime = .keepAlways
                add(kept)
                app.terminate()
            }
        }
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
        XCTAssertTrue(wait("SuiteShowcaseHeadline").exists)
        tap("SuiteShowcaseClose")
        _ = settingsRow("settings.look.classic")
        waitValue("settings.look.classic", equals: "selected")
        XCTAssertEqual(element("settings.look.neon").value as? String, "locked")
    }

    // MARK: Pack sheet

    /// A pack's product id, as the pack sheet names its picture and its tile.
    private func productID(_ pack: String) -> String { "com.cenode.Tri_Add.pack.\(pack)" }

    /// The pack's picture, scrolled to where a tap lands on it: down the page until its shelf is clear of the buy panel, then along
    /// the shelf.
    private func packPicture(_ pack: String) -> XCUIElement {
        let e = wait("SuitePack.\(productID(pack))")
        let page = element("SuiteShowcasePage").frame
        let buy = wait("SuiteShowcaseBuy").frame
        // On a narrow sheet the buy panel (tiles, then the button) covers the page's lower part; on a wide one it sits beside it.
        let bottom = buy.midX < page.maxX ? buy.minY - 130 : page.maxY - 40
        let top = page.minY + 90
        for _ in 0..<20 {
            let f = e.frame
            if f.midY > bottom { drag(from: CGPoint(x: page.minX + 12, y: bottom - 10), by: CGVector(dx: 0, dy: -min(f.midY - bottom + 60, bottom - top - 20))) }
            else if f.midY < top { drag(from: CGPoint(x: page.minX + 12, y: top + 10), by: CGVector(dx: 0, dy: min(top - f.midY + 60, bottom - top - 20))) }
            else if f.midX > page.maxX - 40 { drag(from: CGPoint(x: page.maxX - 30, y: f.midY), by: CGVector(dx: -page.width * 0.5, dy: 0)) }
            else if f.midX < page.minX + 40 { drag(from: CGPoint(x: page.minX + 30, y: f.midY), by: CGVector(dx: page.width * 0.5, dy: 0)) }
            else { break }
        }
        return e
    }

    private func drag(from point: CGPoint, by offset: CGVector) {
        let start = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(offset), withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    func testPackSheetCarriesTheSupportNoteAndRestore() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        wait("SuiteShowcaseHeadline")
        for pack in ["neon", "pastel", "retro", "earth", "precision", "painter", "gauntlet"] {
            let label = element("SuitePack.\(productID(pack))").label
            XCTAssertTrue(label.contains("$1.99"), "\(pack): \(label)")
        }
        XCTAssertTrue(element("SuiteShowcaseRestore").exists)
        XCTAssertTrue(element("SuiteShowcaseTerms").exists)
        XCTAssertTrue(element("SuiteShowcasePrivacy").exists)
        let note = element("SuiteSupportNote")
        note.scrollIntoView(in: app)
        XCTAssertTrue(note.label.contains("completely optional"))
        XCTAssertTrue(note.label.contains("more than 24 apps"))
    }

    func testBuyingAPackUnlocksIt() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        wait("SuiteShowcaseHeadline")
        packPicture("earth").tap()
        let tile = "SuiteOffer.\(productID("earth"))"
        wait(tile)
        XCTAssertTrue(element("SuiteShowcaseBuy").label.contains("$1.99"))
        tap("SuiteShowcaseBuy")
        waitGone(tile)
        let earth = packPicture("earth")
        XCTAssertTrue(earth.label.contains("Yours"), earth.label)
        XCTAssertFalse(earth.isEnabled, "a bought pack is not for sale again")
        XCTAssertTrue(packPicture("retro").isEnabled, "other packs stay locked")
        XCTAssertFalse(element("SuitePack.\(productID("retro"))").label.contains("Yours"))
    }

    func testFreePickIsOneTimeOnly() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.packs").tap()
        XCTAssertTrue(wait("SuiteShowcaseFreePickNote").exists)
        packPicture("pastel").tap()
        wait("SuiteOffer.\(productID("pastel"))")
        tap("SuiteShowcaseFreePick")
        tap("SuiteShowcaseFreePickConfirm")
        waitGone("SuiteShowcaseFreePickNote") // the pick is spent
        waitGone("SuiteShowcaseFreePick")     // no second free pack
        let pastel = packPicture("pastel")
        XCTAssertTrue(pastel.label.contains("Yours"), pastel.label)
        XCTAssertFalse(pastel.isEnabled)
        XCTAssertTrue(packPicture("neon").isEnabled, "the rest are still for sale")
        XCTAssertTrue(element("SuitePack.\(productID("neon"))").label.contains("$1.99"))
    }

    func testLockedLookOpensOnItsOwnPack() {
        openSettings(["-UITestPacksLocked"])
        settingsRow("settings.look.retro").tap()
        let tile = wait("SuiteOffer.\(productID("retro"))")
        XCTAssertTrue(tile.isSelected, "the tapped look is the one offered")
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
        XCTAssertTrue(wait("SuiteShowcaseHeadline").exists)
        XCTAssertTrue(wait("SuiteOffer.com.cenode.Tri_Add.pack.painter").isSelected, "the tapped challenge is the one offered")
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
