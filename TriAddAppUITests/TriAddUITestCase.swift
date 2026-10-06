import XCTest

/// Shared base for the Tri-Add app UI tests. Every launch runs in the app's
/// DEBUG-only `-UITestMode` (isolated defaults seeded with fixtures, fixed game
/// seed, no Game Center / audio / review prompt, reduced motion) and pins the
/// language so label assertions are stable.
@MainActor
class TriAddUITestCase: XCTestCase {
    var app: XCUIApplication!

    /// Fixture values seeded by `UITestMode` in the app.
    enum Fixture {
        static let bestScore = 1480
        static let bestLevel = 12
        static let maxDifficultyPercent = 62
        static let unlockedAchievements = ["FirstMovie", "ExtraLife", "triadd.subtractive.first"]
        static let lockedAchievement = "triadd.inversion.first"
    }

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        app?.terminate()
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    @discardableResult
    func launch(_ args: [String] = [], scene: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + args
        if let scene { app.launchArguments += ["-UITestScene", scene] }
        app.launch()
        self.app = app
        return app
    }

    var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    // MARK: - Element lookup

    func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// The text part of an identified SwiftUI `Label` (whose icon carries the
    /// same identifier).
    func text(_ id: String, timeout: TimeInterval = 10,
              file: StaticString = #filePath, line: UInt = #line) -> String {
        let e = app.staticTexts.matching(identifier: id).firstMatch
        XCTAssertTrue(e.exists || e.waitForExistence(timeout: timeout), "\(id) text never appeared", file: file, line: line)
        return e.label
    }

    @discardableResult
    func wait(_ id: String, timeout: TimeInterval = 10,
              file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        XCTAssertTrue(e.exists || e.waitForExistence(timeout: timeout), "\(id) never appeared", file: file, line: line)
        return e
    }

    func waitGone(_ id: String, timeout: TimeInterval = 10,
                  file: StaticString = #filePath, line: UInt = #line) {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: element(id))
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: timeout), .completed,
                       "\(id) never went away", file: file, line: line)
    }

    /// Wait until `element(id)`'s label satisfies `predicate` (e.g. a HUD
    /// number changing after a round).
    func waitLabel(_ id: String, equals expected: String, timeout: TimeInterval = 10,
                   file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        let p = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: e)
        let r = XCTWaiter().wait(for: [p], timeout: timeout)
        XCTAssertEqual(r, .completed, "\(id) label was '\(e.exists ? e.label : "<missing>")', expected '\(expected)'",
                       file: file, line: line)
    }

    func waitValue(_ id: String, equals expected: String, timeout: TimeInterval = 10,
                   file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        let p = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", expected), object: e)
        let r = XCTWaiter().wait(for: [p], timeout: timeout)
        XCTAssertEqual(r, .completed,
                       "\(id) value was '\(e.exists ? (e.value as? String ?? "nil") : "<missing>")', expected '\(expected)'",
                       file: file, line: line)
    }

    /// Poll `condition` (each check is an accessibility snapshot round-trip,
    /// so this never spins hot) until it holds or `timeout` passes.
    @discardableResult
    func waitUntil(timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
        }
        return condition()
    }

    /// Rotate and wait for the app's window to actually take the new shape, so
    /// later taps don't land on mid-rotation frames.
    func rotate(to orientation: UIDeviceOrientation, file: StaticString = #filePath, line: UInt = #line) {
        XCUIDevice.shared.orientation = orientation
        let window = app.windows.firstMatch
        let ok = waitUntil {
            let f = window.frame
            return orientation.isLandscape ? f.width > f.height : f.height > f.width
        }
        XCTAssertTrue(ok, "window never rotated to \(orientation.rawValue)", file: file, line: line)
    }

    func tap(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(id, file: file, line: line).tap()
    }

    // MARK: - Board play

    /// The current round's solution pair, from the DEBUG-only `board.solution`
    /// element (present only while the board accepts input).
    func solutionPair(file: StaticString = #filePath, line: UInt = #line) -> (Int, Int) {
        let e = wait("board.solution", timeout: 10, file: file, line: line)
        let parts = (e.value as? String ?? "").split(separator: "|")[0].split(separator: ",").compactMap { Int($0) }
        XCTAssertEqual(parts.count, 2, "bad board.solution value \(String(describing: e.value))", file: file, line: line)
        return (parts.first ?? 0, parts.last ?? 1)
    }

    /// The round index exposed alongside the solution (to tell rounds apart).
    func roundIndex() -> Int {
        let v = element("board.solution").value as? String ?? ""
        return Int(v.split(separator: "|").last ?? "") ?? -1
    }

    /// Any pair that is NOT the solution.
    func wrongPair() -> (Int, Int) {
        let (a, b) = solutionPair()
        let all = [(0, 1), (0, 2), (1, 2)]
        return all.first { Set([$0.0, $0.1]) != Set([a, b]) }!
    }

    /// Drag bubble `i` onto bubble `j` (a press-and-drag on the board's single
    /// gesture), committing the mix on release.
    func mix(_ i: Int, _ j: Int, file: StaticString = #filePath, line: UInt = #line) {
        let from = wait("board.bubble.\(i)", file: file, line: line)
        let to = wait("board.bubble.\(j)", file: file, line: line)
        let start = from.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let end = to.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    func playCorrect(file: StaticString = #filePath, line: UInt = #line) {
        let (a, b) = solutionPair(file: file, line: line)
        mix(a, b, file: file, line: line)
    }

    func playWrong(file: StaticString = #filePath, line: UInt = #line) {
        _ = solutionPair(file: file, line: line)
        let (a, b) = wrongPair()
        mix(a, b, file: file, line: line)
    }

    var fullHearts: Int { app.images.matching(identifier: "hud.heart.full").count }
}
