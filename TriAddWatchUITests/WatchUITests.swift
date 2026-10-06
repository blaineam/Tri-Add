import XCTest

/// Apple Watch play board + game over, in the app's DEBUG `-UITestMode`
/// (fixed seed, isolated defaults, the solution exposed as `watch.solution`).
@MainActor
final class WatchUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        app?.terminate()
        try await super.tearDown()
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
    }

    private func element(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    @discardableResult
    private func wait(_ id: String, timeout: TimeInterval = 15,
                      file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let e = element(id)
        XCTAssertTrue(e.exists || e.waitForExistence(timeout: timeout), "\(id) never appeared", file: file, line: line)
        return e
    }

    private func waitLabel(_ id: String, equals expected: String, timeout: TimeInterval = 10,
                           file: StaticString = #filePath, line: UInt = #line) {
        let e = element(id)
        let p = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", expected), object: e)
        XCTAssertEqual(XCTWaiter().wait(for: [p], timeout: timeout), .completed,
                       "\(id) label was '\(e.exists ? e.label : "<missing>")', expected '\(expected)'",
                       file: file, line: line)
    }

    private var hearts: Int { app.images.matching(identifier: "watch.heart").count }

    private func solution(file: StaticString = #filePath, line: UInt = #line) -> (Int, Int) {
        let v = wait("watch.solution", file: file, line: line).value as? String ?? ""
        let p = v.split(separator: ",").compactMap { Int($0) }
        XCTAssertEqual(p.count, 2, "bad watch.solution \(v)", file: file, line: line)
        return (p.first ?? 0, p.last ?? 1)
    }

    private func wrongPair() -> (Int, Int) {
        let (a, b) = solution()
        return [(0, 1), (0, 2), (1, 2)].first { Set([$0.0, $0.1]) != Set([a, b]) }!
    }

    private func tapPair(_ a: Int, _ b: Int) {
        wait("watch.bubble.\(a)").tap()
        wait("watch.bubble.\(b)").tap()
    }

    /// Wait for the flash of the previous answer to clear so the next pair
    /// lands on the next round's board.
    private func waitFlashGone() {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"),
                                             object: element("watch.flash"))
        _ = XCTWaiter().wait(for: [gone], timeout: 5)
    }

    func testBoardShowsHUD() {
        launch()
        XCTAssertEqual(wait("watch.level").label, "Lv 1")
        XCTAssertEqual(hearts, 3)
        XCTAssertEqual(wait("watch.mode").value as? String, "LIGHT")
        wait("watch.target")
        for i in 0..<3 { wait("watch.bubble.\(i)") }
    }

    func testTapPairCorrectAdvancesLevel() {
        launch()
        wait("watch.level")
        let (a, b) = solution()
        tapPair(a, b)
        XCTAssertEqual(wait("watch.flash").value as? String, "correct")
        waitLabel("watch.level", equals: "Lv 2")
        // The first correct answer of a day earns a bonus life, and with the
        // fixed UI-test seed it is also an exact ("perfect") mix: 3 → 5.
        XCTAssertEqual(hearts, 5)
    }

    func testTapPairWrongCostsHeart() {
        launch()
        wait("watch.level")
        let (a, b) = wrongPair()
        tapPair(a, b)
        XCTAssertEqual(wait("watch.flash").value as? String, "wrong")
        let third = app.images.matching(identifier: "watch.heart").element(boundBy: 2)
        let p = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: third)
        XCTAssertEqual(XCTWaiter().wait(for: [p], timeout: 5), .completed)
        XCTAssertEqual(hearts, 2)
        XCTAssertEqual(element("watch.level").label, "Lv 1")
    }

    func testTappingSameBubbleTwiceDeselects() {
        launch()
        let b0 = wait("watch.bubble.0")
        b0.tap()
        XCTAssertEqual(b0.value as? String, "selected")
        b0.tap()
        XCTAssertEqual(element("watch.bubble.0").value as? String, "idle")
        XCTAssertFalse(element("watch.flash").exists, "deselecting must not submit")
    }

    func testDragPairSubmits() {
        launch()
        wait("watch.level")
        let (a, b) = solution()
        let from = wait("watch.bubble.\(a)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let to = wait("watch.bubble.\(b)").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.1, thenDragTo: to)
        waitLabel("watch.level", equals: "Lv 2")
    }

    func testGameOverAndPlayAgain() {
        launch()
        wait("watch.level")
        for _ in 0..<3 {
            waitFlashGone()
            let (a, b) = wrongPair()
            tapPair(a, b)
        }
        XCTAssertEqual(wait("watch.gameOver.title").label, "Game Over")
        XCTAssertEqual(wait("watch.gameOver.level").label, "Level 1")
        wait("watch.playAgain").tap()
        waitLabel("watch.level", equals: "Lv 1")
        XCTAssertEqual(hearts, 3)
    }

    func testGameOverScreenshotScene() {
        launch(["-screensGameOver"])
        XCTAssertEqual(wait("watch.gameOver.title").label, "Game Over")
        XCTAssertEqual(wait("watch.gameOver.level").label, "Level 7")
    }
}
