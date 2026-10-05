import XCTest
@testable import TriAddCore

/// The solo game loop end to end: wrong answers, game over, level/milestone
/// events, inversion stages, paint-only mode and resume-from-snapshot. Events
/// are read from the session's `AsyncStream` after `finish()` — the stream
/// buffers every yielded event, so collection is deterministic (no sleeps).
@MainActor
final class GameSessionBehaviorTests: XCTestCase {

    // MARK: Helpers

    private func wrongPair(for round: Round) -> BubblePair {
        for (a, b) in [(0, 1), (0, 2), (1, 2)] where !round.isSolvedBy(a, b) {
            return BubblePair(a, b)
        }
        XCTFail("every generated round must have at least one non-solving pair")
        return round.solutionPair
    }

    private func drain(_ session: GameSession) async -> [FeedbackEvent] {
        session.finish()
        var out: [FeedbackEvent] = []
        for await e in session.events { out.append(e) }
        return out
    }

    // MARK: Wrong answers + game over

    func testWrongPairLosesALifeResetsStreakAndEmitsInOrder() async throws {
        let session = GameSession(seed: 4242, today: 7)
        session.start()
        let r0 = try XCTUnwrap(session.current)
        // Build a streak first so the reset is observable.
        session.submit(pair: r0.solutionPair)
        XCTAssertEqual(session.state.lives.streak, 1)
        let livesBefore = session.state.lives.current
        let scoreBefore = session.state.score.score

        let r1 = try XCTUnwrap(session.current)
        let result = try XCTUnwrap(session.submit(pair: wrongPair(for: r1)))
        XCTAssertFalse(result.correct)
        XCTAssertFalse(result.exact)
        XCTAssertEqual(result.scoreAwarded, 0)
        XCTAssertEqual(session.state.lives.current, livesBefore - 1)
        XCTAssertEqual(session.state.lives.streak, 0, "a miss resets the streak")
        XCTAssertEqual(session.state.score.score, scoreBefore, "a miss awards nothing")
        XCTAssertEqual(session.state.level, 2, "level only rises on a correct answer")
        XCTAssertNotNil(session.current, "one miss is not game over")

        let events = await drain(session)
        // Tail of the stream after the miss: incorrect → lifeLost → next round.
        let tail = Array(events.suffix(3))
        XCTAssertEqual(tail[0], .incorrect(livesRemaining: livesBefore - 1))
        XCTAssertEqual(tail[1], .lifeLost(total: livesBefore - 1))
        guard case .roundPresented(let next) = tail[2] else {
            return XCTFail("a new round is presented after a non-fatal miss, got \(tail[2])")
        }
        XCTAssertEqual(next, session.current)
    }

    func testThreeMissesEndTheGameAndStopPlay() async throws {
        let session = GameSession(seed: 99, today: 3)
        session.start()
        var last: RoundResult?
        for _ in 0..<LivesModel.startingLives {
            let r = try XCTUnwrap(session.current)
            last = session.submit(pair: wrongPair(for: r))
        }
        XCTAssertEqual(last?.correct, false)
        XCTAssertNil(session.current, "game over clears the board")
        XCTAssertTrue(session.state.lives.isGameOver)
        XCTAssertNil(session.submit(pair: BubblePair(0, 1)), "no play after game over")

        let events = await drain(session)
        XCTAssertEqual(events.last, .gameOver(finalScore: 0, level: 1, maxD: 0))
        XCTAssertEqual(events.filter { if case .gameOver = $0 { return true }; return false }.count, 1)
        XCTAssertEqual(events.filter { if case .roundPresented = $0 { return true }; return false }.count,
                       3, "the initial round + one after each of the two non-fatal misses")
    }

    func testGameOverReportsFinalScoreLevelAndMaxDifficulty() async throws {
        let session = GameSession(seed: 2024, today: 5)
        session.start()
        for _ in 0..<12 {
            session.submit(pair: try XCTUnwrap(session.current).solutionPair)
        }
        let score = session.state.score.score
        let maxD = session.state.maxDReached
        XCTAssertGreaterThan(score, 0)
        XCTAssertGreaterThan(maxD, 0)
        XCTAssertEqual(session.state.level, 13)
        while let r = session.current {
            session.submit(pair: wrongPair(for: r))
        }
        let events = await drain(session)
        XCTAssertEqual(events.last, .gameOver(finalScore: score, level: 13, maxD: maxD),
                       "game over carries the run's score, level and PEAK difficulty (misses lower d, not maxD)")
        XCTAssertLessThan(session.state.d, maxD)
    }

    // MARK: Level / milestones

    func testCorrectAnswersLevelUpOncePerRoundAndCrossMilestonesOnce() async throws {
        let session = GameSession(seed: 31337, today: 11)
        session.start()
        var n = 0
        while session.state.d < 0.55 {
            session.submit(pair: try XCTUnwrap(session.current).solutionPair)
            n += 1
            XCTAssertLessThan(n, 500, "difficulty must keep rising on correct answers")
        }
        XCTAssertEqual(session.state.level, n + 1)
        XCTAssertEqual(session.state.roundIndex, n)
        let events = await drain(session)

        let levels = events.compactMap { e -> Int? in
            if case .leveledUp(let l) = e { return l }; return nil
        }
        XCTAssertEqual(levels, Array(2...(n + 1)), "one leveledUp per correct, strictly sequential")

        let milestones = events.compactMap { e -> Double? in
            if case .difficultyMilestone(let d) = e { return d }; return nil
        }
        XCTAssertEqual(milestones, [0.25, 0.5], "each milestone fires exactly once, in order")

        let corrects = events.filter { if case .correct = $0 { return true }; return false }
        XCTAssertEqual(corrects.count, n)
    }

    // MARK: Inversion stages

    func testInversionFlipTogglesModeAppearanceAndEmitsBeganThenEnded() async throws {
        let session = GameSession(seed: 0xBEEF, today: 1)
        session.start()
        XCTAssertEqual(session.state.mode, .additive)
        XCTAssertEqual(session.state.appearanceOverride, .respectSystem)

        var sawBegin = false, sawEnd = false
        for _ in 0..<400 where !(sawBegin && sawEnd) {
            let wasInverted = session.state.isInverted
            session.submit(pair: try XCTUnwrap(session.current).solutionPair)
            let round = try XCTUnwrap(session.current)
            XCTAssertEqual(round.mode, session.state.mode, "presented round uses the active mode")
            if session.state.isInverted != wasInverted {
                XCTAssertTrue(round.isInversionRound, "the first round of a stage is flagged")
                if session.state.isInverted {
                    sawBegin = true
                    XCTAssertEqual(session.state.mode, .subtractive)
                    XCTAssertEqual(session.state.appearanceOverride, .inverted)
                    XCTAssertEqual(session.lastEvent, .roundPresented(round))
                } else if sawBegin {
                    sawEnd = true
                    XCTAssertEqual(session.state.mode, .additive)
                    XCTAssertEqual(session.state.appearanceOverride, .respectSystem)
                }
            } else {
                XCTAssertFalse(round.isInversionRound)
            }
        }
        XCTAssertTrue(sawBegin && sawEnd, "with inversions on, a long run flips in and back out")

        let events = await drain(session)
        let flips = events.compactMap { e -> String? in
            switch e {
            case .inversionBegan(let m): return "began:\(m.rawValue)"
            case .inversionEnded(let m): return "ended:\(m.rawValue)"
            default: return nil
            }
        }
        XCTAssertEqual(Array(flips.prefix(2)), ["began:subtractive", "ended:additive"])
        // Every flip event is immediately followed by the round it introduces.
        for (i, e) in events.enumerated() {
            switch e {
            case .inversionBegan, .inversionEnded:
                guard case .roundPresented(let r) = events[i + 1] else {
                    return XCTFail("flip must be followed by roundPresented")
                }
                XCTAssertTrue(r.isInversionRound)
            default: break
            }
        }
    }

    func testPaintOnlyModeNeverFlipsAndStaysSubtractive() async throws {
        let session = GameSession(seed: 0xFACE, baseMode: .subtractive,
                                  inversionsEnabled: false, today: 1)
        XCTAssertEqual(session.state.scheduler.unlockD, 2.0, "paint-only disables the flip gate")
        session.start()
        for _ in 0..<300 {
            let round = try XCTUnwrap(session.current)
            XCTAssertEqual(round.mode, .subtractive)
            XCTAssertFalse(round.isInversionRound)
            session.submit(pair: round.solutionPair)
        }
        XCTAssertEqual(session.state.d, 1.0, accuracy: 1e-9, "reached full difficulty without a flip")
        XCTAssertFalse(session.state.isInverted)
        XCTAssertEqual(session.state.appearanceOverride, .respectSystem)
        let events = await drain(session)
        XCTAssertFalse(events.contains { e in
            switch e { case .inversionBegan, .inversionEnded: return true; default: return false }
        })
    }

    func testDefaultSessionDoesFlipWithinTheSameRun() throws {
        // Control for the paint-only test above: the same seed with inversions
        // ON does flip, so the paint-only assertion is not vacuous.
        let session = GameSession(seed: 0xFACE, baseMode: .subtractive, today: 1)
        session.start()
        var flipped = false
        for _ in 0..<300 where !flipped {
            session.submit(pair: try XCTUnwrap(session.current).solutionPair)
            flipped = session.state.isInverted
        }
        XCTAssertTrue(flipped)
        XCTAssertEqual(session.state.mode, .additive, "inverting paint gives light")
    }

    // MARK: Lives integration

    func testFirstCorrectOfANewDayGrantsALifeOnlyOnce() async throws {
        let session = GameSession(seed: 5, today: 500)
        session.start()
        for _ in 0..<4 {
            session.submit(pair: try XCTUnwrap(session.current).solutionPair)
        }
        XCTAssertEqual(session.state.lives.lastDailyBonusDay, 500)
        let events = await drain(session)
        let gains = events.compactMap { e -> LifeGainReason? in
            if case .lifeGained(let reason, _) = e { return reason }; return nil
        }
        XCTAssertEqual(gains.filter { $0 == .firstPlayOfDay }.count, 1,
                       "the daily bonus pays once per day, on the first correct")
        guard case .lifeGained(_, let total)? = events.first(where: {
            if case .lifeGained(.firstPlayOfDay, _) = $0 { return true }; return false
        }) else { return XCTFail("no daily bonus") }
        XCTAssertGreaterThan(total, LivesModel.startingLives)
        XCTAssertLessThanOrEqual(session.state.lives.current, LivesModel.maxLives)
    }

    func testSameDaySessionGetsNoDailyBonus() async throws {
        var state = GameState(rng: SeededRNG(seed: 5), seed: 5, currentDay: 500)
        state.lives.lastDailyBonusDay = 500
        let session = GameSession(restoring: state)
        session.start()
        session.submit(pair: try XCTUnwrap(session.current).solutionPair)
        let events = await drain(session)
        XCTAssertFalse(events.contains { if case .lifeGained(.firstPlayOfDay, _) = $0 { return true }; return false })
    }

    func testDayNumberIsStableWithinADayAndAdvancesByOne() {
        let cal = Calendar.current
        let morning = cal.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 8))!
        let night = cal.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 23))!
        let next = cal.date(from: DateComponents(year: 2026, month: 3, day: 11, hour: 8))!
        XCTAssertEqual(GameSession.dayNumber(from: morning), GameSession.dayNumber(from: night))
        XCTAssertEqual(GameSession.dayNumber(from: next), GameSession.dayNumber(from: morning) + 1)
    }

    // MARK: Snapshot / resume

    func testSnapshotCodableRoundTripResumesIdentically() throws {
        let original = GameSession(seed: 0xC0DE, today: 9)
        original.start()
        for i in 0..<15 {
            let r = try XCTUnwrap(original.current)
            original.submit(pair: i % 6 == 5 ? wrongPair(for: r) : r.solutionPair)
        }
        let snap = original.snapshot()
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(GameState.self, from: data)

        XCTAssertEqual(decoded.d, snap.d)
        XCTAssertEqual(decoded.level, snap.level)
        XCTAssertEqual(decoded.roundIndex, snap.roundIndex)
        XCTAssertEqual(decoded.score.score, snap.score.score)
        XCTAssertEqual(decoded.lives.current, snap.lives.current)
        XCTAssertEqual(decoded.lives.streak, snap.lives.streak)
        XCTAssertEqual(decoded.scheduler.lastFlipRound, snap.scheduler.lastFlipRound)
        XCTAssertEqual(decoded.isInverted, snap.isInverted)

        // Resuming from the in-memory snapshot and from the decoded one must
        // play out identically (proves the RNG position survives encoding).
        let a = GameSession(restoring: snap)
        let b = GameSession(restoring: decoded)
        a.start(); b.start()
        for _ in 0..<20 {
            let ra = try XCTUnwrap(a.current), rb = try XCTUnwrap(b.current)
            XCTAssertEqual(ra, rb)
            let resA = a.submit(pair: ra.solutionPair)
            let resB = b.submit(pair: rb.solutionPair)
            XCTAssertEqual(resA, resB)
        }
        XCTAssertEqual(a.state.score.score, b.state.score.score)
        XCTAssertEqual(a.state.level, snap.level + 20)
    }

    func testSameSeedSessionsAreIdenticalAndDifferentSeedsDiffer() throws {
        let a = GameSession(seed: 77, today: 1), b = GameSession(seed: 77, today: 1)
        let c = GameSession(seed: 78, today: 1)
        a.start(); b.start(); c.start()
        var differed = false
        for _ in 0..<10 {
            let ra = try XCTUnwrap(a.current), rb = try XCTUnwrap(b.current), rc = try XCTUnwrap(c.current)
            XCTAssertEqual(ra, rb)
            if ra.target != rc.target { differed = true }
            a.submit(pair: ra.solutionPair); b.submit(pair: rb.solutionPair); c.submit(pair: rc.solutionPair)
        }
        XCTAssertTrue(differed, "a different seed must produce a different game")
    }
}

final class SeededRNGTests: XCTestCase {
    func testCodableRoundTripContinuesTheSameSequence() throws {
        var rng = SeededRNG(seed: 123)
        for _ in 0..<17 { _ = rng.next() }
        var copy = try JSONDecoder().decode(SeededRNG.self, from: JSONEncoder().encode(rng))
        for _ in 0..<50 { XCTAssertEqual(rng.next(), copy.next()) }
    }

    func testZeroSeedIsRemappedSoItIsNotDegenerate() {
        var zero = SeededRNG(seed: 0)
        var golden = SeededRNG(seed: 0x9E3779B97F4A7C15)
        XCTAssertEqual(zero.next(), golden.next(), "seed 0 maps onto the golden-ratio seed")
        var a = SeededRNG(seed: 0)
        XCTAssertNotEqual(a.next(), a.next())
    }

    func testRangesAreRespected() {
        var rng = SeededRNG(seed: 9)
        var seen = Set<Int>()
        for _ in 0..<2_000 {
            let u = rng.nextUnit()
            XCTAssertTrue(u >= 0 && u < 1)
            let i = rng.nextInt(5)
            XCTAssertTrue((0..<5).contains(i))
            seen.insert(i)
            let d = rng.nextDouble(in: 0.2...0.4)
            XCTAssertTrue(d >= 0.2 && d <= 0.4)
        }
        XCTAssertEqual(seen, Set(0..<5), "every bucket reachable")
    }

    func testNextUUIDIsDeterministicPerSeed() {
        var a = SeededRNG(seed: 5), b = SeededRNG(seed: 5), c = SeededRNG(seed: 6)
        XCTAssertEqual(a.nextUUID(), b.nextUUID())
        XCTAssertNotEqual(a.nextUUID(), c.nextUUID())
    }
}
