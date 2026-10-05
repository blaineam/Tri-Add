import XCTest
import TriAddCore
@testable import Tri_Add

/// Records everything `GameStore` forwards to Game Center.
@MainActor
final class FakeReporter: GameCenterReporting {
    var achievementCalls: [[String]] = []
    var scores: [(leaderboard: String, score: Int)] = []
    var reportedAchievements: [String] { achievementCalls.flatMap { $0 } }

    func report(achievements ids: [String]) { achievementCalls.append(ids) }
    func report(score: Int, leaderboard: String) { scores.append((leaderboard, score)) }
}

/// Persistent meta-progression (App Group defaults) + Game Center forwarding.
/// Each test runs against its own throwaway defaults domains.
@MainActor
final class GameStoreTests: XCTestCase {

    private func makeStore(_ shared: UserDefaults? = nil,
                           standard: UserDefaults? = nil) -> (GameStore, UserDefaults, UserDefaults) {
        let s = shared ?? makeIsolatedDefaults()
        let std = standard ?? makeIsolatedDefaults()
        return (GameStore(defaults: s, standard: std), s, std)
    }

    private func result(correct: Bool, exact: Bool = false) -> RoundResult {
        RoundResult(roundID: UUID(), correct: correct, exact: exact,
                    chosen: BubblePair(0, 1), elapsed: 0, scoreAwarded: correct ? 100 : 0)
    }

    // MARK: Persistence

    func testFreshStoreStartsEmpty() {
        let (store, _, _) = makeStore()
        XCTAssertEqual(store.bestScore, 0)
        XCTAssertEqual(store.bestLevel, 0)
        XCTAssertEqual(store.maxDifficulty, 0)
        XCTAssertEqual(store.lumens, 0)
        XCTAssertFalse(store.tutorialDone)
        XCTAssertFalse(store.didJustSetPersonalBest)
        XCTAssertTrue(store.achievements.unlocked.isEmpty)
    }

    func testGameOverOnlyRaisesBestsAndFlagsANewPersonalBest() {
        let (store, shared, _) = makeStore()
        store.commitGameOver(finalScore: 1_500, level: 12, maxD: 0.4)
        XCTAssertTrue(store.didJustSetPersonalBest)
        XCTAssertEqual(shared.integer(forKey: SharedDefaults.kBestScore), 1_500)
        XCTAssertEqual(shared.integer(forKey: SharedDefaults.kBestLevel), 12)
        XCTAssertEqual(shared.double(forKey: SharedDefaults.kMaxDifficulty), 0.4, accuracy: 1e-12)

        // A worse game never overwrites, and is not a personal best.
        store.commitGameOver(finalScore: 900, level: 7, maxD: 0.2)
        XCTAssertFalse(store.didJustSetPersonalBest, "a plain game over must not prompt for a review")
        XCTAssertEqual(store.bestScore, 1_500)
        XCTAssertEqual(store.bestLevel, 12)
        XCTAssertEqual(store.maxDifficulty, 0.4, accuracy: 1e-12)
        XCTAssertEqual(shared.integer(forKey: SharedDefaults.kBestScore), 1_500)

        // Equal score is not a new best either.
        store.commitGameOver(finalScore: 1_500, level: 13, maxD: 0.1)
        XCTAssertFalse(store.didJustSetPersonalBest)
        XCTAssertEqual(store.bestLevel, 13, "each best is tracked independently")
        XCTAssertEqual(store.maxDifficulty, 0.4, accuracy: 1e-12)
    }

    func testNewInstanceReloadsEverythingFromTheSameDefaults() {
        let shared = makeIsolatedDefaults(), std = makeIsolatedDefaults()
        let first = GameStore(defaults: shared, standard: std)
        first.commitGameOver(finalScore: 4_200, level: 31, maxD: 0.66)
        first.addLumens(25)
        first.markTutorialDone()
        first.recordShare()

        let second = GameStore(defaults: shared, standard: std)
        XCTAssertEqual(second.bestScore, 4_200)
        XCTAssertEqual(second.bestLevel, 31)
        XCTAssertEqual(second.maxDifficulty, 0.66, accuracy: 1e-12)
        XCTAssertEqual(second.lumens, 25)
        XCTAssertTrue(second.tutorialDone)
        XCTAssertEqual(second.achievements.unlocked, [Achievements.colorTheWorld])
    }

    func testTutorialDoneIsDualWrittenAndReadFromEitherStore() {
        let (store, shared, std) = makeStore()
        store.markTutorialDone()
        XCTAssertTrue(store.tutorialDone)
        XCTAssertTrue(shared.bool(forKey: SharedDefaults.kTutorialDone))
        XCTAssertTrue(std.bool(forKey: SharedDefaults.kTutorialDone))

        // App Group not yet persisting: the standard safety net alone suffices.
        let onlyStd = makeIsolatedDefaults()
        onlyStd.set(true, forKey: SharedDefaults.kTutorialDone)
        XCTAssertTrue(GameStore(defaults: makeIsolatedDefaults(), standard: onlyStd).tutorialDone)
        // …and the shared flag alone suffices too.
        let onlyShared = makeIsolatedDefaults()
        onlyShared.set(true, forKey: SharedDefaults.kTutorialDone)
        XCTAssertTrue(GameStore(defaults: onlyShared, standard: makeIsolatedDefaults()).tutorialDone)
    }

    func testAchievementProgressPersistsAsJSONAndCorruptBlobFallsBack() throws {
        let (store, shared, std) = makeStore()
        store.recordRound(result: result(correct: true, exact: true), mode: .subtractive, dReached: 0.55,
                          streak: 1, survivedInversion: false, sawInversion: false, gainedLife: false)
        let blob = try XCTUnwrap(shared.data(forKey: SharedDefaults.kAchievementProgress))
        let decoded = try JSONDecoder().decode(AchievementProgress.self, from: blob)
        XCTAssertEqual(decoded.unlocked, [Achievements.firstMove, Achievements.firstSubtractive,
                                          Achievements.designer])
        XCTAssertEqual(decoded.subtractiveCorrect, 1)
        XCTAssertEqual(GameStore(defaults: shared, standard: std).achievements.unlocked, decoded.unlocked)

        shared.set(Data("not json".utf8), forKey: SharedDefaults.kAchievementProgress)
        let recovered = GameStore(defaults: shared, standard: std)
        XCTAssertTrue(recovered.achievements.unlocked.isEmpty, "corrupt data falls back to empty progress")
    }

    func testLumensFloorAtZeroAndPersist() {
        let (store, shared, _) = makeStore()
        store.addLumens(10)
        store.addLumens(-25)
        XCTAssertEqual(store.lumens, 0)
        XCTAssertEqual(shared.integer(forKey: SharedDefaults.kLumens), 0)
        store.addLumens(7)
        XCTAssertEqual(shared.integer(forKey: SharedDefaults.kLumens), 7)
    }

    func testDailyPlayIsRecordedForToday() throws {
        let (store, shared, _) = makeStore()
        store.recordDailyPlay()
        let blob = try XCTUnwrap(shared.data(forKey: SharedDefaults.kAchievementProgress))
        let p = try JSONDecoder().decode(AchievementProgress.self, from: blob)
        XCTAssertEqual(p.lastPlayDay, GameSession.dayNumber())
        XCTAssertEqual(p.consecutiveDays, 1)
    }

    func testDefaultInitReadsTheResolvedAppGroupStore() {
        // The production initializer must be wired to SharedDefaults.resolved
        // (the store the watch + iMessage targets also read).
        let store = GameStore()
        let d = SharedDefaults.resolved
        XCTAssertEqual(store.bestScore, d.integer(forKey: SharedDefaults.kBestScore))
        XCTAssertEqual(store.bestLevel, d.integer(forKey: SharedDefaults.kBestLevel))
        XCTAssertEqual(store.lumens, d.integer(forKey: SharedDefaults.kLumens))
    }

    // MARK: Game Center reporting

    func testClassicGameOverReportsLevelToRankingsAndScaledMaxDifficulty() {
        let (store, _, _) = makeStore()
        let fake = FakeReporter()
        store.reporter = fake
        store.commitGameOver(finalScore: 2_000, level: 18, maxD: 0.4567)
        XCTAssertEqual(fake.scores.map(\.leaderboard), ["Rankings", "triadd.max.difficulty"])
        XCTAssertEqual(fake.scores.map(\.score), [18, 456], "level (legacy board) + maxD×1000")
        // Even a non-best game reports (Game Center keeps the best itself).
        store.commitGameOver(finalScore: 10, level: 2, maxD: 0.01)
        XCTAssertEqual(fake.scores.count, 4)
    }

    func testPaintOnlyGameOverReportsOnlyToThePaintBoard() {
        let (store, _, _) = makeStore()
        let fake = FakeReporter()
        store.reporter = fake
        store.commitGameOver(finalScore: 2_000, level: 22, maxD: 0.9, paintOnly: true)
        XCTAssertEqual(fake.scores.count, 1)
        XCTAssertEqual(fake.scores.first?.leaderboard, Leaderboards.paintScore)
        XCTAssertEqual(fake.scores.first?.score, 22)
        XCTAssertEqual(store.bestScore, 2_000, "paint games still count toward the personal best")
    }

    func testRoundRecordingForwardsOnlyNewlyUnlockedAchievements() {
        let (store, _, _) = makeStore()
        let fake = FakeReporter()
        store.reporter = fake
        store.recordRound(result: result(correct: true), mode: .additive, dReached: 0.1, streak: 1,
                          survivedInversion: false, sawInversion: true, gainedLife: true)
        XCTAssertEqual(Set(fake.reportedAchievements),
                       [Achievements.firstMove, Achievements.firstInversion, Achievements.extraLife])
        store.recordRound(result: result(correct: true), mode: .additive, dReached: 0.1, streak: 2,
                          survivedInversion: false, sawInversion: true, gainedLife: true)
        XCTAssertEqual(fake.achievementCalls.last, [], "already-unlocked ids are never re-reported")

        for _ in 0..<3 {
            store.recordRound(result: result(correct: false), mode: .additive, dReached: 0.1, streak: 0,
                              survivedInversion: false, sawInversion: false, gainedLife: false)
        }
        XCTAssertEqual(fake.achievementCalls.last, [Achievements.colorBlind])
        store.recordShare()
        XCTAssertEqual(fake.achievementCalls.last, [Achievements.colorTheWorld])
    }

    func testMatchCompletionRecordsWinsAndCoopStreaks() {
        let (store, _, _) = makeStore()
        let fake = FakeReporter()
        store.reporter = fake
        var versus = MatchState(mode: .competitive, seed: 1, totalRounds: 1,
                                p1: PlayerProgress(slot: .one, displayName: "A"),
                                p2: PlayerProgress(slot: .two, displayName: "B"))
        versus.outcome = .player2Won

        store.recordMatchCompletion(versus, localSlot: .one)   // we lost
        XCTAssertTrue(fake.scores.isEmpty)
        XCTAssertEqual(store.achievements.competitiveWins, 0)

        store.recordMatchCompletion(versus, localSlot: .two)   // we won
        XCTAssertEqual(store.achievements.competitiveWins, 1)
        XCTAssertEqual(fake.reportedAchievements, [Achievements.multiplayerWin])
        XCTAssertEqual(fake.scores.map(\.leaderboard), [Leaderboards.multiplayerWins])

        var coop = MatchState(mode: .coop, seed: 1, totalRounds: 6,
                              p1: PlayerProgress(slot: .one, displayName: "A"),
                              p2: PlayerProgress(slot: .two, displayName: "B"))
        coop.sharedStreak = 6
        coop.outcome = .coopSucceeded
        store.recordMatchCompletion(coop, localSlot: .two)
        XCTAssertTrue(store.achievements.unlocked.contains(Achievements.coopComplete))
        XCTAssertEqual(fake.scores.last?.leaderboard, Leaderboards.coopBestStreak)
        XCTAssertEqual(fake.scores.last?.score, 6)

        coop.outcome = .coopFailed
        coop.sharedStreak = 2
        let before = fake.achievementCalls.count
        store.recordMatchCompletion(coop, localSlot: .one)
        XCTAssertEqual(fake.achievementCalls.count, before, "a failed co-op unlocks nothing")
        XCTAssertEqual(fake.scores.last?.score, 2, "…but its streak still posts to the co-op board")
    }
}
