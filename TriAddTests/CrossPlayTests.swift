import XCTest
import TetherKit
import TriAddCore
@testable import Tri_Add

/// Invite-by-link cross-play: wire codec (shared with the web client), the pure
/// scoreboard, and seeded-round scoring.
@MainActor
final class CrossPlayTests: XCTestCase {

    // MARK: codec

    private func encode(_ m: TriAddMsg) throws -> [String: Any] {
        let d = try JSONEncoder().encode(m)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: d) as? [String: Any])
    }

    func testStartEncodesLikeTheWebHost() throws {
        let o = try encode(.start(seed: "18446744073709551615", sub: false, total: 10))
        XCTAssertEqual(o["k"] as? String, "start")
        XCTAssertEqual(o["seed"] as? String, "18446744073709551615", "u64 seeds travel as decimal strings")
        XCTAssertEqual(o["sub"] as? Bool, false)
        XCTAssertEqual(o["total"] as? Int, 10)
    }

    func testResultEncodesLikeTheWebClient() throws {
        let o = try encode(.result(index: 3, total: 540, correct: true))
        XCTAssertEqual(o["k"] as? String, "result")
        XCTAssertEqual(o["index"] as? Int, 3)
        XCTAssertEqual(o["total"] as? Int, 540)
        XCTAssertEqual(o["correct"] as? Bool, true)
    }

    func testDecodesWebMessages() throws {
        let start = Data(#"{"k":"start","seed":"1234567890123456789","sub":false,"total":10}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TriAddMsg.self, from: start),
                       .start(seed: "1234567890123456789", sub: false, total: 10))
        let res = Data(#"{"k":"result","index":9,"total":1840,"correct":false}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TriAddMsg.self, from: res),
                       .result(index: 9, total: 1840, correct: false))
    }

    func testUnknownKindIsTolerated() throws {
        let d = Data(#"{"k":"emote","x":1}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(TriAddMsg.self, from: d), .unknown("emote"))
    }

    func testMalformedMessageThrows() {
        XCTAssertThrowsError(try JSONDecoder().decode(TriAddMsg.self, from: Data(#"{"k":"start","seed":"1"}"#.utf8)))
        XCTAssertThrowsError(try JSONDecoder().decode(TriAddMsg.self, from: Data(#"{"nok":1}"#.utf8)))
    }

    func testSetupValidatesSeedAndClampsRounds() {
        XCTAssertNil(RaceSetup(seed: "abc", sub: false, total: 10))
        XCTAssertNil(RaceSetup(seed: "-5", sub: false, total: 10))
        XCTAssertNil(RaceSetup(seed: "18446744073709551616", sub: false, total: 10), "overflows u64")
        XCTAssertEqual(RaceSetup(seed: "18446744073709551615", sub: true, total: 10)?.seed, UInt64.max)
        XCTAssertEqual(RaceSetup(seed: "1", sub: false, total: 9999)?.rounds, 30)
        XCTAssertEqual(RaceSetup(seed: "1", sub: false, total: 0)?.rounds, 1)
    }

    func testRandomSetupRoundTripsThroughTheWire() throws {
        for _ in 0..<50 {
            let s = RaceSetup.random()
            guard case .start(let seed, let sub, let total) = s.message else { return XCTFail() }
            XCTAssertEqual(RaceSetup(seed: seed, sub: sub, total: total), s)
        }
    }

    // MARK: scoreboard

    private let peers = [Peer(id: 1, name: "Host"), Peer(id: 2, name: "Web"), Peer(id: 3, name: "Late")]

    func testStandingsSortByScoreThenProgress() {
        var b = RaceScoreboard(rounds: 10)
        b.apply(from: 1, index: 0, score: 100)
        b.apply(from: 2, index: 0, score: 250)
        b.apply(from: 3, index: 1, score: 100)
        let rows = b.standings(peers: peers, myId: 1, hostId: 1)
        XCTAssertEqual(rows.map(\.id), [2, 3, 1], "score desc, then rounds done, then id")
        XCTAssertEqual(rows.first { $0.id == 1 }?.isMe, true)
        XCTAssertEqual(rows.first { $0.id == 1 }?.isHost, true)
    }

    func testStaleAndOutOfRangeResultsAreIgnored() {
        var b = RaceScoreboard(rounds: 10)
        XCTAssertTrue(b.apply(from: 2, index: 4, score: 500))
        XCTAssertFalse(b.apply(from: 2, index: 3, score: 900), "going backwards is stale")
        XCTAssertFalse(b.apply(from: 2, index: 4, score: 900), "duplicate")
        XCTAssertFalse(b.apply(from: 2, index: 10, score: 900), "index past the last round")
        XCTAssertFalse(b.apply(from: 2, index: -1, score: 900))
        XCTAssertFalse(b.apply(from: 2, index: 5, score: -1))
        XCTAssertEqual(b.progress[2], RaceScoreboard.Progress(score: 500, done: 5))
        b.apply(from: 2, index: 5, score: Int.max)
        XCTAssertEqual(b.progress[2]?.score, RaceScoreboard.maxScore, "hostile score is capped")
    }

    func testFinishAndWinners() {
        var b = RaceScoreboard(rounds: 2)
        let two = [Peer(id: 1, name: "A"), Peer(id: 2, name: "B")]
        XCTAssertFalse(b.allFinished(peers: two))
        XCTAssertFalse(b.allFinished(peers: []))
        b.apply(from: 1, index: 1, score: 300)
        XCTAssertFalse(b.allFinished(peers: two))
        b.apply(from: 2, index: 1, score: 400)
        XCTAssertTrue(b.allFinished(peers: two))
        XCTAssertEqual(b.winners(peers: two), [2])
        b.apply(from: 1, index: 1, score: 300) // no-op
        var tie = RaceScoreboard(rounds: 1)
        tie.apply(from: 1, index: 0, score: 100); tie.apply(from: 2, index: 0, score: 100)
        XCTAssertEqual(tie.winners(peers: two), [1, 2])
        XCTAssertEqual(RaceScoreboard(rounds: 1).winners(peers: two), [], "nobody scored")
    }

    func testDisconnectedPlayerNoLongerBlocksFinish() {
        var b = RaceScoreboard(rounds: 1)
        b.apply(from: 1, index: 0, score: 10)
        XCTAssertFalse(b.allFinished(peers: peers))
        b.prune(keeping: [1, 2])
        XCTAssertNil(b.progress[3])
        XCTAssertFalse(b.allFinished(peers: Array(peers.prefix(2))))
        XCTAssertTrue(b.allFinished(peers: [peers[0]]), "the other guest left; I'm the last one")
    }

    func testRekeyKeepsMyProgressAcrossReconnect() {
        var b = RaceScoreboard(rounds: 10)
        b.apply(from: 4, index: 2, score: 321)
        b.rekey(from: 4, to: 7)
        XCTAssertNil(b.progress[4])
        XCTAssertEqual(b.progress[7]?.score, 321)
        b.rekey(from: 99, to: 100) // unknown id: no-op
        XCTAssertEqual(b.progress.count, 1)
    }

    // MARK: scoring on the seeded rounds

    func testJudgeScoresLikeTheWebFormula() {
        let setup = RaceSetup(seed: 12345)
        let state = CrossPlayModel.matchState(for: setup)
        let round = MatchEngine.round(for: state, index: 0)
        let pair = round.solutionPair
        let ok = CrossPlayModel.judge(round: round, pair: pair.a, pair.b, streak: 0)
        XCTAssertTrue(ok.correct)
        // award_points(exact, d, streak): 100 × (1+2d) × (1+0.1·min(streak,10)) × (exact ? 1.25 : 1)
        let expected = Int((100.0 * (1 + round.d * 2) * 1.0 * (ok.exact ? 1.25 : 1.0)).rounded())
        XCTAssertEqual(ok.points, expected)
        let streaked = CrossPlayModel.judge(round: round, pair: pair.a, pair.b, streak: 4)
        XCTAssertGreaterThan(streaked.points, ok.points, "streak multiplier applies from the prior streak")
        // A wrong pair scores nothing.
        let wrong = (0..<3).flatMap { i in (0..<3).map { (i, $0) } }
            .first { $0.0 != $0.1 && !round.isSolvedBy($0.0, $0.1) }!
        XCTAssertEqual(CrossPlayModel.judge(round: round, pair: wrong.0, wrong.1, streak: 3),
                       .init(correct: false, exact: false, points: 0))
    }

    func testSameSeedGivesTheSameRoundsEverywhere() {
        let a = CrossPlayModel.matchState(for: RaceSetup(seed: 987654321))
        let b = CrossPlayModel.matchState(for: RaceSetup(seed: 987654321))
        for i in 0..<10 {
            XCTAssertEqual(MatchEngine.round(for: a, index: i), MatchEngine.round(for: b, index: i))
        }
    }

    // MARK: model guards

    func testOnlyTheHostCanStartAndResultsNeedARace() {
        let model = CrossPlayModel(displayName: "Tester", baseURL: URL(string: "http://localhost:1")!)
        model.handle(from: 1, .start(seed: "42", sub: false, total: 10))
        XCTAssertEqual(model.phase, .lobby, "no host known yet, so the start is ignored")
        model.handle(from: 2, .result(index: 0, total: 100, correct: true))
        XCTAssertTrue(model.board.progress.isEmpty, "results before a race are dropped")
        model.hostStart()
        XCTAssertEqual(model.phase, .lobby, "not connected, not host")
    }

    func testDisplayNameIsTrimmedAndNeverEmpty() {
        XCTAssertEqual(CrossPlayModel.cleanName("  Blaine  "), "Blaine")
        XCTAssertEqual(CrossPlayModel.cleanName(String(repeating: "x", count: 40)).count, 16)
        XCTAssertFalse(CrossPlayModel.cleanName("   ").isEmpty)
    }

    func testRelayURLComesFromInfoPlist() {
        XCTAssertEqual(CrossPlayModel.relayURL().host, "tether-relay.wemiller.workers.dev")
    }
}
