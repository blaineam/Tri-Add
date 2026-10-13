import XCTest
import SwiftUI
import GameKit
import TriAddCore
@testable import Tri_Add

/// The shared turn-based surface (iMessage + Game Center), its pure
/// presentation rules, and the Game Center lobby / turn screens.
@MainActor
final class MultiplayerViewTests: XCTestCase {

    private func assertRenders<V: View>(_ view: V, _ what: String,
                                        size: CGSize = CGSize(width: 390, height: 844),
                                        file: StaticString = #filePath, line: UInt = #line) {
        let hosted = host(view, size: size)
        let fit = hosted.fittingSize(in: size)
        XCTAssertGreaterThan(fit.width, 0, "\(what) has no width", file: file, line: line)
        XCTAssertGreaterThan(fit.height, 0, "\(what) has no height", file: file, line: line)
    }

    private func game(_ s: MatchState, slot: PlayerSlot = .one, expanded: Bool = true,
                      commitTitle: String? = nil) -> MultiplayerGameView {
        MultiplayerGameView(initialState: s, localSlot: slot, isExpanded: expanded,
                            commitTitle: commitTitle, onCommit: { _ in })
    }

    // MARK: MatchPresentation

    func testDidLocalWin() {
        let p1 = MatchFixtures.finishedVersus(p1Score: 9, p2Score: 1)
        XCTAssertEqual(MatchPresentation.didLocalWin(p1, localSlot: .one), true)
        XCTAssertEqual(MatchPresentation.didLocalWin(p1, localSlot: .two), false)
        let p2 = MatchFixtures.finishedVersus(p1Score: 1, p2Score: 9)
        XCTAssertEqual(MatchPresentation.didLocalWin(p2, localSlot: .two), true)
        XCTAssertEqual(MatchPresentation.didLocalWin(p2, localSlot: .one), false)
        XCTAssertNil(MatchPresentation.didLocalWin(MatchFixtures.finishedVersus(p1Score: 5, p2Score: 5), localSlot: .one))
        XCTAssertNil(MatchPresentation.didLocalWin(MatchFixtures.match(p1Rounds: 1), localSlot: .one), "in progress")
    }

    func testHandoffTitleCoversEveryTurnResult() {
        let versus = MatchFixtures.match(p1Rounds: 1)
        typealias R = MatchPresentation.TurnResult
        XCTAssertEqual(MatchPresentation.handoffTitle(state: versus, last: nil), String(localized: "Your turn's in!"))
        XCTAssertEqual(MatchPresentation.handoffTitle(state: versus, last: R(correct: true, exact: true, points: 250)),
                       String(localized: "Perfect — +250!"))
        XCTAssertEqual(MatchPresentation.handoffTitle(state: versus, last: R(correct: true, exact: false, points: 120)),
                       String(localized: "Nice — +120!"))
        XCTAssertEqual(MatchPresentation.handoffTitle(state: versus, last: R(correct: false, exact: false, points: 0)),
                       String(localized: "Missed!"))
        let coop = MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 3, streak: 3)
        XCTAssertEqual(MatchPresentation.handoffTitle(state: coop, last: R(correct: true, exact: false, points: 90)),
                       String(localized: "Streak 3!"))
        XCTAssertEqual(MatchPresentation.handoffTitle(state: coop, last: R(correct: false, exact: false, points: 0)),
                       String(localized: "Streak broke"))
    }

    func testOutcomeTextIconAndTint() {
        let won = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Sam")
        XCTAssertEqual(MatchPresentation.outcomeText(state: won, localSlot: .one), String(localized: "You win! 🎉"))
        XCTAssertEqual(MatchPresentation.outcomeIcon(state: won, localSlot: .one), "trophy.fill")
        XCTAssertEqual(MatchPresentation.outcomeTint(state: won, localSlot: .one), .yellow)

        XCTAssertEqual(MatchPresentation.outcomeText(state: won, localSlot: .two), String(localized: "Ada wins"),
                       "the loser sees the WINNER'S display name")
        XCTAssertEqual(MatchPresentation.outcomeIcon(state: won, localSlot: .two), "flag.checkered")
        XCTAssertEqual(MatchPresentation.outcomeTint(state: won, localSlot: .two), .pink)

        let tie = MatchFixtures.finishedVersus(p1Score: 5, p2Score: 5)
        XCTAssertEqual(MatchPresentation.outcomeText(state: tie, localSlot: .one), String(localized: "Tie game"))
        XCTAssertEqual(MatchPresentation.outcomeIcon(state: tie, localSlot: .one), "equal.circle.fill")
        XCTAssertEqual(MatchPresentation.outcomeTint(state: tie, localSlot: .one), .gray)

        let coopWin = MatchFixtures.finishedCoopWin
        XCTAssertEqual(MatchPresentation.outcomeText(state: coopWin, localSlot: .one), String(localized: "Co-op win!\nStreak 4"))
        XCTAssertEqual(MatchPresentation.outcomeIcon(state: coopWin, localSlot: .one), "person.2.fill")
        XCTAssertEqual(MatchPresentation.outcomeTint(state: coopWin, localSlot: .one), .green)

        let coopLoss = MatchFixtures.finishedCoopLoss
        XCTAssertEqual(MatchPresentation.outcomeText(state: coopLoss, localSlot: .one), String(localized: "Streak broke at 2"))
        XCTAssertEqual(MatchPresentation.outcomeIcon(state: coopLoss, localSlot: .one), "heart.slash.fill")
        XCTAssertEqual(MatchPresentation.outcomeTint(state: coopLoss, localSlot: .one), .red)

        let coopMid = MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 1, streak: 1)
        XCTAssertEqual(MatchPresentation.outcomeText(state: coopMid, localSlot: .one), String(localized: "Streak 1"))
    }

    func testTurnFeedbackForHitsAndMisses() {
        let perfect = MatchPresentation.feedback(correct: true, exact: true, points: 250, isCoop: false)
        XCTAssertEqual(perfect.title, String(localized: "Perfect!"))
        XCTAssertEqual(perfect.subtitle, "+250")
        XCTAssertEqual(perfect.tint, .yellow)
        XCTAssertEqual(perfect.burstColors, [.yellow, .orange, .white, .pink])

        let nice = MatchPresentation.feedback(correct: true, exact: false, points: 90, isCoop: true)
        XCTAssertEqual(nice.title, String(localized: "Nice!"))
        XCTAssertEqual(nice.subtitle, "+90")
        XCTAssertEqual(nice.tint, .green)
        XCTAssertEqual(nice.burstColors, [.green, .mint, .cyan, .blue])

        let missVersus = MatchPresentation.feedback(correct: false, exact: false, points: 0, isCoop: false)
        XCTAssertEqual(missVersus.title, String(localized: "Missed"))
        XCTAssertNil(missVersus.subtitle)
        XCTAssertEqual(missVersus.tint, .red)
        XCTAssertNil(missVersus.burstColors, "a miss shakes instead of bursting")

        let missCoop = MatchPresentation.feedback(correct: false, exact: false, points: 0, isCoop: true)
        XCTAssertEqual(missCoop.subtitle, String(localized: "Streak broke"))

        // An inexact flag on a wrong answer can never read as a hit.
        XCTAssertEqual(MatchPresentation.feedback(correct: false, exact: true, points: 5, isCoop: false).title,
                       String(localized: "Missed"))
    }

    // MARK: MultiplayerGameView states

    func testCompactCardRendersEveryStatus() {
        assertRenders(game(MatchFixtures.match(), expanded: false), "compact fresh")
        assertRenders(game(MatchFixtures.match(p1Rounds: 0, p2Rounds: 1, p2Score: 300, currentTurn: .one), expanded: false),
                      "compact beat-the-score")
        assertRenders(game(MatchFixtures.finishedVersus(p1Score: 9, p2Score: 1), expanded: false), "compact complete")
        assertRenders(game(MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 1, streak: 1), expanded: false),
                      "compact coop")
    }

    func testPlayingBoardRendersVersusAndCoop() {
        assertRenders(game(MatchFixtures.match(rounds: 8, p1Rounds: 1, p2Rounds: 2, p1Score: 200, p2Score: 450)),
                      "versus board")
        assertRenders(game(MatchFixtures.match(rounds: 8, p1Rounds: 0, p2Rounds: 0)), "first turn board")
        assertRenders(game(MatchFixtures.match(mode: .coop, rounds: 8, p1Rounds: 2, p2Rounds: 1, streak: 3), slot: .two),
                      "coop board")
    }

    func testHandoffCardWhenTheLocalPlayerHasNothingLeftToPlay() {
        // P1 has played every round but P2 hasn't — the match goes on.
        let waitingOnThem = MatchFixtures.match(rounds: 3, p1Rounds: 3, p2Rounds: 1, p1Score: 600, p2Score: 200)
        XCTAssertFalse(MatchEngine.isComplete(waitingOnThem))
        XCTAssertGreaterThanOrEqual(MatchTurnScoring.currentIndex(in: waitingOnThem, localSlot: .one),
                                    waitingOnThem.totalRounds, "nothing left → hand-off, not the board")
        assertRenders(game(waitingOnThem, commitTitle: "End Turn"), "hand-off versus")
    }

    func testOutcomeSummaryRendersEveryResult() {
        let outcomes: [(MatchState, PlayerSlot, String)] = [
            (MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400), .one, "win"),
            (MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400), .two, "loss"),
            (MatchFixtures.finishedVersus(p1Score: 5, p2Score: 5), .one, "tie"),
            (MatchFixtures.finishedCoopWin, .one, "coop win"),
            (MatchFixtures.finishedCoopLoss, .one, "coop loss"),
        ]
        for (state, slot, name) in outcomes {
            assertRenders(game(state, slot: slot), "summary \(name)")
            assertRenders(game(state, slot: slot, commitTitle: "Finish Match"), "summary \(name) custom CTA")
        }
    }

    func testReducedMotionVariantRenders() {
        assertRenders(game(MatchFixtures.match(rounds: 8, p1Rounds: 1, p2Rounds: 1))
            .environment(\._accessibilityReduceMotion, true), "reduced motion board")
    }

    // MARK: InMessageAudio

    func testInMessageAudioPrewarmsEveryEffectAndPlaysThemSafely() async {
        let audio = InMessageAudio()
        XCTAssertEqual(audio.cachedFrameCounts, [0, 0, 0, 0, 0, 0], "nothing is cached until the prewarm lands")
        let warmed = expectation(description: "SFX cache filled")
        audio.onPrewarmed = { warmed.fulfill() }
        await fulfillment(of: [warmed], timeout: 30)

        XCTAssertTrue(audio.cachedFrameCounts.allSatisfy { $0 > 0 }, "\(audio.cachedFrameCounts)")
        // Perfect is a richer cue than a plain correct answer.
        XCTAssertGreaterThan(audio.cachedFrameCounts[2], 0)

        audio.playColorJoin()
        audio.playCorrect(exact: false)
        audio.playCorrect(exact: true)
        audio.playIncorrect()
        audio.playLifeGained()
        audio.playMenuTap()
        for _ in 0..<6 { audio.playMenuTap() }   // wraps the 4-player pool
    }

    func testPlayingBeforeThePrewarmLandsIsASilentNoOp() {
        let audio = InMessageAudio()
        audio.playColorJoin()
        audio.playCorrect(exact: true)
        XCTAssertEqual(audio.cachedFrameCounts.reduce(0, +), 0)
    }

    // MARK: Game Center lobby + turn screens

    private func environment(authenticated: Bool) -> (GameCenterManager, GameStore, AudioManager) {
        let gc = GameCenterManager()
        gc.isAuthenticated = authenticated
        gc.localIDProvider = { "G:100" }
        gc.localDisplayNameProvider = { "Ada" }
        return (gc, GameStore(defaults: makeIsolatedDefaults(), standard: makeIsolatedDefaults()), AudioManager())
    }

    func testLobbyRendersSignedInAndSignedOut() {
        for authed in [true, false] {
            let (gc, store, audio) = environment(authenticated: authed)
            assertRenders(TurnBasedLobbyView().environmentObject(gc).environmentObject(store).environmentObject(audio),
                          "lobby authed=\(authed)")
        }
    }

    func testLobbyShowsAnErrorBanner() {
        let (gc, store, audio) = environment(authenticated: true)
        assertRenders(TurnBasedLobbyView(initialError: "Couldn't find a match")
            .environmentObject(gc).environmentObject(store).environmentObject(audio), "lobby with error")
    }

    func testRematchPromptRenders() {
        let (gc, store, audio) = environment(authenticated: true)
        let done = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        let active = ActiveMatch(id: "m", gkMatch: FakeGKMatch(), state: done)
        assertRenders(TurnGameView(active: active, showRematch: true)
            .environmentObject(gc).environmentObject(store).environmentObject(audio), "rematch prompt")
    }

    func testTurnGameViewRendersMidTurnAndFinished() {
        let (gc, store, audio) = environment(authenticated: true)
        for state in [MatchFixtures.match(rounds: 5, p1Rounds: 1, p2Rounds: 1, p1Name: "Ada", p2Name: "Brendan"),
                      MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")] {
            let active = ActiveMatch(id: "m", gkMatch: FakeGKMatch(), state: state)
            assertRenders(TurnGameView(active: active).environmentObject(gc).environmentObject(store)
                .environmentObject(audio), "turn game complete=\(MatchEngine.isComplete(state))")
        }
    }

    func testCommitTitleReflectsWhetherTheMatchIsFinished() {
        XCTAssertEqual(TurnGameView.commitTitle(for: MatchFixtures.match(p1Rounds: 1)), String(localized: "End Turn"))
        XCTAssertEqual(TurnGameView.commitTitle(for: MatchFixtures.finishedCoopWin), String(localized: "Finish Match"))
    }

    // MARK: TurnGameView.submit

    private func submit(_ state: MatchState, failing: Bool = false,
                        slot: PlayerSlot = .one) async -> (TurnGameView.CommitResult, FakeGKMatch, FakeReporter) {
        let (gc, store, _) = environment(authenticated: true)
        let reporter = FakeReporter()
        store.reporter = reporter
        let gk = FakeGKMatch()
        gk.fakeParticipants = [FakeGKParticipant(player: FakeGKPlayer(id: "G:100", name: "Ada")),
                               FakeGKParticipant(player: FakeGKPlayer(id: "G:200", name: "Brendan"))]
        if failing { gk.failure = FakeGCError() }
        let result = await TurnGameView.submit(state, match: gk, localSlot: slot, gameCenter: gc, store: store)
        return (result, gk, reporter)
    }

    func testSubmitMidMatchReportsTurnSentAndRecordsNothing() async {
        let (result, gk, reporter) = await submit(MatchFixtures.match(p1Rounds: 1, p1Name: "Ada", p2Name: "Brendan"))
        XCTAssertEqual(result, .turnSent)
        XCTAssertEqual(gk.endTurnCalls.count, 1)
        XCTAssertTrue(reporter.scores.isEmpty)
    }

    func testSubmitFinalTurnRecordsAWinOnTheLeaderboard() async {
        let won = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        let (result, gk, reporter) = await submit(won)
        XCTAssertEqual(result, .matchFinished)
        XCTAssertEqual(gk.endedMatches.count, 1)
        XCTAssertEqual(reporter.scores.map(\.leaderboard), [Leaderboards.multiplayerWins])
    }

    func testSubmitFinalTurnForTheLoserRecordsNoWin() async {
        let lost = MatchFixtures.finishedVersus(p1Score: 100, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        let (result, _, reporter) = await submit(lost, slot: .one)
        XCTAssertEqual(result, .matchFinished)
        XCTAssertTrue(reporter.scores.isEmpty)
    }

    func testSubmitCoopFinishReportsTheSharedStreak() async {
        let (result, _, reporter) = await submit(MatchFixtures.finishedCoopWin)
        XCTAssertEqual(result, .matchFinished)
        XCTAssertEqual(reporter.scores.map(\.leaderboard), [Leaderboards.coopBestStreak])
        XCTAssertEqual(reporter.scores.first?.score, 4)
    }

    func testSubmitFailureSurfacesTheErrorAndRecordsNothing() async {
        let won = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        let (result, _, reporter) = await submit(won, failing: true)
        XCTAssertEqual(result, .failed(String(localized: "Couldn't send turn: network down")))
        XCTAssertTrue(reporter.scores.isEmpty, "a failed submit must not count the win")
    }

    // MARK: Small types

    func testUncheckedBoxCarriesTheValue() {
        XCTAssertEqual(UncheckedBox(42).value, 42)
    }
}
