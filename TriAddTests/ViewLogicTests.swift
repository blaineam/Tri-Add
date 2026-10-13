import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// Pure helpers extracted from the SwiftUI screens.
@MainActor
final class ViewLogicTests: XCTestCase {

    // MARK: ResultsView
    func testNewBestNeedsTyingTheBestAndPastLevelOne() {
        XCTAssertTrue(ResultsView.isNewBest(level: 5, bestLevel: 5), "ties count — the store already committed it")
        XCTAssertTrue(ResultsView.isNewBest(level: 9, bestLevel: 5))
        XCTAssertFalse(ResultsView.isNewBest(level: 4, bestLevel: 5))
        XCTAssertFalse(ResultsView.isNewBest(level: 1, bestLevel: 0), "level 1 is never a celebration")
    }

    func testShareTextCarriesTheLevelAndOneLink() {
        let t = ResultsView.shareText(level: 17)
        XCTAssertTrue(t.contains("17"))
        XCTAssertTrue(t.hasSuffix(ResultsView.shareURL))
        XCTAssertEqual(t.components(separatedBy: "https://").count - 1, 1)
    }

    // MARK: RootView
    func testFirstRunRoutesIntoTheWalkthroughOnlyFromTheMenu() {
        XCTAssertEqual(RootView.firstRunRoute(tutorialDone: false, current: .menu), .tutorial)
        XCTAssertEqual(RootView.firstRunRoute(tutorialDone: true, current: .menu), .menu)
        XCTAssertEqual(RootView.firstRunRoute(tutorialDone: false, current: .playing), .playing,
                       "a screenshot/UI-test route is never overridden")
        XCTAssertEqual(RootView.firstRunRoute(tutorialDone: false, current: .results(finalScore: 1, level: 2, maxD: 0.1)),
                       .results(finalScore: 1, level: 2, maxD: 0.1))
    }

    func testInversionForcesTheOppositeScheme() {
        XCTAssertNil(RootView.forcedScheme(for: .respectSystem, trueSystem: .dark))
        XCTAssertNil(RootView.forcedScheme(for: .respectSystem, trueSystem: .light))
        XCTAssertEqual(RootView.forcedScheme(for: .inverted, trueSystem: .dark), .light)
        XCTAssertEqual(RootView.forcedScheme(for: .inverted, trueSystem: .light), .dark)
    }

    func testAppRouteEquality() {
        XCTAssertEqual(AppRoute.imessage(coop: true), .imessage(coop: true))
        XCTAssertNotEqual(AppRoute.imessage(coop: true), .imessage(coop: false))
        XCTAssertNotEqual(AppRoute.menu, .playing)
    }

    // MARK: AchievementBadge
    func testEveryAchievementHasBadgeArt() {
        for a in Achievements.registry {
            XCTAssertNotNil(AchievementBadge.specs[a.id], "\(a.id) would render the generic seal")
        }
        let symbols = AchievementBadge.specs.values.map(\.symbol)
        XCTAssertEqual(Set(symbols).count, symbols.count, "each badge has its own glyph")
    }

    // MARK: ModeIndicatorView
    func testModeIndicatorIconAndTintFollowTheMode() {
        let add = ModeIndicatorView(mode: .additive), sub = ModeIndicatorView(mode: .subtractive)
        XCTAssertEqual(add.icon, "sun.max.fill")
        XCTAssertEqual(sub.icon, "paintpalette.fill")
        XCTAssertNotEqual(add.tint, sub.tint)
    }

    // MARK: FeedbackBanner
    func testEveryBannerKindHasDistinctArtAndTint() {
        let kinds: [FeedbackBanner.Kind] = [.success, .perfect, .failure, .inversion, .lifeGained, .gameOver]
        let banners = kinds.map { FeedbackBanner(kind: $0, headline: "h", subline: nil) }
        XCTAssertEqual(Set(banners.map(\.systemImage)).count, kinds.count)
        for b in banners { XCTAssertGreaterThanOrEqual(b.gradient.count, 2) }
        XCTAssertEqual(banners[0], banners[0])
        XCTAssertNotEqual(banners[0], FeedbackBanner(kind: .success, headline: "h", subline: nil),
                          "banners are identified by id, not content")
    }

    // MARK: ShakeEffect
    func testShakeIsZeroAtRestAndOscillatesWithinTravel() {
        let rest = ShakeEffect(animatableData: 0).effectValue(size: .zero).m31
        XCTAssertEqual(rest, 0, accuracy: 1e-9)
        var maxTx: CGFloat = 0
        for i in 0...100 {
            let tx = ShakeEffect(travel: 9, shakes: 4, animatableData: CGFloat(i) / 100).effectValue(size: .zero).m31
            XCTAssertLessThanOrEqual(abs(tx), 9 + 1e-9)
            maxTx = max(maxTx, abs(tx))
        }
        XCTAssertEqual(maxTx, 9, accuracy: 0.05)
        let whole = ShakeEffect(travel: 9, shakes: 4, animatableData: 1).effectValue(size: .zero).m31
        XCTAssertEqual(whole, 0, accuracy: 1e-9, "a whole number of shakes returns home")
    }

    // MARK: MixBoardView geometry
    private let d = MixBoardView.defaultDiameter

    func testBubblePositionsStayInsideTheBoardAndAreDistinct() {
        for size in [CGSize(width: 350, height: 420), CGSize(width: 390, height: 600),
                     CGSize(width: 1000, height: 700), CGSize(width: 320, height: 300)] {
            let ps = MixBoardView.bubblePositions(in: size, diameter: d)
            XCTAssertEqual(ps.count, 3)
            XCTAssertEqual(ps[0].x, size.width / 2, accuracy: 0.001, "top bubble is centered")
            XCTAssertLessThan(ps[1].x, ps[2].x)
            XCTAssertEqual(ps[1].y, ps[2].y, accuracy: 0.001, "bottom two share a row")
            XCTAssertLessThan(ps[0].y, ps[1].y)
            XCTAssertGreaterThanOrEqual(ps[0].y, d / 2, "top bubble not clipped")
            for p in ps { XCTAssertGreaterThanOrEqual(p.x, d / 2 - 0.5); XCTAssertLessThanOrEqual(p.x, size.width - d / 2 + 0.5) }
        }
    }

    func testIpadBoardCapsTheTriangleSpan() {
        let phone = MixBoardView.bubblePositions(in: CGSize(width: 390, height: 600), diameter: d)
        let pad = MixBoardView.bubblePositions(in: CGSize(width: 1200, height: 700), diameter: d)
        XCTAssertLessThanOrEqual(pad[2].x - pad[1].x, 600, "span is at most half the width")
        XCTAssertGreaterThan(pad[2].x - pad[1].x, phone[2].x - phone[1].x, "but wider than the phone's")
    }

    func testGrabbingPicksTheNearestBubbleWithinReach() {
        let ps = MixBoardView.bubblePositions(in: CGSize(width: 390, height: 600), diameter: d)
        XCTAssertEqual(MixBoardView.grabbed(at: ps[1], positions: ps, diameter: d), 1)
        XCTAssertEqual(MixBoardView.grabbed(at: CGPoint(x: ps[2].x + 10, y: ps[2].y - 10), positions: ps, diameter: d), 2)
        XCTAssertNil(MixBoardView.grabbed(at: CGPoint(x: ps[0].x, y: ps[0].y + d * 0.8), positions: ps, diameter: d),
                     "0.8 diameters from a center is past the 0.7 grab radius")
    }

    func testConnectingNeedsTheDragPointNearAnotherBubble() {
        let ps = MixBoardView.bubblePositions(in: CGSize(width: 390, height: 600), diameter: d)
        XCTAssertEqual(MixBoardView.nearestOther(to: ps[2], from: 1, positions: ps, diameter: d), 2)
        XCTAssertNil(MixBoardView.nearestOther(to: ps[1], from: 1, positions: ps, diameter: d),
                     "a bubble never connects to itself")
        XCTAssertNil(MixBoardView.nearestOther(to: CGPoint(x: -500, y: -500), from: 0, positions: ps, diameter: d),
                     "a drag far from every bubble connects to nothing")
    }
}
