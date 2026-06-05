import XCTest
@testable import TriAddCore

final class MixEngineTests: XCTestCase {
    func testAdditiveSumsTowardWhite() {
        let red = ColorValue(r: 1, g: 0, b: 0)
        let green = ColorValue(r: 0, g: 1, b: 0)
        let mixed = MixEngine.combine(red, green, mode: .additive)
        XCTAssertEqual(mixed, ColorValue(r: 1, g: 1, b: 0)) // yellow
    }

    func testAdditiveClampsAtWhite() {
        let a = ColorValue(r: 0.8, g: 0.8, b: 0.8)
        let mixed = MixEngine.combine(a, a, mode: .additive)
        XCTAssertEqual(mixed, .white)
    }

    func testSubtractiveMultipliesTowardBlack() {
        let cyan = ColorValue(r: 0, g: 1, b: 1)
        let yellow = ColorValue(r: 1, g: 1, b: 0)
        let mixed = MixEngine.combine(cyan, yellow, mode: .subtractive)
        XCTAssertEqual(mixed, ColorValue(r: 0, g: 1, b: 0)) // green
    }

    func testSubtractiveWhiteIsIdentity() {
        let c = ColorValue(r: 0.3, g: 0.6, b: 0.9)
        XCTAssertEqual(MixEngine.combine(c, .white, mode: .subtractive), c)
    }

    func testCommutativity() {
        let a = ColorValue(r: 0.25, g: 0.5, b: 0.75)
        let b = ColorValue(r: 0.5, g: 0.25, b: 0.0)
        XCTAssertEqual(MixEngine.combine(a, b, mode: .additive),
                       MixEngine.combine(b, a, mode: .additive))
        XCTAssertEqual(MixEngine.combine(a, b, mode: .subtractive),
                       MixEngine.combine(b, a, mode: .subtractive))
    }
}

final class DifficultyCurveTests: XCTestCase {
    let curve = DifficultyCurve()

    func testChannelStepShrinksWithDifficulty() {
        XCTAssertGreaterThan(curve.channelStep(0), curve.channelStep(0.5))
        XCTAssertGreaterThan(curve.channelStep(0.5), curve.channelStep(1.0))
        XCTAssertEqual(curve.channelStep(0), 0.25, accuracy: 1e-9)
        XCTAssertEqual(curve.channelStep(1), 0.02, accuracy: 1e-9)
    }

    func testDistractorGapAndDeltaShrink() {
        XCTAssertGreaterThan(curve.distractorMaxChannelGap(0), curve.distractorMaxChannelGap(1))
        XCTAssertGreaterThan(curve.minPerceptualDelta(0), curve.minPerceptualDelta(1))
        XCTAssertEqual(curve.minPerceptualDelta(1), 6.5, accuracy: 1e-9)
    }

    func testAdvanceRisesOnCorrectFallsOnMiss() {
        let up = curve.advanced(0.3, correct: true, streak: 1, elapsed: 1)
        let down = curve.advanced(0.3, correct: false, streak: 0, elapsed: 0)
        XCTAssertGreaterThan(up, 0.3)
        XCTAssertLessThan(down, 0.3)
    }

    func testDeterministicDMonotonic() {
        XCTAssertLessThan(curve.deterministicD(atRound: 5), curve.deterministicD(atRound: 20))
    }
}

final class RoundGeneratorTests: XCTestCase {
    /// The central invariant: every generated round has EXACTLY one solving pair,
    /// the recorded solution actually solves it, and all three bubbles are
    /// perceptually distinct.
    func testGeneratedRoundsAreValidAcrossDifficultyAndMode() {
        let gen = RoundGenerator()
        let curve = DifficultyCurve()
        for mode in MixMode.allCases {
            for seedBase in 0..<60 {
                for dTick in 0...10 {
                    let d = Double(dTick) / 10.0
                    var rng = SeededRNG(seed: UInt64(seedBase) &* 1000 &+ UInt64(dTick))
                    let round = gen.makeRound(index: dTick, d: d, mode: mode,
                                              isInversionRound: false, rng: &rng)
                    XCTAssertEqual(round.bubbles.count, 3)

                    // The recorded solution solves it.
                    XCTAssertTrue(round.isSolvedBy(round.solutionPair.a, round.solutionPair.b),
                                  "recorded pair must solve (mode=\(mode) d=\(d) seed=\(seedBase))")

                    // Exactly one of the three pairs solves.
                    let pairs = [(0, 1), (0, 2), (1, 2)]
                    let solving = pairs.filter { round.isSolvedBy($0.0, $0.1) }
                    XCTAssertEqual(solving.count, 1,
                                   "exactly one solution (mode=\(mode) d=\(d) seed=\(seedBase)) got \(solving.count)")

                    // Bubbles perceptually distinct (loose floor — generator may
                    // relax under extreme constraints, but never identical).
                    for (i, j) in pairs {
                        let de = ColorMath.deltaE(round.bubbles[i].color, round.bubbles[j].color)
                        XCTAssertGreaterThan(de, 1.0,
                            "bubbles \(i),\(j) too close (mode=\(mode) d=\(d) seed=\(seedBase)) ΔE=\(de)")
                    }

                    // Target not an unreadable extreme.
                    let eps = round.step * 0.5 + 1e-9
                    XCTAssertFalse(round.target.isNearBlack(epsilon: eps))
                    XCTAssertFalse(round.target.isNearWhite(epsilon: eps))
                }
            }
        }
    }
}

final class InversionSchedulerTests: XCTestCase {
    func testNoFlipBeforeUnlock() {
        let s = InversionScheduler()
        var rng = SeededRNG(seed: 99)
        // d below unlock → never flips regardless of rng.
        for i in 1..<50 {
            XCTAssertFalse(s.shouldFlip(d: 0.1, roundIndex: i, rng: &rng))
        }
    }

    func testSpacingEnforced() {
        var s = InversionScheduler()
        s.noteFlip(at: 10)
        var rng = SeededRNG(seed: 1)
        // Within minSpacing of last flip → cannot flip.
        XCTAssertFalse(s.shouldFlip(d: 1.0, roundIndex: 12, rng: &rng))
    }
}

final class DeterminismTests: XCTestCase {
    func testMatchRoundsIdenticalAcrossClients() {
        let m = MatchState(mode: .competitive, seed: 0xCAFEBABE, totalRounds: 20,
                           p1: PlayerProgress(slot: .one, displayName: "A"),
                           p2: PlayerProgress(slot: .two, displayName: "B"))
        for i in 0..<20 {
            let r1 = MatchEngine.round(for: m, index: i)
            let r2 = MatchEngine.round(for: m, index: i)
            XCTAssertEqual(r1, r2, "round \(i) must be identical for both clients")
        }
    }

    func testGameSessionReproducibleFromSeed() {
        // Two sessions with the same seed must present identical first rounds.
        let a = SeededRNGRoundProbe(seed: 777)
        let b = SeededRNGRoundProbe(seed: 777)
        XCTAssertEqual(a.firstRound, b.firstRound)
    }
}

/// Helper that reproduces what GameSession does on `start()` without MainActor.
private struct SeededRNGRoundProbe {
    let firstRound: Round
    init(seed: UInt64) {
        var rng = SeededRNG(seed: seed)
        firstRound = RoundGenerator().makeRound(index: 0, d: 0, mode: .additive,
                                                isInversionRound: false, rng: &rng)
    }
}

final class MatchEngineTests: XCTestCase {
    func testCompetitiveHigherScoreWins() {
        var m = MatchState(mode: .competitive, seed: 1, totalRounds: 2,
                           p1: PlayerProgress(slot: .one, displayName: "A"),
                           p2: PlayerProgress(slot: .two, displayName: "B"))
        m = MatchEngine.apply(.init(roundIndex: 0, correct: true, exact: false, scoreAwarded: 100), by: .one, to: m)
        m = MatchEngine.apply(.init(roundIndex: 1, correct: true, exact: false, scoreAwarded: 100), by: .one, to: m)
        m = MatchEngine.apply(.init(roundIndex: 0, correct: true, exact: false, scoreAwarded: 50), by: .two, to: m)
        m = MatchEngine.apply(.init(roundIndex: 1, correct: false, exact: false, scoreAwarded: 0), by: .two, to: m)
        XCTAssertEqual(MatchEngine.resolvedOutcome(m), .player1Won)
    }

    func testCoopBuildsSharedStreak() {
        var m = MatchState(mode: .coop, seed: 1, totalRounds: 3,
                           p1: PlayerProgress(slot: .one, displayName: "A"),
                           p2: PlayerProgress(slot: .two, displayName: "B"))
        m = MatchEngine.apply(.init(roundIndex: 0, correct: true, exact: false, scoreAwarded: 10), by: .one, to: m)
        XCTAssertEqual(m.sharedStreak, 1)
        XCTAssertEqual(m.currentTurn, .two)
        m = MatchEngine.apply(.init(roundIndex: 1, correct: true, exact: false, scoreAwarded: 10), by: .two, to: m)
        m = MatchEngine.apply(.init(roundIndex: 2, correct: true, exact: false, scoreAwarded: 10), by: .one, to: m)
        XCTAssertEqual(MatchEngine.resolvedOutcome(m), .coopSucceeded)
    }

    func testCoopMissFailsBeforeTarget() {
        var m = MatchState(mode: .coop, seed: 1, totalRounds: 5,
                           p1: PlayerProgress(slot: .one, displayName: "A"),
                           p2: PlayerProgress(slot: .two, displayName: "B"))
        m = MatchEngine.apply(.init(roundIndex: 0, correct: false, exact: false, scoreAwarded: 0), by: .one, to: m)
        XCTAssertEqual(MatchEngine.resolvedOutcome(m), .coopFailed)
    }
}

final class LivesModelTests: XCTestCase {
    func testStreakRewardAndCap() {
        // Pin lastDailyBonusDay == today so the first-play-of-day bonus doesn't
        // fire and we isolate the streak rule.
        var lives = LivesModel(lastDailyBonusDay: 1)
        XCTAssertEqual(lives.current, 3)
        // 4 correct → no streak reward yet, no overflow.
        for _ in 0..<4 { _ = lives.registerCorrect(exact: false, survivedInversion: false, totalScore: 0, today: 1) }
        XCTAssertEqual(lives.current, 3)
        // 5th correct → streak5 reward (+1) = 4.
        let reasons = lives.registerCorrect(exact: false, survivedInversion: false, totalScore: 0, today: 1)
        XCTAssertTrue(reasons.contains(.streak5))
        XCTAssertEqual(lives.current, 4)
    }

    func testFirstPlayOfDayGrantsLife() {
        var lives = LivesModel(current: 3, lastDailyBonusDay: 0)
        let reasons = lives.registerCorrect(exact: false, survivedInversion: false, totalScore: 0, today: 42)
        XCTAssertTrue(reasons.contains(.firstPlayOfDay))
        XCTAssertEqual(lives.current, 4)
    }

    func testCapAtMax() {
        var lives = LivesModel(current: 5)
        let reasons = lives.registerCorrect(exact: true, survivedInversion: true, totalScore: 5000, today: 2)
        XCTAssertEqual(lives.current, 5) // capped
        XCTAssertTrue(reasons.isEmpty)   // nothing granted over cap
    }

    func testGameOver() {
        var lives = LivesModel(current: 1)
        XCTAssertTrue(lives.registerIncorrect())
        XCTAssertTrue(lives.isGameOver)
    }
}

final class AchievementTests: XCTestCase {
    func testColorBlindOnThreeMisses() {
        var p = AchievementProgress()
        var unlocked: [String] = []
        for _ in 0..<3 {
            unlocked = p.recordRound(correct: false, exact: false, mode: .additive,
                                     dReached: 0.1, currentStreak: 0,
                                     survivedInversion: false, sawInversion: false, gainedLife: false)
        }
        XCTAssertTrue(unlocked.contains(Achievements.colorBlind))
    }

    func testConsecutiveDaysUnlocksConstantColor() {
        var p = AchievementProgress()
        var out: [String] = []
        for day in 1...7 { out = p.recordDailyPlay(today: day) }
        XCTAssertTrue(out.contains(Achievements.constantColor))
    }
}

final class GameSessionTests: XCTestCase {
    @MainActor
    func testSolvingCorrectPairAdvances() {
        let session = GameSession(seed: 12345, today: 100)
        session.start()
        guard let round = session.current else { return XCTFail("no round") }
        let result = session.submit(pair: round.solutionPair, elapsed: 1.0)
        XCTAssertEqual(result?.correct, true)
        XCTAssertGreaterThan(session.state.score.score, 0)
        XCTAssertEqual(session.state.roundIndex, 1)
        XCTAssertNotNil(session.current)
    }
}
