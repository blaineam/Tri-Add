import XCTest

/// Unit tests for the watch drag-to-pair state machine. The source file
/// (TriAddWatch/PairDragModel.swift) is pure CoreGraphics, so it compiles
/// directly into this iOS test bundle — the watch app has no test host.
final class PairDragModelTests: XCTestCase {

    /// Three 46-pt bubbles laid out like the watch HStack (12-pt spacing).
    private func threeBubbles() -> [Int: CGRect] {
        [
            0: CGRect(x: 0, y: 0, width: 46, height: 46),
            1: CGRect(x: 58, y: 0, width: 46, height: 46),
            2: CGRect(x: 116, y: 0, width: 46, height: 46),
        ]
    }

    private func model() -> PairDragModel {
        var m = PairDragModel()
        m.bubbleFrames = threeBubbles()
        return m
    }

    func testStartsIdle() {
        let m = PairDragModel()
        XCTAssertEqual(m.phase, .idle)
        XCTAssertNil(m.sourceIndex)
        XCTAssertNil(m.hoverTarget)
        XCTAssertFalse(m.isDragging)
    }

    func testDragWithNoTargetIsDragging() {
        var m = model()
        let transition = m.dragChanged(source: 0, location: CGPoint(x: 23, y: 120))
        XCTAssertEqual(transition, .none)
        XCTAssertEqual(m.phase, .dragging(source: 0))
        XCTAssertEqual(m.sourceIndex, 0)
        XCTAssertNil(m.hoverTarget)
        XCTAssertTrue(m.isDragging)
    }

    func testEnteringTargetReturnsEntered() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 23, y: 23))
        let transition = m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        XCTAssertEqual(transition, .entered)
        XCTAssertEqual(m.phase, .hovering(source: 0, target: 1))
        XCTAssertEqual(m.hoverTarget, 1)
    }

    func testStayingOnSameTargetReturnsNone() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        let transition = m.dragChanged(source: 0, location: CGPoint(x: 83, y: 25))
        XCTAssertEqual(transition, .none)
        XCTAssertEqual(m.hoverTarget, 1)
    }

    func testLeavingTargetReturnsExited() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        let transition = m.dragChanged(source: 0, location: CGPoint(x: 81, y: 150))
        XCTAssertEqual(transition, .exited)
        XCTAssertEqual(m.phase, .dragging(source: 0))
    }

    func testSwitchingTargetsReturnsSwitched() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        let transition = m.dragChanged(source: 0, location: CGPoint(x: 139, y: 23))
        XCTAssertEqual(transition, .switched)
        XCTAssertEqual(m.hoverTarget, 2)
    }

    func testSourceBubbleIsNeverItsOwnTarget() {
        var m = model()
        let transition = m.dragChanged(source: 1, location: CGPoint(x: 81, y: 23))
        XCTAssertEqual(transition, .none)
        XCTAssertEqual(m.phase, .dragging(source: 1))
    }

    func testSlopExtendsHitRadiusGenerously() {
        var m = model()
        // Bubble 1 center is (81, 23), radius 23 + 12 slop = 35.
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23 + 34))
        XCTAssertEqual(m.hoverTarget, 1, "34 pt from center is inside radius+slop")
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23 + 36))
        XCTAssertNil(m.hoverTarget, "36 pt from center is outside radius+slop")
    }

    func testNearestBubbleWinsWhenSlopRegionsOverlap() {
        var m = model()
        // x = 100 is between bubbles 1 (center 81) and 2 (center 139), within
        // slop range of both; bubble 1 is nearer.
        m.dragChanged(source: 0, location: CGPoint(x: 100, y: 23))
        XCTAssertEqual(m.hoverTarget, 1)
        // Mirror point nearer to bubble 2.
        m.dragChanged(source: 0, location: CGPoint(x: 120, y: 23))
        XCTAssertEqual(m.hoverTarget, 2)
    }

    func testReleaseOverTargetReturnsPairAndResets() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        let pair = m.dragEnded()
        XCTAssertEqual(pair?.source, 0)
        XCTAssertEqual(pair?.target, 1)
        XCTAssertEqual(m.phase, .idle)
    }

    func testReleaseOverNothingReturnsNilAndResets() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 150))
        XCTAssertNil(m.dragEnded())
        XCTAssertEqual(m.phase, .idle)
    }

    func testCancelResets() {
        var m = model()
        m.dragChanged(source: 2, location: CGPoint(x: 81, y: 23))
        m.cancel()
        XCTAssertEqual(m.phase, .idle)
        XCTAssertNil(m.dragEnded())
    }

    func testHoverIsForgottenWhenSourceChanges() {
        var m = model()
        m.dragChanged(source: 0, location: CGPoint(x: 81, y: 23))
        // A fresh gesture from a different bubble must not inherit the old
        // hover state — re-entering the same target should read as `entered`.
        let transition = m.dragChanged(source: 2, location: CGPoint(x: 81, y: 23))
        XCTAssertEqual(transition, .entered)
        XCTAssertEqual(m.phase, .hovering(source: 2, target: 1))
    }
}
