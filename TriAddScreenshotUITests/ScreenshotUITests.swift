//
//  ScreenshotUITests.swift
//  TriAddScreenshotUITests
//
//  Drives the real Messages app to display the Tri-Add iMessage extension and
//  writes a full-screen PNG to the runner's Documents (pulled out by
//  Tools/capture_imessage.sh via `simctl get_app_container`). The scene is chosen
//  out-of-band via the `triaddIMessageScreenshotMode` default; the extension
//  reads it on activation and renders.
//
import XCTest

@MainActor
final class ScreenshotUITests: XCTestCase {

    override func setUp() {
        super.setUp()
        continueAfterFailure = true
    }

    /// Dismiss any first-run Messages onboarding sheets (Check In, etc.) that
    /// would otherwise block the conversation/app drawer.
    private func dismissOnboarding(_ app: XCUIApplication) {
        for label in ["Not Now", "Continue", "Dismiss", "Cancel", "Done", "Skip"] {
            let b = app.buttons[label]
            if b.exists && b.isHittable { b.tap(); usleep(600_000) }
        }
    }

    private func writePNG() {
        let shot = XCUIScreen.main.screenshot()
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? shot.pngRepresentation.write(to: dir.appendingPathComponent("imessage.png"))
        let a = XCTAttachment(screenshot: shot)
        a.name = "imessage"; a.lifetime = .keepAlways
        add(a)
    }

    func testCaptureIMessageScene() {
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        messages.launch()
        sleep(2)
        dismissOnboarding(messages)

        // Open the demo conversation.
        let cell = messages.cells.firstMatch
        if cell.waitForExistence(timeout: 10) { cell.tap() }
        sleep(2)
        dismissOnboarding(messages)

        // Open the app drawer via the compose "add" button (iOS 26 label).
        let add = messages.buttons["add"]
        if add.waitForExistence(timeout: 6) {
            add.tap(); sleep(2)
            dismissOnboarding(messages)
        }

        // Find the Tri-Add iMessage app (by extension bundle id or label) and open it.
        let tri = messages.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier CONTAINS %@ OR label CONTAINS %@",
                                  "com.cenode.Tri-Add.messages", "Tri-Add"))
            .firstMatch
        if tri.waitForExistence(timeout: 8) {
            tri.tap()
        } else {
            // Fallback: swipe the app strip and retry.
            messages.swipeLeft(); usleep(800_000)
            let tri2 = messages.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "Tri-Add")).firstMatch
            if tri2.exists { tri2.tap() }
        }

        // Hold with the extension open so an external `simctl io screenshot`
        // (which, unlike XCUIScreen, works headless) can grab the real frame.
        writePNG()
        sleep(30)
        writePNG()
    }
}
