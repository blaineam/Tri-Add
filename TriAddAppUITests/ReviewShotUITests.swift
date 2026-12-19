import XCTest

/// App Review screenshot of the Ultimate Lifetime purchase. Uses the DEBUG capture scene (`-screensPacksLifetime`),
/// which shows the real pack sheet with list prices; the simulator has no App Store catalogue before review.
@MainActor
final class ReviewShotUITests: XCTestCase {
    func testLifetimeReviewScreenshot() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-screensPacksLifetime", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        let card = app.descendants(matching: .any)["PlayerWonLifetime"]
        XCTAssertTrue(card.waitForExistence(timeout: 30), "the lifetime card must be on the pack sheet")
        Thread.sleep(forTimeInterval: 4) // the scene scrolls to the card after two seconds
        let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        a.name = "review-lifetime"; a.lifetime = .keepAlways; add(a)
        app.terminate()
    }
}
