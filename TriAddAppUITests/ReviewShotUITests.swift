import XCTest

/// App Review screenshots: one for each purchase the pack sheet sells, with that purchase selected. Uses the DEBUG capture scene
/// (`-screensPacks -screensPacksFocus <id>`), which shows the real pack sheet with list prices; the simulator has no App Store
/// catalogue before review.
@MainActor
final class ReviewShotUITests: XCTestCase {
    private static let packs = ["neon", "pastel", "earth", "retro", "precision", "painter", "gauntlet"]
    private static let plans = ["playerwon.monthly", "playerwon.yearly", "ultimate.monthly", "ultimate.yearly", "ultimate.lifetime"]

    func testReviewScreenshotOfEveryPurchase() {
        continueAfterFailure = false
        let ids = Self.packs.map { "com.cenode.Tri_Add.pack.\($0)" } + Self.plans.map { "com.cenode.Tri_Add.suite.\($0)" }
        for id in ids {
            let app = XCUIApplication()
            app.launchArguments = ["-screensPacks", "-screensPacksFocus", id, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
            app.launch()
            let tile = app.descendants(matching: .any)["SuiteOffer.\(id)"]
            XCTAssertTrue(tile.waitForExistence(timeout: 30), "\(id) must be on the pack sheet")
            // The shared screen keeps a pack it was opened on, but moves a bundle back to its yearly plan when offers update,
            // so a plan is tapped, as a person would.
            if id.contains(".suite.") { tile.tap() }
            XCTAssertTrue(tile.isSelected, "\(id) must be the selected purchase")
            Thread.sleep(forTimeInterval: 3) // the sheet and its pictures settle
            let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            a.name = "review-\(id)"; a.lifetime = .keepAlways; add(a)
            app.terminate()
        }
    }
}
