import XCTest
import SwiftUI
import TriAddCore
@testable import Tri_Add

/// `GamePlayView`'s pure logic: the submit pipeline (session → store → game
/// over commit) and the event → effects mapping.
@MainActor
final class GamePlayLogicTests: XCTestCase {

    private func makeStore() -> (GameStore, SpyReporter) {
        let store = GameStore(defaults: makeIsolatedDefaults(), standard: makeIsolatedDefaults())
        let spy = SpyReporter()
        store.reporter = spy
        return (store, spy)
    }

    private func wrongPair(_ r: Round) -> BubblePair {
        for (a, b) in [(0, 1), (0, 2), (1, 2)] where !r.isSolvedBy(a, b) { return BubblePair(a, b) }
        XCTFail("no wrong pair"); return BubblePair(0, 1)
    }

    func testCorrectPairIsRecordedAndDoesNotEndTheGame() throws {
        let (store, spy) = makeStore()
        let session = GameSession(seed: 42)
        session.start()
        let round = try XCTUnwrap(session.current)
        let out = try XCTUnwrap(GamePlayView.play(pair: round.solutionPair, in: session,
                                                  store: store, paintOnly: false))
        XCTAssertTrue(out.result.correct)
        XCTAssertFalse(out.gameEnded)
        XCTAssertNotNil(session.current, "the next round was presented")
        XCTAssertTrue(store.achievements.unlocked.contains(Achievements.firstMove))
        XCTAssertTrue(spy.achievements.contains(Achievements.firstMove), "unlocks are reported to Game Center")
        XCTAssertTrue(spy.scores.isEmpty, "no leaderboard post until the game ends")
        XCTAssertEqual(store.bestScore, 0, "best score is only committed at game over")
    }

    func testLosingEveryLifeCommitsGameOverToStoreAndLeaderboards() throws {
        let (store, spy) = makeStore()
        let session = GameSession(seed: 7)
        session.start()
        // Bank a couple of correct rounds first so the score/level are non-trivial.
        for _ in 0..<2 {
            let r = try XCTUnwrap(session.current)
            _ = GamePlayView.play(pair: r.solutionPair, in: session, store: store, paintOnly: false)
        }
        var ended = false
        for _ in 0..<40 where !ended {
            let r = try XCTUnwrap(session.current)
            let out = try XCTUnwrap(GamePlayView.play(pair: wrongPair(r), in: session,
                                                      store: store, paintOnly: false))
            XCTAssertFalse(out.result.correct)
            ended = out.gameEnded
        }
        XCTAssertTrue(ended, "misses eventually exhaust the lives")
        XCTAssertNil(session.current)
        XCTAssertEqual(store.bestScore, session.state.score.score)
        XCTAssertGreaterThan(store.bestScore, 0)
        XCTAssertEqual(store.bestLevel, session.state.level)
        XCTAssertTrue(store.didJustSetPersonalBest)
        let boards = spy.scores.map(\.1)
        XCTAssertTrue(boards.contains(Leaderboards.highScore))
        XCTAssertTrue(boards.contains(Leaderboards.maxDifficulty))
        XCTAssertFalse(boards.contains(Leaderboards.paintScore))
        XCTAssertNil(GamePlayView.play(pair: BubblePair(0, 1), in: session, store: store, paintOnly: false),
                     "no round is live after game over")
    }

    func testPaintOnlyGamesReportToThePaintLeaderboard() throws {
        let (store, spy) = makeStore()
        let session = GameSession(seed: 9, baseMode: .subtractive, inversionsEnabled: false)
        session.start()
        var ended = false
        for _ in 0..<40 where !ended {
            let r = try XCTUnwrap(session.current)
            ended = GamePlayView.play(pair: wrongPair(r), in: session, store: store, paintOnly: true)?.gameEnded ?? true
        }
        XCTAssertTrue(ended)
        let boards = spy.scores.map(\.1)
        XCTAssertTrue(boards.contains(Leaderboards.paintScore))
        XCTAssertFalse(boards.contains(Leaderboards.highScore), "paint has its own board")
    }

    // MARK: - Reaction mapping

    func testRoundPresentedLocksInputBriefly() throws {
        let r = GamePlayView.reaction(to: .roundPresented(try XCTUnwrap(freshRound())), livesLeft: 3)
        XCTAssertTrue(r.lockBriefly)
        XCTAssertNil(r.banner)
        XCTAssertNil(r.burst)
    }

    func testCorrectReactionsDifferByExactnessAndShowStreakOnlyFromThree() {
        let nice = GamePlayView.reaction(to: .correct(exact: false, streak: 1), livesLeft: 3)
        XCTAssertEqual(nice.banner?.kind, .success)
        XCTAssertNil(nice.banner?.subline)
        XCTAssertEqual(nice.burst?.kind, .confetti)

        let perfect = GamePlayView.reaction(to: .correct(exact: true, streak: 4), livesLeft: 3)
        XCTAssertEqual(perfect.banner?.kind, .perfect)
        XCTAssertNotNil(perfect.banner?.subline, "streak >= 3 is called out")
        XCTAssertEqual(perfect.burst?.kind, .spark)
        XCTAssertGreaterThan(perfect.burst?.count ?? 0, nice.burst?.count ?? .max, "perfect is a bigger burst")
        XCTAssertFalse(perfect.shake)
    }

    func testIncorrectShakesFlashesAndReportsLivesLeft() {
        let one = GamePlayView.reaction(to: .incorrect(livesRemaining: 1), livesLeft: 1)
        let two = GamePlayView.reaction(to: .incorrect(livesRemaining: 2), livesLeft: 2)
        XCTAssertEqual(one.banner?.kind, .failure)
        XCTAssertTrue(one.shake)
        XCTAssertTrue(one.redFlash)
        XCTAssertNotEqual(one.banner?.subline, two.banner?.subline, "singular vs plural lives line")
    }

    func testLifeGainedAndInversionReactions() {
        let life = GamePlayView.reaction(to: .lifeGained(reason: .streak5, total: 4), livesLeft: 4)
        XCTAssertEqual(life.banner?.kind, .lifeGained)
        XCTAssertEqual(life.banner?.subline, LifeGainReason.streak5.headline)
        XCTAssertEqual(life.burst?.kind, .circle)

        let flip = GamePlayView.reaction(to: .inversionBegan(to: .subtractive), livesLeft: 3)
        XCTAssertEqual(flip.banner?.kind, .inversion)
        XCTAssertTrue(flip.shake)
        XCTAssertFalse(flip.redFlash, "the flip never flashes the screen")
    }

    func testQuietEventsProduceNoEffects() {
        for e: FeedbackEvent in [.leveledUp(level: 2), .lifeLost(total: 2),
                                 .inversionEnded(to: .additive), .difficultyMilestone(d: 0.5),
                                 .gameOver(finalScore: 1, level: 1, maxD: 0.1)] {
            let r = GamePlayView.reaction(to: e, livesLeft: 2)
            XCTAssertNil(r.banner, "\(e)")
            XCTAssertNil(r.burst)
            XCTAssertFalse(r.shake || r.redFlash || r.lockBriefly)
        }
    }

    private func freshRound() -> Round? {
        let s = GameSession(seed: 3); s.start(); return s.current
    }
}
