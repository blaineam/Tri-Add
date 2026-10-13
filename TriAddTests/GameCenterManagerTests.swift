import XCTest
import GameKit
import TriAddCore
@testable import Tri_Add

/// `GameCenterManager` against fake GameKit objects: match load / seeding, the
/// turn-submit paths, the identity seams and the turn-event listener. No real
/// Game Center session is touched.
@MainActor
final class GameCenterManagerTests: XCTestCase {

    private let me = FakeGKPlayer(id: "G:100", name: "Ada")
    private let them = FakeGKPlayer(id: "G:200", name: "Brendan")

    private func manager(localID: String = "G:100", name: String = "Ada") -> GameCenterManager {
        let gc = GameCenterManager()
        gc.localIDProvider = { localID }
        gc.localDisplayNameProvider = { name }
        return gc
    }

    private func twoPlayerMatch(opponent: GKPlayer? = nil) -> FakeGKMatch {
        let m = FakeGKMatch()
        m.fakeParticipants = [FakeGKParticipant(player: me), FakeGKParticipant(player: opponent ?? them)]
        return m
    }

    // MARK: Identity seams

    func testDefaultStateIsSignedOut() {
        let gc = GameCenterManager()
        XCTAssertFalse(gc.isAuthenticated)
        XCTAssertEqual(gc.localDisplayName, "")
        XCTAssertNil(gc.lastError)
    }

    func testIdentityComesFromTheInjectedProviders() {
        let gc = manager(localID: "G:42", name: "Zed")
        XCTAssertEqual(gc.localID, "G:42")
        let state = MatchFixtures.match(p1Name: "Zed", p2Name: "Ada")
        XCTAssertEqual(gc.localSlot(in: state), .one)
        XCTAssertEqual(manager(name: "Ada").localSlot(in: state), .two)
        XCTAssertEqual(manager(name: "Nobody").localSlot(in: state), .one, "unknown names fall back to player one")
    }

    func testFirstKeyWindowIsOptionalAndSafeToQuery() {
        _ = UIApplication.shared.firstKeyWindow   // must not crash without a key window
    }

    func testSignedOutReportingAndMatchmakingAreGuarded() async {
        let gc = manager()
        gc.report(achievements: ["a"])
        gc.report(score: 5, leaderboard: "lb")
        XCTAssertNil(gc.lastError)

        do {
            _ = try await gc.findMatch(mode: .coop, totalRounds: 5)
            XCTFail("matchmaking must require sign-in")
        } catch let error as GameCenterManager.GCError {
            XCTAssertEqual(error.errorDescription, String(localized: "Sign into Game Center to play online."))
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    // MARK: resolveMatch

    func testResolveMatchDecodesExistingMatchDataWithoutSaving() async throws {
        let existing = MatchFixtures.match(p1Rounds: 2, p2Rounds: 1, p1Score: 300, p2Score: 120)
        let gk = twoPlayerMatch()
        gk.fakeData = try JSONEncoder().encode(existing)
        let state = try await manager().resolveMatch(gk, mode: .coop, totalRounds: 20)
        XCTAssertEqual(state, existing, "an in-progress match is resumed, not reseeded")
        XCTAssertTrue(gk.savedTurns.isEmpty)
    }

    func testResolveMatchSeedsFreshStateAndSavesIt() async throws {
        let gk = twoPlayerMatch()
        let state = try await manager().resolveMatch(gk, mode: .coop, totalRounds: 8)
        XCTAssertEqual(state.mode, .coop)
        XCTAssertEqual(state.totalRounds, 8)
        XCTAssertNil(state.iMessageOriginatorId)
        XCTAssertEqual(state.p1.displayName, "Ada", "G:100 sorts first, so the local player is player 1")
        XCTAssertEqual(state.p2.displayName, "Brendan")

        let saved = try XCTUnwrap(gk.savedTurns.first)
        XCTAssertEqual(try JSONDecoder().decode(MatchState.self, from: saved), state)
    }

    func testResolveMatchSlotsAreMirroredOnTheOtherDevice() async throws {
        // Brendan's device sees Ada as the opponent: both must agree on who is P1.
        let gk = FakeGKMatch()
        gk.fakeParticipants = [FakeGKParticipant(player: me), FakeGKParticipant(player: them)]
        let state = try await manager(localID: "G:200", name: "Brendan")
            .resolveMatch(gk, mode: .competitive, totalRounds: 5)
        XCTAssertEqual(state.p1.displayName, "Ada")
        XCTAssertEqual(state.p2.displayName, "Brendan")
    }

    func testResolveMatchIgnoresCorruptMatchDataAndReseeds() async throws {
        let gk = twoPlayerMatch()
        gk.fakeData = Data("not json".utf8)
        let state = try await manager().resolveMatch(gk, mode: .competitive, totalRounds: 5)
        XCTAssertEqual(state.p1.roundsCompleted, 0)
        XCTAssertEqual(gk.savedTurns.count, 1)

        let empty = twoPlayerMatch()
        empty.fakeData = Data()
        _ = try await manager().resolveMatch(empty, mode: .competitive, totalRounds: 5)
        XCTAssertEqual(empty.savedTurns.count, 1, "empty matchData means a brand-new match")
    }

    func testResolveMatchNamesAnAnonymousOpponent() async throws {
        let gk = twoPlayerMatch(opponent: FakeGKPlayer(id: "G:200", name: ""))
        let state = try await manager().resolveMatch(gk, mode: .competitive, totalRounds: 5)
        XCTAssertEqual(state.p2.displayName, String(localized: "Opponent"))
    }

    func testResolveMatchWithoutAResolvedOpponentThrows() async {
        let gk = FakeGKMatch()
        gk.fakeParticipants = [FakeGKParticipant(player: me), FakeGKParticipant(player: nil)]
        do {
            _ = try await manager().resolveMatch(gk, mode: .competitive, totalRounds: 5)
            XCTFail("an auto-match slot with no player yet cannot be seeded")
        } catch {
            XCTAssertTrue(error is GameCenterManager.GCError)
        }
        XCTAssertTrue(gk.savedTurns.isEmpty)
    }

    func testResolveMatchPropagatesSaveFailure() async {
        let gk = twoPlayerMatch()
        gk.failure = FakeGCError()
        do {
            _ = try await manager().resolveMatch(gk, mode: .competitive, totalRounds: 5)
            XCTFail("expected the save error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "network down")
        }
    }

    // MARK: endTurn

    func testEndTurnMidMatchHandsTheTurnToTheOpponentWithAOneWeekTimeout() async throws {
        let gk = twoPlayerMatch()
        let state = MatchFixtures.match(p1Rounds: 1, p2Rounds: 0, p1Score: 100)
        try await manager().endTurn(gk, state: state)

        let call = try XCTUnwrap(gk.endTurnCalls.first)
        XCTAssertEqual(call.next.count, 1)
        XCTAssertEqual(call.next.first?.player?.gamePlayerID, "G:200", "next up is NOT the local player")
        XCTAssertEqual(call.timeout, 7 * 24 * 60 * 60)
        XCTAssertEqual(try JSONDecoder().decode(MatchState.self, from: call.data), state)
        XCTAssertTrue(gk.endedMatches.isEmpty)
    }

    func testEndTurnOnTheFinalRoundEndsTheMatchWithOutcomes() async throws {
        let gk = twoPlayerMatch()
        // Ada (P1, local) wins 900-400.
        let finished = MatchFixtures.finishedVersus(p1Score: 900, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        try await manager().endTurn(gk, state: finished)

        XCTAssertEqual(gk.endedMatches.count, 1)
        XCTAssertTrue(gk.endTurnCalls.isEmpty)
        XCTAssertEqual(gk.outcomesAtEnd, [.won, .lost], "local participant first, then the opponent")
    }

    func testEndTurnOutcomesFlipWhenTheOpponentWins() async throws {
        let gk = twoPlayerMatch()
        let finished = MatchFixtures.finishedVersus(p1Score: 100, p2Score: 400, p1Name: "Ada", p2Name: "Brendan")
        try await manager().endTurn(gk, state: finished)
        XCTAssertEqual(gk.outcomesAtEnd, [.lost, .won])
    }

    func testEndTurnCoopFinishTiesEveryone() async throws {
        let gk = twoPlayerMatch()
        try await manager().endTurn(gk, state: MatchFixtures.finishedCoopWin)
        XCTAssertEqual(gk.outcomesAtEnd, [.tied, .tied])
    }

    func testEndTurnPropagatesFailures() async {
        let gk = twoPlayerMatch()
        gk.failure = FakeGCError()
        do {
            try await manager().endTurn(gk, state: MatchFixtures.match(p1Rounds: 1))
            XCTFail("expected the network error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "network down")
        }
    }

    // MARK: rematch

    func testRematchResolvesTheNewMatch() async throws {
        let old = twoPlayerMatch()
        let new = twoPlayerMatch()
        new.fakeID = "match-2"
        old.rematchResult = new
        let active = try await manager().rematch(old, mode: .competitive, totalRounds: 10)
        XCTAssertEqual(active?.id, "match-2")
        XCTAssertEqual(active?.state.totalRounds, 10)
        XCTAssertEqual(new.savedTurns.count, 1, "the new match is seeded and saved")
    }

    func testRematchFailureThrows() async {
        let old = twoPlayerMatch()
        old.failure = FakeGCError()
        do {
            _ = try await manager().rematch(old, mode: .competitive, totalRounds: 10)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "network down")
        }
    }

    // MARK: Turn listener

    func testListenerForwardsTurnAndEndEventsToTheManager() async {
        let gc = manager()
        var events: [String] = []
        let turn = expectation(description: "turn"), ended = expectation(description: "ended"),
            removed = expectation(description: "removed")
        gc.onTurnEvent = { event in
            switch event {
            case .turnEnded: events.append("turn"); turn.fulfill()
            case .matchEnded: events.append("ended"); ended.fulfill()
            case .matchRemoved: events.append("removed"); removed.fulfill()
            }
        }
        let listener = TurnListener(owner: gc)
        let match = twoPlayerMatch()
        listener.player(me, receivedTurnEventFor: match, didBecomeActive: true)
        await fulfillment(of: [turn], timeout: 5)
        listener.player(me, matchEnded: match)
        await fulfillment(of: [ended], timeout: 5)
        listener.player(me, wantsToQuitMatch: match)
        await fulfillment(of: [removed], timeout: 5)
        XCTAssertEqual(events, ["turn", "ended", "removed"])
    }

    func testListenerWithoutOwnerIsSilent() async {
        let gc = manager()
        let listener = TurnListener(owner: gc)
        listener.owner = nil
        gc.onTurnEvent = { _ in XCTFail("an orphaned listener must not call back") }
        listener.player(me, wantsToQuitMatch: twoPlayerMatch())
        await Task.yield()
    }
}
