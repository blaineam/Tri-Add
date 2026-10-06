//
//  ScreenshotUITests.swift
//  TriAddScreenshotUITests
//
//  Opens the simulator's demo conversation in Messages and launches the Tri-Add
//  iMessage app, then HOLDS so Tools/capture_screenshots.sh can sample frames
//  with `simctl io screenshot` (reliable headless, unlike XCUIScreen). The scene
//  is chosen out-of-band: the rig writes `triaddIMessageScreenshotMode` into the
//  extension's defaults before each run, and the extension renders that state.
//
//  iOS 27 traps (learned on Ridgeshot, 2026-09-23):
//  * use the sample thread +1 (888) 555-1212 — the other sample thread carries
//    an unknown-sender "Report Spam" banner, so never "first cell";
//  * the "+" button's label is LOCALIZED ("add", "Hinzufügen", …) — take the
//    entry bar's first button;
//  * scroll the app menu by swiping an ON-SCREEN cell; a stale off-screen
//    frame once tapped Audio.
//
import XCTest

@MainActor
final class ScreenshotUITests: XCTestCase {

    private let extensionID = "com.cenode.Tri-Add.messages"
    private let demoThread = "+1 (888) 555-1212"

    func testCaptureIMessageScene() throws {
        continueAfterFailure = true
        let messages = XCUIApplication(bundleIdentifier: "com.apple.MobileSMS")
        messages.terminate()
        messages.launch()
        sleep(3)

        // A leftover New Message sheet covers the list.
        let compose = messages.navigationBars["CKComposeChat"]
        if compose.exists { compose.buttons.element(boundBy: compose.buttons.count - 1).tap(); sleep(1) }

        let thread = messages.cells.matching(NSPredicate(format: "label BEGINSWITH %@", demoThread)).firstMatch
        XCTAssertTrue(thread.waitForExistence(timeout: 10), "demo thread \(demoThread) not found")
        thread.tap()
        sleep(2)

        let appCell = messages.descendants(matching: .any).matching(NSPredicate(
            format: "identifier CONTAINS %@", extensionID)).firstMatch
        let plus = messages.descendants(matching: .any)
            .matching(identifier: "MessageEntryView").firstMatch
            .buttons.firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 10), "apps (+) button not found")
        plus.tap()
        XCTAssertTrue(appCell.waitForExistence(timeout: 20), "Tri-Add not listed in the Messages app menu")

        var scrolls = 0
        let screen = messages.windows.firstMatch.frame
        func onScreen() -> Bool {
            appCell.exists && screen.insetBy(dx: 0, dy: 40).contains(
                CGPoint(x: appCell.frame.midX, y: appCell.frame.midY))
        }
        while !onScreen() && scrolls < 5 {
            let visible = messages.descendants(matching: .any).matching(NSPredicate(
                format: "identifier BEGINSWITH 'com.apple.messages.MSMessageExtensionBalloonPlugin'"))
                .allElementsBoundByIndex.filter { $0.isHittable }
            guard let anchor = visible.dropFirst(visible.count / 2).first else { break }
            anchor.swipeUp(velocity: .slow)
            sleep(1)
            scrolls += 1
        }
        XCTAssertTrue(onScreen(), "Tri-Add menu cell never scrolled on screen")
        if onScreen() {
            appCell.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            // The capture rig waits for this marker before sampling frames.
            print("TRIADD-OPENED")
        }

        // Hold while the rig samples the fully rendered frame.
        sleep(12)
        if ProcessInfo.processInfo.environment["DUMP_HIERARCHY"] == "1" {
            print("HIERARCHY-AFTER\n\(messages.debugDescription)")
        }
        sleep(28)
    }
}
