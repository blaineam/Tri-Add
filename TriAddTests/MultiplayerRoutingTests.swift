import XCTest
import GameKit
import TriAddCore
@testable import Tri_Add

private func makeMatch(_ mode: MatchMode = .competitive, rounds: Int = 3,
                       p1Name: String = "You", p2Name: String = "Friend",
                       originator: String? = "ME") -> MatchState {
    MatchState(mode: mode, seed: 7, totalRounds: rounds,
               p1: PlayerProgress(slot: .one, displayName: p1Name),
               p2: PlayerProgress(slot: .two, displayName: p2Name),
               iMessageOriginatorId: originator)
}

private func apply(_ m: MatchState, _ slot: PlayerSlot, correct: Bool = true, pts: Int = 100) -> MatchState {
    MatchEngine.apply(RoundResultLite(roundIndex: m.progress(for: slot).roundsCompleted, correct: correct,
                                      exact: false, scoreAwarded: correct ? pts : 0),
                      by: slot, to: m)
}

/// Game Center turn-based glue: slot assignment and participant outcomes.
final class GameCenterHelpersTests: XCTestCase {

    func testLexicalSlotAssignmentIsSymmetric() {
        for (x, y) in [("G:100", "G:200"), ("A:zz", "A:a"), ("T:1", "T:10")] {
            let xIsP1 = GameCenterManager.isPlayerOneLocal(localID: x, opponentID: y)
            let yIsP1 = GameCenterManager.isPlayerOneLocal(localID: y, opponentID: x)
            XCTAssertNotEqual(xIsP1, yIsP1, "exactly one device takes player 1 (\(x) vs \(y))")
        }
        XCTAssertTrue(GameCenterManager.isPlayerOneLocal(localID: "G:100", opponentID: "G:200"))
    }

    func testParticipantOutcomeMapping() {
        typealias GC = GameCenterManager
        // player1Won
        XCTAssertEqual(GC.participantOutcome(for: .player1Won, isLocalParticipant: true, localSlot: .one), .won)
        XCTAssertEqual(GC.participantOutcome(for: .player1Won, isLocalParticipant: false, localSlot: .one), .lost)
        XCTAssertEqual(GC.participantOutcome(for: .player1Won, isLocalParticipant: true, localSlot: .two), .lost)
        XCTAssertEqual(GC.participantOutcome(for: .player1Won, isLocalParticipant: false, localSlot: .two), .won)
        // player2Won
        XCTAssertEqual(GC.participantOutcome(for: .player2Won, isLocalParticipant: true, localSlot: .two), .won)
        XCTAssertEqual(GC.participantOutcome(for: .player2Won, isLocalParticipant: false, localSlot: .two), .lost)
        XCTAssertEqual(GC.participantOutcome(for: .player2Won, isLocalParticipant: true, localSlot: .one), .lost)
        XCTAssertEqual(GC.participantOutcome(for: .player2Won, isLocalParticipant: false, localSlot: .one), .won)
        // shared / unfinished
        for o in [MatchOutcome.tied, .coopSucceeded, .coopFailed] {
            for local in [true, false] {
                XCTAssertEqual(GC.participantOutcome(for: o, isLocalParticipant: local, localSlot: .one), .tied)
            }
        }
        XCTAssertEqual(GC.participantOutcome(for: .inProgress, isLocalParticipant: true, localSlot: .one), .none)
    }

    func testLocalSlotByDisplayName() {
        let m = makeMatch(p1Name: "Ada", p2Name: "Brendan")
        XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: "Ada"), .one)
        XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: "Brendan"), .two)
    }

    /// With both gamePlayerIDs known the slot follows the seed-time id rule, so an
    /// opponent choosing an identical display name can't invert the local slot.
    func testLocalSlotUsesPlayerIDsWhenKnown() {
        let m = makeMatch(p1Name: "Alex", p2Name: "Alex")
        XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: "Alex",
                                                   localID: "G:900", participantIDs: ["G:100", "G:900"]), .two)
        XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: "Alex",
                                                   localID: "G:100", participantIDs: ["G:100", "G:900"]), .one)
    }

    /// Decoded names are truncated to 40 characters; a longer local name must still match.
    func testLocalSlotMatchesTruncatedName() {
        let long = String(repeating: "n", count: 60)
        let m = makeMatch(p1Name: "Other", p2Name: String(long.prefix(PlayerProgress.maxNameLength)))
        XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: long), .two)
    }

    /// KNOWN BUG (documented, not fixed here): `GameCenterManager.localSlot(in:)`
    /// resolves the local slot by DISPLAY NAME, while slots are actually
    /// assigned by gamePlayerID (`isPlayerOneLocal`). When both players share a
    /// display name — or the player renamed themselves since the match was
    /// seeded — the player-2 device resolves as player 1, so its board, HUD and
    /// end-of-match won/lost outcomes are inverted. A proper fix needs the
    /// participants' gamePlayerIDs threaded into slot resolution (a GameKit
    /// change that can't be verified without live Game Center sessions).
    func testLocalSlotWithDuplicateDisplayNamesFollowsSlotAssignment() {
        let localID = "G:900", opponentID = "G:100"   // local sorts second → player 2
        let expected: PlayerSlot = GameCenterManager.isPlayerOneLocal(localID: localID, opponentID: opponentID)
            ? .one : .two
        XCTAssertEqual(expected, .two)
        let m = makeMatch(p1Name: "Alex", p2Name: "Alex")
        XCTExpectFailure("localSlot(in:) matches by display name; identical names resolve player 2 as player 1") {
            XCTAssertEqual(GameCenterManager.localSlot(in: m, localDisplayName: "Alex"), expected)
        }
        // Renamed player: no name matches → silently falls back to player 1.
        let renamed = makeMatch(p1Name: "Ada", p2Name: "OldName")
        XCTExpectFailure("a renamed player-2 falls back to slot .one") {
            XCTAssertEqual(GameCenterManager.localSlot(in: renamed, localDisplayName: "NewName"), expected)
        }
    }
}

/// The iMessage extension's pure routing decisions (IMessageTurnRouter).
final class IMessageTurnRouterTests: XCTestCase {
    typealias R = IMessageTurnRouter

    func testPendingTurnRouting() {
        let base = makeMatch()
        let pending = apply(base, .one)                     // composed turn (progress 1)
        XCTAssertEqual(R.pendingAction(pending: nil, bubble: base), .none)
        XCTAssertEqual(R.pendingAction(pending: pending, bubble: nil), .offerResend,
                       "no bubble selected: offer to re-send, never to replay")
        XCTAssertEqual(R.pendingAction(pending: pending, bubble: base), .offerResend,
                       "the selected bubble is older than our pending turn")
        XCTAssertEqual(R.pendingAction(pending: pending, bubble: pending), .clearAndContinue,
                       "the bubble now reflects the pending turn — it was delivered")
        XCTAssertEqual(R.pendingAction(pending: pending, bubble: apply(pending, .two)), .clearAndContinue)
        XCTAssertEqual(R.pendingAction(pending: pending, bubble: makeMatch()), .keepAndContinue,
                       "a different match in the bubble leaves the pending turn alone")
    }

    func testScreenSelection() {
        XCTAssertEqual(R.screen(for: nil, localSlot: .one, didJustSendTurn: false, isRematchRequester: false),
                       .newMatch)
        let fresh = makeMatch(rounds: 2)
        XCTAssertEqual(R.screen(for: fresh, localSlot: .one, didJustSendTurn: false, isRematchRequester: false),
                       .playTurn)
        XCTAssertEqual(R.screen(for: fresh, localSlot: .two, didJustSendTurn: false, isRematchRequester: false),
                       .waiting, "can't play the opponent's turn")
        XCTAssertEqual(R.screen(for: fresh, localSlot: .one, didJustSendTurn: true, isRematchRequester: false),
                       .waiting, "just sent: the lagging bubble must not re-offer the turn")

        var done = fresh
        for _ in 0..<2 { done = apply(apply(done, .one), .two) }
        XCTAssertEqual(R.screen(for: done, localSlot: .one, didJustSendTurn: false, isRematchRequester: false),
                       .matchOver)

        var invite = makeMatch(); invite.rematchInvite = true
        XCTAssertEqual(R.screen(for: invite, localSlot: .two, didJustSendTurn: false, isRematchRequester: false),
                       .rematchInvite(canRespond: true))
        XCTAssertEqual(R.screen(for: invite, localSlot: .one, didJustSendTurn: false, isRematchRequester: true),
                       .rematchInvite(canRespond: false), "the requester just waits")

        var declined = done; declined.rematchDeclined = true
        XCTAssertEqual(R.screen(for: declined, localSlot: .one, didJustSendTurn: false, isRematchRequester: false),
                       .rematchDeclined, "decline wins over match-over")
    }

    func testSenderSlotFromOriginator() {
        XCTAssertEqual(R.slot(of: "ME", originatorID: "ME"), .one)
        XCTAssertEqual(R.slot(of: "THEM", originatorID: "ME"), .two)
        XCTAssertEqual(R.slot(of: "ME", originatorID: nil), .two)
    }

    func testCaptionsForEveryOutcomeAndSender() {
        var m = makeMatch(rounds: 1)
        m = apply(m, .one, pts: 150)
        XCTAssertEqual(R.caption(for: m, senderSlot: .one), .beatMyScore(150))
        XCTAssertEqual(R.subcaption(for: m, senderSlot: .one), .scoreToBeat(150), "opponent hasn't played")
        m = apply(m, .two, pts: 90)
        XCTAssertEqual(m.outcome, .player1Won)
        XCTAssertEqual(R.caption(for: m, senderSlot: .one), .senderWon)
        XCTAssertEqual(R.caption(for: m, senderSlot: .two), .recipientWon)
        XCTAssertEqual(R.subcaption(for: m, senderSlot: .two), .scoreToBeatVersus(mine: 90, theirs: 150))

        var p2 = apply(apply(makeMatch(rounds: 1), .one, pts: 10), .two, pts: 99)
        XCTAssertEqual(R.caption(for: p2, senderSlot: .two), .senderWon)
        XCTAssertEqual(R.caption(for: p2, senderSlot: .one), .recipientWon)
        p2 = apply(apply(makeMatch(rounds: 1), .one, pts: 50), .two, pts: 50)
        XCTAssertEqual(R.caption(for: p2, senderSlot: .one), .tied)

        var coop = apply(makeMatch(.coop, rounds: 4), .one, pts: 40)
        XCTAssertEqual(R.caption(for: coop, senderSlot: .one), .coopYourMove(streak: 1))
        coop = apply(coop, .two, pts: 60)
        XCTAssertEqual(R.subcaption(for: coop, senderSlot: .two), .together(100))
        let failed = apply(coop, .one, correct: false)
        XCTAssertEqual(R.caption(for: failed, senderSlot: .one), .coopFailed(streak: 2))
        let won = apply(apply(coop, .one), .two)
        XCTAssertEqual(R.caption(for: won, senderSlot: .two), .coopSucceeded(streak: 4))
    }
}

/// One multiplayer turn (MatchTurnScoring — the logic behind MultiplayerGameView).
final class MatchTurnScoringTests: XCTestCase {

    private func wrongPair(_ r: Round) -> (Int, Int) {
        [(0, 1), (0, 2), (1, 2)].first { !r.isSolvedBy($0.0, $0.1) }!
    }

    func testCorrectTurnScoresWithTheSoloModelAndHandsOff() {
        let m = makeMatch(rounds: 5)
        let idx = MatchTurnScoring.currentIndex(in: m, localSlot: .one)
        XCTAssertEqual(idx, 0)
        let round = MatchEngine.round(for: m, index: idx)
        let p = round.solutionPair
        let turn = MatchTurnScoring.takeTurn(pair: p.a, p.b, round: round, streak: 0, localSlot: .one, state: m)
        XCTAssertTrue(turn.result.correct)
        XCTAssertEqual(turn.streak, 1)
        var expected = ScoreModel()
        let exact = MixEngine.isExact(round.bubbles[p.a].color, round.bubbles[p.b].color,
                                      target: round.target, mode: round.mode)
        XCTAssertEqual(turn.result.exact, exact)
        XCTAssertEqual(turn.result.scoreAwarded, expected.award(exact: exact, d: round.d, streak: 1))
        XCTAssertEqual(turn.result.roundIndex, 0)
        XCTAssertEqual(turn.state.p1.score, turn.result.scoreAwarded)
        XCTAssertEqual(turn.state.p1.roundsCompleted, 1)
        XCTAssertEqual(turn.state.currentTurn, .two)
        XCTAssertEqual(turn.state.resultsP1, [turn.result])
    }

    func testWrongTurnScoresZeroAndResetsStreak() {
        let m = makeMatch(rounds: 5)
        let round = MatchEngine.round(for: m, index: 0)
        let (i, j) = wrongPair(round)
        let turn = MatchTurnScoring.takeTurn(pair: i, j, round: round, streak: 4, localSlot: .one, state: m)
        XCTAssertFalse(turn.result.correct)
        XCTAssertFalse(turn.result.exact)
        XCTAssertEqual(turn.result.scoreAwarded, 0)
        XCTAssertEqual(turn.streak, 0)
        XCTAssertEqual(turn.state.p1.correctCount, 0)
        XCTAssertEqual(turn.state.p1.roundsCompleted, 1)
    }

    func testRoundIndexIsSharedInCoopAndPerPlayerInVersus() {
        var versus = makeMatch(rounds: 5)
        versus = apply(apply(apply(versus, .one), .two), .one)
        XCTAssertEqual(MatchTurnScoring.currentIndex(in: versus, localSlot: .two), 1)
        XCTAssertEqual(MatchTurnScoring.currentIndex(in: versus, localSlot: .one), 2)

        var coop = makeMatch(.coop, rounds: 5)
        coop = apply(apply(apply(coop, .one), .two), .one)
        XCTAssertEqual(MatchTurnScoring.currentIndex(in: coop, localSlot: .two), 3)

        // Both versus players face the SAME puzzle at the same index (fairness).
        let p2Round = MatchEngine.round(for: versus, index: MatchTurnScoring.currentIndex(in: versus, localSlot: .two))
        XCTAssertEqual(p2Round, MatchEngine.round(for: makeMatch(rounds: 5), index: 1))
        let turn = MatchTurnScoring.takeTurn(pair: p2Round.solutionPair.a, p2Round.solutionPair.b,
                                             round: p2Round, streak: 0, localSlot: .two, state: versus)
        XCTAssertEqual(turn.result.roundIndex, 1)
        XCTAssertEqual(turn.state.resultsP2.last?.roundIndex, 1)
    }
}
