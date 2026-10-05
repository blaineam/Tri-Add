import XCTest
@testable import TriAddCore

// MARK: - Scoring

final class ScoreModelTests: XCTestCase {
    func testBaseAwardAndMultipliers() {
        var s = ScoreModel()
        XCTAssertEqual(s.award(exact: false, d: 0, streak: 0), 100, "base")
        XCTAssertEqual(s.award(exact: false, d: 1, streak: 0), 300, "full difficulty triples")
        XCTAssertEqual(s.award(exact: false, d: 0, streak: 10), 200, "10-streak doubles")
        XCTAssertEqual(s.award(exact: false, d: 0, streak: 25), 200, "streak multiplier caps at 10")
        XCTAssertEqual(s.award(exact: true, d: 0, streak: 0), 125, "exact bonus ×1.25")
        XCTAssertEqual(s.award(exact: true, d: 0.5, streak: 3), 325, "100 × 2 × 1.3 × 1.25")
        XCTAssertEqual(s.score, 100 + 300 + 200 + 200 + 125 + 325)
    }

    func testBestScoreTracksMaxAndSurvivesReset() {
        var s = ScoreModel()
        s.award(exact: false, d: 0, streak: 0)
        s.award(exact: false, d: 0, streak: 0)
        XCTAssertEqual(s.bestScore, 200)
        s.resetForNewGame()
        XCTAssertEqual(s.score, 0)
        XCTAssertEqual(s.bestScore, 200, "a new game never wipes the best")
        s.award(exact: false, d: 0, streak: 0)
        XCTAssertEqual(s.bestScore, 200, "a lower score doesn't lower the best")
        s.award(exact: false, d: 1, streak: 0)
        XCTAssertEqual(s.bestScore, 400)
    }

    func testLumensNeverGoNegative() {
        var s = ScoreModel(lumens: 5)
        s.addLumens(10)
        XCTAssertEqual(s.lumens, 15)
        s.addLumens(-40)
        XCTAssertEqual(s.lumens, 0)
    }
}

// MARK: - Colour math

final class ColorMathTests: XCTestCase {
    let red = ColorValue(r: 1, g: 0, b: 0)

    func testDeltaEKnownValues() {
        XCTAssertEqual(ColorMath.deltaE(red, red), 0, accuracy: 1e-12)
        XCTAssertEqual(ColorMath.deltaE(.black, .white), 100, accuracy: 0.05,
                       "black→white is exactly the L* range")
        let blue = ColorValue(r: 0, g: 0, b: 1)
        XCTAssertEqual(ColorMath.deltaE(red, blue), ColorMath.deltaE(blue, red), accuracy: 1e-12)
        XCTAssertGreaterThan(ColorMath.deltaE(red, blue), 150, "red/blue are perceptually far")
        // A just-noticeable nudge stays small.
        XCTAssertLessThan(ColorMath.deltaE(ColorValue(r: 0.5, g: 0.5, b: 0.5),
                                           ColorValue(r: 0.51, g: 0.5, b: 0.5)), 3)
    }

    func testToLabMatchesReferenceSRGBValues() {
        // Reference CIELAB (D65) for sRGB primaries.
        let r = ColorMath.toLab(red)
        XCTAssertEqual(r.L, 53.24, accuracy: 0.1)
        XCTAssertEqual(r.a, 80.09, accuracy: 0.3)
        XCTAssertEqual(r.b, 67.20, accuracy: 0.3)
        let w = ColorMath.toLab(.white)
        XCTAssertEqual(w.L, 100, accuracy: 0.01)
        XCTAssertEqual(w.a, 0, accuracy: 0.05)
        XCTAssertEqual(w.b, 0, accuracy: 0.05)
        XCTAssertEqual(ColorMath.toLab(.black).L, 0, accuracy: 1e-9)
    }

    func testChannelAndRGBDistances() {
        let a = ColorValue(r: 0.2, g: 0.5, b: 0.9)
        let b = ColorValue(r: 0.5, g: 0.1, b: 0.9)
        XCTAssertEqual(ColorMath.maxChannelDistance(a, b), 0.4, accuracy: 1e-12)
        XCTAssertEqual(ColorMath.rgbDistance(a, b), 0.5, accuracy: 1e-12, "3-4-5 triangle")
        XCTAssertEqual(ColorMath.rgbDistance(.black, .white), 3.0.squareRoot(), accuracy: 1e-12)
    }

    func testMatchesUsesHalfStepTolerance() {
        let base = ColorValue(r: 0.5, g: 0.5, b: 0.5)
        XCTAssertTrue(ColorMath.matches(base, ColorValue(r: 0.62, g: 0.5, b: 0.5), step: 0.25))
        XCTAssertFalse(ColorMath.matches(base, ColorValue(r: 0.63, g: 0.5, b: 0.5), step: 0.25))
        XCTAssertFalse(ColorMath.matches(base, ColorValue(r: 0.5, g: 0.5, b: 0.38), step: 0.2),
                       "every channel must match, not just one")
    }
}

final class ColorValueTests: XCTestCase {
    func testClampQuantizeAndComplement() {
        XCTAssertEqual(ColorValue(r: -0.2, g: 1.4, b: 0.5).clamped(), ColorValue(r: 0, g: 1, b: 0.5))
        XCTAssertEqual(ColorValue(r: 0.3, g: 0.13, b: 0.9).quantized(step: 0.25),
                       ColorValue(r: 0.25, g: 0.25, b: 1.0))
        XCTAssertEqual(ColorValue(r: 1.4, g: 0, b: 0).quantized(step: 0.3).r, 1.0,
                       "quantization never escapes the gamut")
        let c = ColorValue(r: 0.123, g: 0.5, b: 0.77)
        XCTAssertEqual(c.quantized(step: 0), c, "step <= 0 is a no-op")
        XCTAssertEqual(c.complement.r, 0.877, accuracy: 1e-12)
        XCTAssertEqual(c.complement.g, 0.5, accuracy: 1e-12)
        XCTAssertEqual(c.complement.b, 0.23, accuracy: 1e-12)
        XCTAssertEqual(ColorValue.white.complement, .black)
    }

    func testNearBlackAndNearWhiteThresholds() {
        XCTAssertTrue(ColorValue(r: 0.05, g: 0.05, b: 0.05).isNearBlack(epsilon: 0.05))
        XCTAssertFalse(ColorValue(r: 0.05, g: 0.06, b: 0.0).isNearBlack(epsilon: 0.05),
                       "one bright channel disqualifies")
        XCTAssertTrue(ColorValue(r: 0.95, g: 1, b: 0.96).isNearWhite(epsilon: 0.05))
        XCTAssertFalse(ColorValue(r: 0.94, g: 1, b: 1).isNearWhite(epsilon: 0.05))
        XCTAssertFalse(ColorValue.black.isNearWhite(epsilon: 0.4))
    }
}

// MARK: - Mixing exactness

final class MixEngineExactTests: XCTestCase {
    func testIsExactVersusIsCorrectAtCoarseStep() {
        let red = ColorValue(r: 1, g: 0, b: 0), green = ColorValue(r: 0, g: 1, b: 0)
        let yellow = ColorValue(r: 1, g: 1, b: 0)
        XCTAssertTrue(MixEngine.isExact(red, green, target: yellow, mode: .additive))
        let offYellow = ColorValue(r: 1, g: 0.97, b: 0)
        XCTAssertFalse(MixEngine.isExact(red, green, target: offYellow, mode: .additive),
                       "3% off is not a perfect mix")
        XCTAssertTrue(MixEngine.isCorrect(red, green, target: offYellow, mode: .additive, step: 0.25),
                      "…but it is correct at a coarse quantization")
        XCTAssertFalse(MixEngine.isCorrect(red, green, target: offYellow, mode: .subtractive, step: 0.25),
                       "the same pair under the other mode gives black, not yellow")
    }

    func testSubtractiveIsAssociativeAndBlackAbsorbs() {
        let a = ColorValue(r: 0.4, g: 0.8, b: 0.6), b = ColorValue(r: 0.5, g: 0.25, b: 1)
        let c = ColorValue(r: 0.9, g: 0.3, b: 0.2)
        let left = MixEngine.combine(MixEngine.combine(a, b, mode: .subtractive), c, mode: .subtractive)
        let right = MixEngine.combine(a, MixEngine.combine(b, c, mode: .subtractive), mode: .subtractive)
        XCTAssertEqual(left.r, right.r, accuracy: 1e-12)
        XCTAssertEqual(left.g, right.g, accuracy: 1e-12)
        XCTAssertEqual(left.b, right.b, accuracy: 1e-12)
        XCTAssertEqual(MixEngine.combine(a, .black, mode: .subtractive), .black)
        XCTAssertEqual(MixEngine.combine(a, .black, mode: .additive), a, "black is the additive identity")
    }
}

// MARK: - Round helpers

final class RoundTests: XCTestCase {
    func testIsSolvedByRejectsInvalidSelectionsAndIsOrderIndependent() {
        var rng = SeededRNG(seed: 11)
        let round = RoundGenerator().makeRound(index: 0, d: 0.3, mode: .additive,
                                               isInversionRound: false, rng: &rng)
        let p = round.solutionPair
        XCTAssertTrue(round.isSolvedBy(p.a, p.b))
        XCTAssertTrue(round.isSolvedBy(p.b, p.a))
        XCTAssertFalse(round.isSolvedBy(p.a, p.a), "a bubble can't pair with itself")
        XCTAssertFalse(round.isSolvedBy(-1, p.b))
        XCTAssertFalse(round.isSolvedBy(p.a, 3))
        XCTAssertNil(round.preview(0, 0))
        XCTAssertNil(round.preview(0, 9))
        XCTAssertEqual(round.preview(p.a, p.b),
                       MixEngine.combine(round.bubbles[p.a].color, round.bubbles[p.b].color, mode: .additive))
        XCTAssertTrue(p.matchesSelection(p.b, p.a))
        XCTAssertFalse(BubblePair(0, 1).matchesSelection(0, 2))
    }

    func testGeneratorStampsRoundMetadataFromTheCurve() {
        let curve = DifficultyCurve()
        var rng = SeededRNG(seed: 3)
        let round = RoundGenerator(curve: curve).makeRound(index: 7, d: 0.6, mode: .subtractive,
                                                           isInversionRound: true, rng: &rng)
        XCTAssertEqual(round.index, 7)
        XCTAssertEqual(round.mode, .subtractive)
        XCTAssertTrue(round.isInversionRound)
        XCTAssertEqual(round.step, curve.channelStep(0.6), accuracy: 1e-12)
        XCTAssertEqual(round.previewBudget, curve.previewBudget(0.6))
    }
}

// MARK: - Difficulty + scheduler

final class DifficultyCurveExtraTests: XCTestCase {
    let curve = DifficultyCurve()

    func testAdvanceClampsAndRewardsStreaks() {
        XCTAssertEqual(curve.advanced(0.999, correct: true, streak: 20, elapsed: 30), 1.0)
        XCTAssertEqual(curve.advanced(0.001, correct: false, streak: 0, elapsed: 0), 0.0)
        let plain = curve.advanced(0.3, correct: true, streak: 3, elapsed: 0)
        let hot = curve.advanced(0.3, correct: true, streak: 8, elapsed: 0)
        XCTAssertEqual(plain, 0.306, accuracy: 1e-12)
        XCTAssertEqual(hot - plain, 0.002 * 5, accuracy: 1e-12, "streak bonus beyond 3")
    }

    func testPreviewBudgetFadesAndPaletteGrows() {
        XCTAssertEqual(curve.previewBudget(0), 2)
        XCTAssertEqual(curve.previewBudget(0.069), 2)
        XCTAssertEqual(curve.previewBudget(0.07), 1)
        XCTAssertEqual(curve.previewBudget(0.19), 1)
        XCTAssertEqual(curve.previewBudget(0.2), 0)
        XCTAssertEqual(curve.paletteSize(0), 6)
        XCTAssertEqual(curve.paletteSize(1), 16)
        XCTAssertEqual(curve.paletteSize(7), 16, "clamped")
        XCTAssertEqual(curve.distractorMaxChannelGap(0), 0.45, accuracy: 1e-12)
        XCTAssertEqual(curve.distractorMaxChannelGap(1), 0.12, accuracy: 1e-12)
        XCTAssertEqual(curve.minPerceptualDelta(0), 22, accuracy: 1e-12)
    }

    func testDeterministicDCapsAtMax() {
        XCTAssertEqual(curve.deterministicD(atRound: 0), 0)
        XCTAssertEqual(curve.deterministicD(atRound: 100), 0.7, accuracy: 1e-12)
        XCTAssertEqual(curve.deterministicD(atRound: 10_000), 1.0)
    }
}

final class InversionSchedulerExtraTests: XCTestCase {
    func testFlipProbabilityRamp() {
        let s = InversionScheduler()
        XCTAssertEqual(s.flipProbability(0.049), 0)
        XCTAssertEqual(s.flipProbability(0.05), 0.10, accuracy: 1e-12)
        XCTAssertEqual(s.flipProbability(1.0), 0.30, accuracy: 1e-12)
        XCTAssertEqual(s.flipProbability(5.0), 0.30, accuracy: 1e-12, "clamped above 1")
    }

    func testFlipsHappenOnceSpacingIsSatisfied() {
        var s = InversionScheduler()
        s.noteFlip(at: 10)
        var rng = SeededRNG(seed: 1)
        var flips = 0
        for i in 15..<200 where s.shouldFlip(d: 1.0, roundIndex: i, rng: &rng) {
            XCTAssertGreaterThanOrEqual(i - s.lastFlipRound, s.minSpacing)
            s.noteFlip(at: i)
            flips += 1
        }
        XCTAssertGreaterThan(flips, 5, "at d=1 flips are a regular part of play")
    }

    func testDisabledGateNeverFlips() {
        var s = InversionScheduler()
        s.unlockD = 2.0   // paint-only
        var rng = SeededRNG(seed: 2)
        for i in 0..<500 { XCTAssertFalse(s.shouldFlip(d: 1.0, roundIndex: i, rng: &rng)) }
    }
}

// MARK: - Lives

final class LivesModelExtraTests: XCTestCase {
    func testScoreMilestoneGrantedOncePerThousand() {
        var lives = LivesModel(current: 1, lastDailyBonusDay: 1)
        XCTAssertFalse(lives.registerCorrect(exact: false, survivedInversion: false,
                                             totalScore: 999, today: 1).contains(.scoreMilestone))
        XCTAssertTrue(lives.registerCorrect(exact: false, survivedInversion: false,
                                            totalScore: 1_000, today: 1).contains(.scoreMilestone))
        XCTAssertFalse(lives.registerCorrect(exact: false, survivedInversion: false,
                                             totalScore: 1_900, today: 1).contains(.scoreMilestone),
                       "same thousand never pays twice")
        _ = lives.registerIncorrect()   // keep below the cap
        _ = lives.registerIncorrect()
        XCTAssertTrue(lives.registerCorrect(exact: false, survivedInversion: false,
                                            totalScore: 3_400, today: 1).contains(.scoreMilestone))
        XCTAssertEqual(lives.lastMilestoneAwarded, 3_000, "a jump of several thousand pays once")
    }

    func testSurvivedInversionAndPerfectGrantAndCapDropsTheRest() {
        var lives = LivesModel(current: 3, lastDailyBonusDay: 1)
        let r = lives.registerCorrect(exact: true, survivedInversion: true, totalScore: 0, today: 1)
        XCTAssertEqual(r, [.perfectExact, .survivedInversion])
        XCTAssertEqual(lives.current, 5)

        var nearCap = LivesModel(current: 4, lastDailyBonusDay: 1)
        let capped = nearCap.registerCorrect(exact: true, survivedInversion: true, totalScore: 0, today: 1)
        XCTAssertEqual(capped, [.perfectExact], "only gains that fit under the cap are granted")
        XCTAssertEqual(nearCap.current, LivesModel.maxLives)
    }

    func testIncorrectNeverGoesBelowZeroAndResetsStreak() {
        var lives = LivesModel(current: 1, streak: 4)
        XCTAssertTrue(lives.registerIncorrect())
        XCTAssertEqual(lives.streak, 0)
        XCTAssertTrue(lives.registerIncorrect())
        XCTAssertEqual(lives.current, 0)
    }

    func testCodableRoundTripKeepsTrackers() throws {
        var lives = LivesModel(lastDailyBonusDay: 4)
        _ = lives.registerCorrect(exact: false, survivedInversion: false, totalScore: 2_500, today: 9)
        let copy = try JSONDecoder().decode(LivesModel.self, from: JSONEncoder().encode(lives))
        XCTAssertEqual(copy.current, lives.current)
        XCTAssertEqual(copy.streak, 1)
        XCTAssertEqual(copy.lastMilestoneAwarded, 2_000)
        XCTAssertEqual(copy.lastDailyBonusDay, 9)
    }
}

// MARK: - Achievements

final class AchievementProgressExtraTests: XCTestCase {
    func testCodableRoundTripPreservesCounters() throws {
        var p = AchievementProgress()
        _ = p.recordRound(correct: true, exact: true, mode: .subtractive, dReached: 0.6,
                          currentStreak: 1, survivedInversion: true, sawInversion: true, gainedLife: false)
        _ = p.recordCompetitiveWin()
        _ = p.recordDailyPlay(today: 40)
        let copy = try JSONDecoder().decode(AchievementProgress.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(copy.unlocked, p.unlocked)
        XCTAssertEqual(copy.subtractiveCorrect, 1)
        XCTAssertEqual(copy.inversionsSurvived, 1)
        XCTAssertEqual(copy.competitiveWins, 1)
        XCTAssertEqual(copy.exactStreak, 1)
        XCTAssertEqual(copy.consecutiveDays, 1)
        XCTAssertEqual(copy.lastPlayDay, 40)
        XCTAssertTrue(copy.unlocked.contains(Achievements.designer))
    }

    func testCountedAchievementsUnlockAtTheirThresholds() {
        var p = AchievementProgress()
        for i in 1...50 {
            let out = p.recordRound(correct: true, exact: true, mode: .subtractive, dReached: 0,
                                    currentStreak: 1, survivedInversion: i <= 10,
                                    sawInversion: false, gainedLife: false)
            XCTAssertEqual(out.contains(Achievements.perfectStreak10), i == 10)
            XCTAssertEqual(out.contains(Achievements.inversionSurvivor), i == 10)
            XCTAssertEqual(out.contains(Achievements.subtractiveMaster), i == 50)
        }
        for i in 1...10 {
            XCTAssertEqual(p.recordCompetitiveWin().contains(Achievements.multiplayer10Wins), i == 10)
        }
    }

    func testNonExactCorrectBreaksThePerfectStreak() {
        var p = AchievementProgress()
        for _ in 0..<9 {
            _ = p.recordRound(correct: true, exact: true, mode: .additive, dReached: 0, currentStreak: 1,
                              survivedInversion: false, sawInversion: false, gainedLife: false)
        }
        _ = p.recordRound(correct: true, exact: false, mode: .additive, dReached: 0, currentStreak: 1,
                          survivedInversion: false, sawInversion: false, gainedLife: false)
        let out = p.recordRound(correct: true, exact: true, mode: .additive, dReached: 0, currentStreak: 1,
                                survivedInversion: false, sawInversion: false, gainedLife: false)
        XCTAssertFalse(out.contains(Achievements.perfectStreak10))
        XCTAssertEqual(p.exactStreak, 1)
    }

    func testDailyRunResetsOnAGapAndIgnoresSameDay() {
        var p = AchievementProgress()
        for d in 1...5 { _ = p.recordDailyPlay(today: d) }
        _ = p.recordDailyPlay(today: 5)
        XCTAssertEqual(p.consecutiveDays, 5, "replaying the same day doesn't extend the run")
        _ = p.recordDailyPlay(today: 8)
        XCTAssertEqual(p.consecutiveDays, 1, "a missed day restarts the run")
        for d in 9...13 { XCTAssertTrue(p.recordDailyPlay(today: d).isEmpty) }
        XCTAssertEqual(p.recordDailyPlay(today: 14), [Achievements.constantColor])
    }
}

// MARK: - Game Center identifiers (live, must never change)

final class GameCenterIdentifierPinTests: XCTestCase {
    /// These are the live vendor identifiers on app 860253889. Renaming one
    /// silently orphans every historical score / earned achievement.
    func testLeaderboardIDsArePinned() {
        XCTAssertEqual(Leaderboards.highScore, "Rankings")
        XCTAssertEqual(Leaderboards.maxDifficulty, "triadd.max.difficulty")
        XCTAssertEqual(Leaderboards.coopBestStreak, "triadd.coop.streak")
        XCTAssertEqual(Leaderboards.multiplayerWins, "triadd.global.wins")
        XCTAssertEqual(Leaderboards.paintScore, "triadd.paint.score")
        XCTAssertEqual(Leaderboards.allIDs.count, 5)
        XCTAssertEqual(Set(Leaderboards.allIDs).count, 5, "leaderboard ids are unique")
    }

    func testAchievementIDsArePinned() {
        XCTAssertEqual(Achievements.registry.map(\.id), [
            "FirstMovie", "ConstantColor", "perfect10", "ColorBlind", "Designer",
            "SpectrumSpecialist", "ExtraLife", "ColortheWorld",
            "triadd.subtractive.first", "triadd.subtractive.master", "triadd.inversion.first",
            "triadd.inversion.survivor", "triadd.difficulty.high", "triadd.difficulty.max",
            "triadd.coop.complete", "triadd.multiplayer.win", "triadd.multiplayer.tenwins",
            "triadd.streak.perfect10",
        ])
        XCTAssertEqual(Achievements.registry.filter(\.isLegacy).count, 8)
    }
}
