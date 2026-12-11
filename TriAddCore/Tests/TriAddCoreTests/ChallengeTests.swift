import XCTest
@testable import TriAddCore

final class ChallengeTests: XCTestCase {

    func testCatalogHasUniqueIDsAndSensibleShape() {
        let ids = ChallengeCatalog.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Set(ids), ["precision", "painter", "gauntlet"])
        for def in ChallengeCatalog.all {
            XCTAssertEqual(def.roundCount, 20)
            XCTAssertTrue((0...1).contains(def.startD) && (0...1).contains(def.endD))
            XCTAssertLessThan(def.startD, def.endD, "a challenge ramps up")
            XCTAssertEqual(ChallengeCatalog.definition(id: def.id), def)
        }
        XCTAssertNil(ChallengeCatalog.definition(id: "nope"))
    }

    func testRoundsAreDeterministicAndIndependent() {
        for def in ChallengeCatalog.all {
            XCTAssertEqual(def.rounds, def.rounds, "same definition, same boards")
            // Round 7 does not depend on having generated 0...6 first.
            XCTAssertEqual(def.round(at: 7), def.rounds[7])
        }
        // Different packs are genuinely different puzzles.
        XCTAssertNotEqual(ChallengeCatalog.precision.round(at: 0).target,
                          ChallengeCatalog.painter.round(at: 0).target)
    }

    func testEveryRoundHasExactlyOneSolution() {
        for def in ChallengeCatalog.all {
            for round in def.rounds {
                XCTAssertEqual(round.mode, def.mode(at: round.index))
                XCTAssertEqual(round.bubbles.count, 3)
                var solving = 0
                for a in 0..<3 { for b in (a + 1)..<3 where round.isSolvedBy(a, b) { solving += 1 } }
                XCTAssertEqual(solving, 1, "\(def.id) round \(round.index)")
                XCTAssertTrue(round.isSolvedBy(round.solutionPair.a, round.solutionPair.b))
            }
        }
    }

    func testModePatternAndInversionFlag() {
        let g = ChallengeCatalog.gauntlet
        XCTAssertEqual(g.mode(at: 0), .additive)
        XCTAssertEqual(g.mode(at: 1), .subtractive)
        XCTAssertEqual(g.mode(at: 2), .additive)
        XCTAssertFalse(g.round(at: 0).isInversionRound)
        XCTAssertTrue(g.round(at: 1).isInversionRound)
        XCTAssertFalse(ChallengeCatalog.painter.round(at: 5).isInversionRound)
        XCTAssertEqual(Set(ChallengeCatalog.painter.rounds.map(\.mode)), [.subtractive])
    }

    func testDifficultyRamp() {
        let p = ChallengeCatalog.precision
        XCTAssertEqual(p.difficulty(at: 0), p.startD, accuracy: 1e-9)
        XCTAssertEqual(p.difficulty(at: p.roundCount - 1), p.endD, accuracy: 1e-9)
        XCTAssertEqual(p.difficulty(at: -4), p.startD, accuracy: 1e-9)
        XCTAssertEqual(p.difficulty(at: 999), p.endD, accuracy: 1e-9)
        for i in 1..<p.roundCount { XCTAssertGreaterThan(p.difficulty(at: i), p.difficulty(at: i - 1)) }
        let one = ChallengeDefinition(id: "one", seed: 1, roundCount: 1, startD: 0.3, endD: 0.9, modePattern: [.additive])
        XCTAssertEqual(one.difficulty(at: 0), 0.3, accuracy: 1e-9)
    }

    func testPerfectRunScoresAndStars() {
        var run = ChallengeRun(ChallengeCatalog.painter)
        while let round = run.current {
            XCTAssertTrue(run.submit(pair: round.solutionPair))
        }
        XCTAssertTrue(run.isFinished)
        XCTAssertNil(run.current)
        XCTAssertEqual(run.correct, 20)
        XCTAssertGreaterThanOrEqual(run.score, 20 * ChallengeRun.pointsPerCorrect)
        XCTAssertEqual(run.score, 20 * ChallengeRun.pointsPerCorrect + run.exact * ChallengeRun.exactBonus)
        XCTAssertEqual(run.result.stars, 3)
        // Submitting after the end is a harmless no-op.
        XCTAssertFalse(run.submit(pair: BubblePair(0, 1)))
        XCTAssertEqual(run.correct, 20)
    }

    func testMissesCostTheRoundNotTheRun() {
        var run = ChallengeRun(ChallengeCatalog.precision)
        var misses = 0
        while let round = run.current {
            if round.index % 2 == 0 {
                // Pick a pair that is certainly wrong.
                let wrong = [BubblePair(0, 1), BubblePair(0, 2), BubblePair(1, 2)]
                    .first { !round.isSolvedBy($0.a, $0.b) }!
                XCTAssertFalse(run.submit(pair: wrong)); misses += 1
            } else {
                XCTAssertTrue(run.submit(pair: round.solutionPair))
            }
        }
        XCTAssertEqual(misses, 10)
        XCTAssertEqual(run.index, 20, "the run always goes the distance")
        XCTAssertEqual(run.correct, 10)
        XCTAssertEqual(run.result.stars, 0)
    }

    func testStarThresholds() {
        func stars(_ c: Int) -> Int { ChallengeResult(challengeID: "x", correct: c, exact: 0, roundCount: 20, score: 0).stars }
        XCTAssertEqual(stars(0), 0); XCTAssertEqual(stars(11), 0)
        XCTAssertEqual(stars(12), 1); XCTAssertEqual(stars(15), 1)
        XCTAssertEqual(stars(16), 2); XCTAssertEqual(stars(18), 2)
        XCTAssertEqual(stars(19), 3); XCTAssertEqual(stars(20), 3)
        XCTAssertEqual(ChallengeResult(challengeID: "x", correct: 0, exact: 0, roundCount: 0, score: 0).stars, 0)
    }

    func testBestsKeepTheHighestScoreAndRoundTrip() throws {
        var bests = ChallengeBests()
        let low = ChallengeResult(challengeID: "precision", correct: 10, exact: 1, roundCount: 20, score: 1050)
        let high = ChallengeResult(challengeID: "precision", correct: 15, exact: 2, roundCount: 20, score: 1600)
        XCTAssertNil(bests.best(for: "precision"))
        XCTAssertTrue(bests.record(low))
        XCTAssertTrue(bests.record(high))
        XCTAssertFalse(bests.record(low), "a worse run never replaces a best")
        XCTAssertFalse(bests.record(high), "a tie keeps the earlier record")
        XCTAssertEqual(bests.best(for: "precision"), high)
        XCTAssertNil(bests.best(for: "painter"))
        let decoded = try JSONDecoder().decode(ChallengeBests.self, from: JSONEncoder().encode(bests))
        XCTAssertEqual(decoded, bests)
    }
}
