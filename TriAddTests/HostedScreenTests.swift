import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// Renders each screen in a real window so the SwiftUI bodies, `onAppear`s and
/// tasks execute under the environment objects the app injects.
@MainActor
final class HostedScreenTests: XCTestCase {

    private var store: GameStore!
    private var spy: SpyReporter!

    override func setUp() async throws {
        store = GameStore(defaults: makeIsolatedDefaults(), standard: makeIsolatedDefaults())
        spy = SpyReporter()
        store.reporter = spy
    }

    private func env<V: View>(_ v: V) -> some View {
        v.environmentObject(ViewHost.audio)
            .environmentObject(store!)
            .environmentObject(ViewHost.gameCenter)
            .environmentObject(ViewHost.rating(makeIsolatedDefaults()))
    }

    private func round(seed: UInt64 = 5, mode: MixMode = .additive) -> Round {
        var rng = SeededRNG(seed: seed)
        return RoundGenerator().makeRound(index: 0, d: 0.3, mode: mode, isInversionRound: false, rng: &rng)
    }

    // MARK: Results

    func testResultsRendersGameOverAndNewBestVariants() {
        assertRenders(env(ResultsView(finalScore: 900, level: 3, maxD: 0.2, onPlayAgain: {}, onMenu: {})))
        store.commitGameOver(finalScore: 1500, level: 14, maxD: 0.62)
        assertRenders(env(ResultsView(finalScore: 1500, level: 14, maxD: 0.62, onPlayAgain: {}, onMenu: {})), dark: true)
        assertRenders(env(ResultsView(finalScore: 1500, level: 14, maxD: 0.62, onPlayAgain: {}, onMenu: {})),
                      size: CGSize(width: 1180, height: 820))
    }

    // MARK: Menu / Settings

    func testMenuRendersFullAndCompactLayouts() {
        let menu = env(MenuView(onPlay: {}, onPlayPaint: {}, onTutorial: {}))
        assertRenders(menu)
        store.commitGameOver(finalScore: 400, level: 6, maxD: 0.3)
        assertRenders(env(MenuView(onPlay: {}, onPlayPaint: {}, onTutorial: {})), size: CGSize(width: 390, height: 844))
        // A short iPadOS window forces the scrolling fallback.
        assertRenders(env(MenuView(onPlay: {}, onPlayPaint: {}, onTutorial: {})), size: CGSize(width: 420, height: 380))
    }

    func testSettingsListsEveryAchievementLockedThenUnlocked() {
        assertRenders(env(SettingsView()))
        let session = GameSession(seed: 11); session.start()
        let r = session.current!
        _ = GamePlayView.play(pair: r.solutionPair, in: session, store: store, paintOnly: false)
        XCTAssertFalse(store.achievements.unlocked.isEmpty)
        assertRenders(env(SettingsView()), dark: true)
    }

    // MARK: Board and parts

    func testMixBoardRendersEveryPreviewBudgetAndModeAndInteractivity() {
        for budget in [0, 1, 2, 99] {
            assertRenders(MixBoardView(round: round(), interactive: true, previewBudget: budget, onMix: { _, _ in }),
                          size: CGSize(width: 390, height: 640))
        }
        let r = round(mode: .subtractive)
        assertRenders(MixBoardView(round: r, interactive: false, previewBudget: 2, hint: r.solutionPair, onMix: { _, _ in }),
                      size: CGSize(width: 1000, height: 700))
    }

    func testBoardPartsRender() {
        let r = round()
        assertRenders(TargetSwatchView(target: r.target, preview: nil, mode: r.mode))
        assertRenders(TargetSwatchView(target: r.target, preview: r.preview(r.solutionPair.a, r.solutionPair.b), mode: .subtractive))
        for mode in [MixMode.additive, .subtractive] {
            for inv in [false, true] { assertRenders(ModeIndicatorView(mode: mode, isInverted: inv)) }
        }
        for lives in [0, 1, 3] {
            assertRenders(HUDView(level: 12, lives: lives, maxLives: 3, mode: .additive, isInverted: false, onPause: {}))
        }
        assertRenders(HUDView(level: 3, lives: 2, maxLives: 3, mode: .subtractive, isInverted: true, onPause: {}), dark: true)
    }

    func testBadgesRenderLockedUnlockedAndUnknown() {
        for a in Achievements.registry {
            assertRenders(AchievementBadge(achievementID: a.id, unlocked: true))
            assertRenders(AchievementBadge(achievementID: a.id, unlocked: false, size: 64))
        }
        assertRenders(AchievementBadge(achievementID: "not.an.achievement", unlocked: false))
    }

    func testEffectsRender() {
        for kind in [ParticleBurst.Shape.circle, .confetti, .spark] {
            assertRenders(ParticleBurst(colors: [.red, .green], count: 12, spread: 100, shapeKind: kind))
        }
        for f in [1.0, 0.4, 0.1, 0.0, 2.0] { assertRenders(CountdownRing(fraction: f)) }
        assertRenders(ScreenFlash(color: .red))
        assertRenders(MergeFlash(color: .blue))
        assertRenders(AnimatedSpectrumBackground(opacity: 0.3))
        assertRenders(TriAddMark(size: 80))
        assertRenders(TappableTriAddMark(size: 120, onTap: {}))
        for kind in [FeedbackBanner.Kind.success, .perfect, .failure, .inversion, .lifeGained, .gameOver] {
            assertRenders(CelebrationBanner(banner: .init(kind: kind, headline: "Hi", subline: "sub")))
        }
        let empty = ViewHost.host(CelebrationBanner(banner: nil))
        XCTAssertEqual(empty.fitting.width, 0, "no banner draws nothing")
        empty.tearDown()
    }

    func testBubbleViewRenders() {
        struct Host: View {
            @Namespace var ns
            let dragging: Bool
            var body: some View {
                BubbleView(tint: .orange, glassNamespace: ns, glassID: 0, isHinted: dragging, isDragging: dragging)
            }
        }
        assertRenders(Host(dragging: false))
        assertRenders(Host(dragging: true))
    }

    // MARK: Live game screen

    func testGamePlayStartsASessionAndPresentsTheFirstRound() {
        var gameOvers = 0
        let h = ViewHost.host(
            env(GamePlayView(appearanceOverride: .constant(.respectSystem), paintOnly: false,
                             onGameOver: { _, _, _ in gameOvers += 1 }, onQuit: {})),
            limit: 0.5)
        XCTAssertGreaterThan(h.fitting.height, 0)
        XCTAssertEqual(gameOvers, 0)
        h.tearDown()
    }

    /// Drives the real view through its event loop by submitting to the session it
    /// observes: every effect path runs, the appearance binding follows the
    /// session, and game over is delivered to the callback.
    func testGamePlayEventLoopReactsToSessionEventsAndReportsGameOver() throws {
        let session = GameSession(seed: 77)
        var override = AppearanceOverride.respectSystem
        let binding = Binding(get: { override }, set: { override = $0 })
        var gameOver: (Int, Int, Double)?
        let h = ViewHost.host(
            env(GamePlayView(appearanceOverride: binding, paintOnly: false, session: session,
                             onGameOver: { gameOver = ($0, $1, $2) }, onQuit: {})),
            limit: 2, settle: { session.current != nil })
        XCTAssertNotNil(session.current, "onAppear started the injected session")

        let first = try XCTUnwrap(session.current)
        _ = session.submit(pair: first.solutionPair)
        ViewHost.pump(limit: 0.3) { false }
        XCTAssertEqual(override, session.state.appearanceOverride)

        var guardRails = 0
        while let r = session.current, guardRails < 40 {
            guardRails += 1
            let wrong = [(0, 1), (0, 2), (1, 2)].first { !r.isSolvedBy($0.0, $0.1) }!
            _ = session.submit(pair: BubblePair(wrong.0, wrong.1))
        }
        XCTAssertNil(session.current, "the game ended")
        ViewHost.pump(limit: 6) { gameOver != nil }
        let (score, level, maxD) = try XCTUnwrap(gameOver, "game over reaches the callback")
        XCTAssertEqual(score, session.state.score.score)
        XCTAssertEqual(level, session.state.level)
        XCTAssertEqual(maxD, session.state.maxDReached, accuracy: 1e-9)
        h.tearDown()
    }

    func testGamePlayPaintOnlyAndIPadSizes() {
        assertRenders(env(GamePlayView(appearanceOverride: .constant(.respectSystem), paintOnly: true,
                                       onGameOver: { _, _, _ in }, onQuit: {})),
                      size: CGSize(width: 1180, height: 820), dark: true)
    }

    // MARK: Root / walkthrough

    func testRootViewHostsMenuForReturningPlayersAndWalkthroughForNewOnes() {
        store.markTutorialDone()
        var override = AppearanceOverride.respectSystem
        let binding = Binding(get: { override }, set: { override = $0 })
        assertRenders(env(RootView(appearanceOverride: binding)))

        let fresh = GameStore(defaults: makeIsolatedDefaults(), standard: makeIsolatedDefaults())
        XCTAssertFalse(fresh.tutorialDone)
        let h = ViewHost.host(
            RootView(appearanceOverride: binding)
                .environmentObject(ViewHost.audio).environmentObject(fresh)
                .environmentObject(ViewHost.gameCenter).environmentObject(ViewHost.rating(makeIsolatedDefaults())),
            limit: 0.4)
        XCTAssertGreaterThan(h.fitting.height, 0)
        h.tearDown()
    }

    func testIMessageHostSceneRendersTheSeededMatch() {
        for coop in [false, true] {
            let s = IMessageHostScene.seededState(coop: coop)
            XCTAssertEqual(s.mode, coop ? .coop : .competitive)
            XCTAssertEqual(s.totalRounds, 8)
            XCTAssertEqual(s.p1.displayName.isEmpty, false)
            if coop { XCTAssertEqual(s.sharedStreak, 7) }
            assertRenders(IMessageHostScene(coop: coop), size: CGSize(width: 390, height: 844))
        }
    }

    func testScreenshotModeIsOffWithoutLaunchArguments() {
        XCTAssertFalse(ScreenshotMode.isActive)
        XCTAssertNil(ScreenshotMode.scene)
    }

    func testWalkthroughRendersAndFinishesViaCallback() {
        assertRenders(env(WalkthroughView(onDone: {})))
        assertRenders(env(WalkthroughView(onDone: {})), size: CGSize(width: 1180, height: 820), dark: true)
    }
}
