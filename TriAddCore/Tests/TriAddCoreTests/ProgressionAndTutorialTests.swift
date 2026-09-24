import XCTest
@testable import TriAddCore

/// Hermetic tests for the weakest-covered Core modules: the tutorial script
/// (was 0%), the feedback-event/life-reason surface (was 0%), MixMode's
/// presentation props (25%), achievement progression (49%), and MatchState's
/// backward-compatible decoding (56%).
final class ProgressionAndTutorialTests: XCTestCase {

    // MARK: - Tutorial script

    func testTutorialScriptIsDeterministicAndSolvable() {
        let a = TutorialScript.steps()
        let b = TutorialScript.steps()
        XCTAssertEqual(a, b, "Fixed seeds: the tutorial must play identically every time")
        XCTAssertEqual(a.map(\.id), Array(0..<a.count), "ids are ordered and gapless")
        XCTAssertEqual(a.first?.phase, .welcome)
        XCTAssertEqual(a.last?.phase, .done)
        XCTAssertEqual(a.last?.action, .tapToContinue)

        let practice = a.filter { $0.action == .solveRound }
        XCTAssertEqual(practice.count, 3, "additive, subtractive, inversion practice")
        for step in practice {
            guard let round = step.demoRound else {
                return XCTFail("solveRound step \(step.id) needs a demo round")
            }
            XCTAssertEqual(round.bubbles.count, 3)
            let pair = round.solutionPair
            XCTAssertTrue((0..<3).contains(pair.a) && (0..<3).contains(pair.b) && pair.a != pair.b)
            XCTAssertTrue(
                MixEngine.isCorrect(
                    round.bubbles[pair.a].color, round.bubbles[pair.b].color,
                    target: round.target, mode: round.mode, step: round.step),
                "Demo round \(step.id)'s advertised solution must actually solve it"
            )
        }
        // The inversion practice round is flagged as such.
        XCTAssertTrue(practice.last!.demoRound!.isInversionRound)
    }

    // MARK: - Feedback surface

    func testLifeGainReasonHeadlinesAreUniqueAndNonEmpty() {
        let headlines = LifeGainReason.allCases.map(\.headline)
        XCTAssertEqual(Set(headlines).count, headlines.count, "No duplicate celebration copy")
        XCTAssertFalse(headlines.contains(where: \.isEmpty))
        XCTAssertEqual(LifeGainReason.streak5.headline, "5 in a row!")
    }

    func testMixModePresentationAndInversionIsInvolution() {
        XCTAssertEqual(MixMode.additive.startColor, .black)
        XCTAssertEqual(MixMode.subtractive.startColor, .white)
        XCTAssertEqual(MixMode.additive.inverted, .subtractive)
        XCTAssertEqual(MixMode.subtractive.inverted, .additive)
        for mode in MixMode.allCases {
            XCTAssertEqual(mode.inverted.inverted, mode)
            XCTAssertFalse(mode.shortLabel.isEmpty)
            XCTAssertFalse(mode.displayName.isEmpty)
        }
        XCTAssertNotEqual(MixMode.additive.shortLabel, MixMode.subtractive.shortLabel)
    }

    // MARK: - Achievements

    func testEveryAchievementHasCatalogCopy() {
        // The Settings list shows localizedTitle/localizedDetail; a registry
        // entry whose English text is missing from the package catalog would
        // silently render English in every language.
        for ach in Achievements.registry {
            XCTAssertFalse(ach.localizedTitle.isEmpty, ach.id)
            XCTAssertFalse(ach.localizedDetail.isEmpty, ach.id)
            for lang in ["de", "ja", "zh-Hans"] {
                guard let path = Achievement.resourceBundle.path(forResource: lang, ofType: "lproj"),
                      let bundle = Bundle(path: path) else {
                    return XCTFail("no \(lang).lproj in the TriAddCore bundle")
                }
                let t = bundle.localizedString(forKey: ach.title, value: "\u{1}", table: nil)
                let d = bundle.localizedString(forKey: ach.detail, value: "\u{1}", table: nil)
                XCTAssertNotEqual(t, "\u{1}", "\(lang) missing title for \(ach.id)")
                XCTAssertNotEqual(d, "\u{1}", "\(lang) missing detail for \(ach.id)")
            }
        }
    }

    func testAchievementRegistryIdsAreUniqueAndProgressUnlocks() {
        let ids = Achievements.registry.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "Vendor identifiers must be unique")
        XCTAssertEqual(ids.count, 18)

        var p = AchievementProgress()

        // First correct subtractive round: firstMove + firstSubtractive, once.
        var out = p.recordRound(correct: true, exact: true, mode: .subtractive,
                                dReached: 0.1, currentStreak: 1,
                                survivedInversion: false, sawInversion: false,
                                gainedLife: false)
        XCTAssertEqual(Set(out), [Achievements.firstMove, Achievements.firstSubtractive])
        out = p.recordRound(correct: true, exact: true, mode: .subtractive,
                            dReached: 0.1, currentStreak: 2,
                            survivedInversion: false, sawInversion: false,
                            gainedLife: false)
        XCTAssertTrue(out.isEmpty, "Already-unlocked ids never re-report")

        // Three misses in a row: Color Blind.
        for i in 0..<3 {
            out = p.recordRound(correct: false, exact: false, mode: .additive,
                                dReached: 0.1, currentStreak: 0,
                                survivedInversion: false, sawInversion: false,
                                gainedLife: false)
            XCTAssertEqual(out.contains(Achievements.colorBlind), i == 2)
        }
        XCTAssertEqual(p.exactStreak, 0, "Misses reset the perfect streak")

        // Difficulty thresholds unlock cumulatively at max difficulty.
        out = p.recordRound(correct: true, exact: false, mode: .additive,
                            dReached: 1.0, currentStreak: 10,
                            survivedInversion: true, sawInversion: true,
                            gainedLife: true)
        for id in [Achievements.perfect10, Achievements.designer,
                   Achievements.spectrumSpecialist, Achievements.highDifficulty,
                   Achievements.maxDifficulty, Achievements.firstInversion,
                   Achievements.extraLife] {
            XCTAssertTrue(out.contains(id), "expected \(id) in \(out)")
        }

        // Daily-run + share + multiplayer one-shots.
        XCTAssertTrue(p.recordShare().contains(Achievements.colorTheWorld))
        XCTAssertTrue(p.recordCoopComplete().contains(Achievements.coopComplete))
        XCTAssertTrue(p.recordCompetitiveWin().contains(Achievements.multiplayerWin))
        for day in 1...6 { _ = p.recordDailyPlay(today: day) }
        XCTAssertTrue(p.recordDailyPlay(today: 7).contains(Achievements.constantColor),
                      "7 consecutive days unlock Constant Color")
    }

    // MARK: - MatchState decoding compatibility

    func testMatchStateClampsRoundsAndDecodesLegacyPayload() throws {
        let p1 = PlayerProgress(slot: .one, displayName: "Ada")
        let p2 = PlayerProgress(slot: .two, displayName: "Brendan")
        let state = MatchState(mode: .competitive, seed: 99, totalRounds: 500, p1: p1, p2: p2)
        XCTAssertEqual(state.totalRounds, 30, "Round count clamps to 1...30")
        XCTAssertEqual(MatchState(mode: .coop, seed: 1, totalRounds: 0, p1: p1, p2: p2).totalRounds, 1)
        XCTAssertEqual(state.progress(for: .one).displayName, "Ada")
        XCTAssertEqual(state.progress(for: .two).displayName, "Brendan")
        XCTAssertEqual(PlayerSlot.one.opponent, .two)

        // A payload missing every decodeIfPresent key (older app versions)
        // must decode with safe defaults rather than fail the match.
        let full = try JSONEncoder().encode(state)
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: full) as? [String: Any])
        for legacyMissing in ["baseMode", "currentTurn", "turnCounter", "sharedStreak",
                              "sharedStreakBroken", "resultsP1", "resultsP2", "outcome",
                              "rematchInvite", "rematchDeclined"] {
            dict.removeValue(forKey: legacyMissing)
        }
        let stripped = try JSONSerialization.data(withJSONObject: dict)
        let decoded = try JSONDecoder().decode(MatchState.self, from: stripped)
        XCTAssertEqual(decoded.baseMode, .additive)
        XCTAssertEqual(decoded.currentTurn, .one)
        XCTAssertEqual(decoded.outcome, .inProgress)
        XCTAssertTrue(decoded.resultsP1.isEmpty)
        XCTAssertFalse(decoded.rematchInvite)
        XCTAssertEqual(decoded.id, state.id)
    }
}
