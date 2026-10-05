import XCTest
@testable import TriAddCore

/// Turn-based match rules both clients run in lockstep: outcome resolution
/// (incl. tiebreaks), turn hand-off, per-slot bookkeeping, and the
/// deterministic seeded round / inversion replay.
final class MatchEngineBehaviorTests: XCTestCase {

    private func match(_ mode: MatchMode, rounds: Int, seed: UInt64 = 1) -> MatchState {
        MatchState(mode: mode, seed: seed, totalRounds: rounds,
                   p1: PlayerProgress(slot: .one, displayName: "A"),
                   p2: PlayerProgress(slot: .two, displayName: "B"))
    }

    private func r(_ i: Int, _ correct: Bool, _ pts: Int) -> RoundResultLite {
        RoundResultLite(roundIndex: i, correct: correct, exact: false, scoreAwarded: pts)
    }

    // MARK: Competitive

    func testCompetitiveTurnBookkeeping() {
        var m = match(.competitive, rounds: 2)
        XCTAssertEqual(m.currentTurn, .one)
        m = MatchEngine.apply(r(0, true, 120), by: .one, to: m)
        XCTAssertEqual(m.currentTurn, .two)
        XCTAssertEqual(m.turnCounter, 1)
        XCTAssertEqual(m.p1.roundsCompleted, 1)
        XCTAssertEqual(m.p1.correctCount, 1)
        XCTAssertEqual(m.p1.score, 120)
        XCTAssertEqual(m.resultsP1, [r(0, true, 120)])
        XCTAssertTrue(m.resultsP2.isEmpty)
        XCTAssertEqual(m.p2, PlayerProgress(slot: .two, displayName: "B"), "opponent untouched")

        m = MatchEngine.apply(r(0, false, 0), by: .two, to: m)
        XCTAssertEqual(m.currentTurn, .one)
        XCTAssertEqual(m.turnCounter, 2)
        XCTAssertEqual(m.p2.roundsCompleted, 1)
        XCTAssertEqual(m.p2.correctCount, 0, "a miss is played but not correct")
        XCTAssertEqual(m.resultsP2, [r(0, false, 0)])
        XCTAssertEqual(m.outcome, .inProgress)
    }

    func testCompetitiveNotCompleteUntilBothPlayersFinish() {
        var m = match(.competitive, rounds: 2)
        m = MatchEngine.apply(r(0, true, 100), by: .one, to: m)
        m = MatchEngine.apply(r(1, true, 100), by: .one, to: m)
        XCTAssertEqual(m.p1.roundsCompleted, 2)
        XCTAssertFalse(MatchEngine.isComplete(m), "player two still has rounds to play")
        m = MatchEngine.apply(r(0, true, 300), by: .two, to: m)
        XCTAssertFalse(MatchEngine.isComplete(m))
        m = MatchEngine.apply(r(1, true, 1), by: .two, to: m)
        XCTAssertTrue(MatchEngine.isComplete(m))
        XCTAssertEqual(m.outcome, .player2Won, "outcome is stamped on the state by apply")
    }

    func testCompetitiveTiebreakByCorrectCountBothWaysThenTie() {
        // Equal score; p1 got it with fewer correct answers (one big round).
        var m = match(.competitive, rounds: 2)
        m = MatchEngine.apply(r(0, true, 200), by: .one, to: m)
        m = MatchEngine.apply(r(0, true, 100), by: .two, to: m)
        m = MatchEngine.apply(r(1, false, 0), by: .one, to: m)
        m = MatchEngine.apply(r(1, true, 100), by: .two, to: m)
        XCTAssertEqual(m.p1.score, m.p2.score)
        XCTAssertEqual(MatchEngine.resolvedOutcome(m), .player2Won, "more correct answers breaks the tie")

        var n = match(.competitive, rounds: 2)
        n = MatchEngine.apply(r(0, true, 100), by: .one, to: n)
        n = MatchEngine.apply(r(0, true, 200), by: .two, to: n)
        n = MatchEngine.apply(r(1, true, 100), by: .one, to: n)
        n = MatchEngine.apply(r(1, false, 0), by: .two, to: n)
        XCTAssertEqual(MatchEngine.resolvedOutcome(n), .player1Won)

        var t = match(.competitive, rounds: 1)
        t = MatchEngine.apply(r(0, true, 150), by: .one, to: t)
        t = MatchEngine.apply(r(0, true, 150), by: .two, to: t)
        XCTAssertEqual(MatchEngine.resolvedOutcome(t), .tied)
        XCTAssertTrue(MatchEngine.isComplete(t))
    }

    // MARK: Co-op

    func testCoopSucceedsWhenCombinedRoundsReachTotal() {
        var m = match(.coop, rounds: 4)
        for i in 0..<3 {
            m = MatchEngine.apply(r(i, true, 10), by: i.isMultiple(of: 2) ? .one : .two, to: m)
            XCTAssertEqual(m.outcome, .inProgress)
        }
        m = MatchEngine.apply(r(3, true, 10), by: .two, to: m)
        XCTAssertEqual(m.sharedStreak, 4)
        XCTAssertEqual(m.p1.roundsCompleted + m.p2.roundsCompleted, 4)
        XCTAssertEqual(m.outcome, .coopSucceeded)
        XCTAssertTrue(m.resultsP1.isEmpty && m.resultsP2.isEmpty, "co-op keeps no per-round result log")
        XCTAssertEqual(m.p1.score + m.p2.score, 40)
    }

    func testCoopMissMidwayFailsAndRecordsTheStreakReached() {
        var m = match(.coop, rounds: 6)
        m = MatchEngine.apply(r(0, true, 10), by: .one, to: m)
        m = MatchEngine.apply(r(1, true, 10), by: .two, to: m)
        m = MatchEngine.apply(r(2, false, 0), by: .one, to: m)
        XCTAssertTrue(m.sharedStreakBroken)
        XCTAssertEqual(m.sharedStreak, 2)
        XCTAssertEqual(m.outcome, .coopFailed)
        XCTAssertEqual(m.currentTurn, .two)
    }

    func testCoopMissAfterTheTargetStreakStillSucceeds() {
        var m = match(.coop, rounds: 2)
        m.sharedStreak = 2          // target already reached…
        m.sharedStreakBroken = true // …then a miss
        XCTAssertEqual(MatchEngine.resolvedOutcome(m), .coopSucceeded)
    }

    // MARK: Determinism

    func testInversionReplayIsDeterministicAndFlagsFlipRounds() {
        let m = match(.competitive, rounds: 30, seed: 0xABCDEF)
        let curve = DifficultyCurve()
        var prevMode = MatchEngine.inversionState(for: m, atRound: 0, curve: curve).mode
        XCTAssertEqual(prevMode, .additive, "round 0 never starts inverted")
        var flipCount = 0
        for i in 1...200 {
            let s = MatchEngine.inversionState(for: m, atRound: i, curve: curve)
            let again = MatchEngine.inversionState(for: m, atRound: i, curve: curve)
            XCTAssertEqual(s.mode, again.mode)
            XCTAssertEqual(s.isFlipRound, again.isFlipRound)
            XCTAssertEqual(s.isFlipRound, s.mode != prevMode, "flip flag ⇔ mode changed at \(i)")
            if s.isFlipRound { flipCount += 1 }
            let round = MatchEngine.round(for: m, index: i, curve: curve)
            XCTAssertEqual(round.mode, s.mode)
            XCTAssertEqual(round.isInversionRound, s.isFlipRound)
            XCTAssertEqual(round.d, curve.deterministicD(atRound: i), accuracy: 1e-12)
            prevMode = s.mode
        }
        XCTAssertGreaterThan(flipCount, 3, "a long match does include inversion stages")
    }

    func testPaintBaseModeInvertsToLight() {
        var m = match(.coop, rounds: 30, seed: 0xABCDEF)
        m.baseMode = .subtractive
        let curve = DifficultyCurve()
        let flipIndex = (1...200).first { MatchEngine.inversionState(for: m, atRound: $0, curve: curve).isFlipRound }
        guard let idx = flipIndex else { return XCTFail("expected a flip within 200 rounds") }
        XCTAssertEqual(MatchEngine.round(for: m, index: 0).mode, .subtractive)
        XCTAssertEqual(MatchEngine.round(for: m, index: idx).mode, .additive, "inverting paint gives light")
    }

    func testRoundsDifferAcrossSeedsAndIndicesButAreSolvable() {
        let a = match(.competitive, rounds: 10, seed: 1)
        let b = match(.competitive, rounds: 10, seed: 2)
        XCTAssertNotEqual(MatchEngine.round(for: a, index: 0), MatchEngine.round(for: b, index: 0))
        XCTAssertNotEqual(MatchEngine.round(for: a, index: 0).target, MatchEngine.round(for: a, index: 1).target)
        for i in 0..<30 {
            let round = MatchEngine.round(for: a, index: i)
            XCTAssertEqual(round.index, i)
            XCTAssertTrue(round.isSolvedBy(round.solutionPair.a, round.solutionPair.b))
        }
    }
}

/// MatchState wire-format hardening (payloads arrive from other devices and,
/// for iMessage, from a URL anyone can craft).
final class MatchStateDecodingTests: XCTestCase {
    private func payload(totalRounds: Int) throws -> Data {
        let base = MatchState(mode: .competitive, seed: 5, totalRounds: 8,
                              p1: PlayerProgress(slot: .one, displayName: "A"),
                              p2: PlayerProgress(slot: .two, displayName: "B"))
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(base)) as? [String: Any])
        dict["totalRounds"] = totalRounds
        return try JSONSerialization.data(withJSONObject: dict)
    }

    func testDecodeClampsOutOfRangeRoundCounts() throws {
        for (raw, expected) in [(0, 1), (-5, 1), (100_000, 30), (12, 12)] {
            let m = try JSONDecoder().decode(MatchState.self, from: payload(totalRounds: raw))
            XCTAssertEqual(m.totalRounds, expected, "totalRounds \(raw) must clamp to \(expected)")
        }
    }

    func testCraftedZeroRoundMatchIsNotInstantlyComplete() throws {
        let m = try JSONDecoder().decode(MatchState.self, from: payload(totalRounds: 0))
        XCTAssertFalse(MatchEngine.isComplete(m), "a fresh match must require at least one round each")
    }

    func testFullRoundTripIsLossless() throws {
        var m = MatchState(mode: .coop, seed: 0xDEADBEEF, totalRounds: 6, baseMode: .subtractive,
                           p1: PlayerProgress(slot: .one, displayName: "Zoë 🎨"),
                           p2: PlayerProgress(slot: .two, displayName: "李"),
                           iMessageOriginatorId: "ABC", rematchInvite: true)
        m = MatchEngine.apply(.init(roundIndex: 0, correct: true, exact: true, scoreAwarded: 125), by: .one, to: m)
        m.rematchDeclined = true
        let copy = try JSONDecoder().decode(MatchState.self, from: JSONEncoder().encode(m))
        XCTAssertEqual(copy, m)
    }

    func testMissingRequiredFieldsFailToDecode() throws {
        let good = try payload(totalRounds: 8)
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: good) as? [String: Any])
        dict.removeValue(forKey: "seed")
        XCTAssertThrowsError(try JSONDecoder().decode(MatchState.self,
                                                      from: JSONSerialization.data(withJSONObject: dict)))
    }
}
