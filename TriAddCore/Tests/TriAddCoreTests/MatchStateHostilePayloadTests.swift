import XCTest
@testable import TriAddCore

/// An iMessage bubble is attacker-controlled: decoded integers must be clamped so
/// they can never reach unchecked Int arithmetic in MatchEngine and trap.
final class MatchStateHostilePayloadTests: XCTestCase {
    func testHostileCountersAreClampedOnDecode() throws {
        let id = UUID().uuidString
        let big = Int.max
        let player = { (slot: String) in
            "{\"slot\":\"\(slot)\",\"displayName\":\"\(String(repeating: "x", count: 5000))\",\"roundsCompleted\":\(big),\"correctCount\":-5,\"score\":\(big),\"stillAlive\":true}"
        }
        let json = """
        {"id":"\(id)","mode":"competitive","seed":1,"totalRounds":8,"turnCounter":\(big),
         "p1":\(player("one")),"p2":\(player("two")),"sharedStreak":\(big),
         "resultsP1":[{"roundIndex":\(big),"correct":true,"exact":true,"scoreAwarded":\(big)}]}
        """
        let m = try JSONDecoder().decode(MatchState.self, from: Data(json.utf8))
        XCTAssertLessThanOrEqual(m.p1.roundsCompleted, 30)
        XCTAssertEqual(m.p1.correctCount, 0)
        XCTAssertLessThanOrEqual(m.p1.score, PlayerProgress.maxScore)
        XCTAssertEqual(m.p1.displayName.count, PlayerProgress.maxNameLength)
        XCTAssertLessThanOrEqual(m.turnCounter, 1_000)
        XCTAssertLessThanOrEqual(m.sharedStreak, 1_000)
        XCTAssertLessThanOrEqual(m.resultsP1[0].scoreAwarded, RoundResultLite.maxScoreAwarded)
        // Must not trap: sums and applies a further turn.
        _ = m.p1.roundsCompleted + m.p2.roundsCompleted
        _ = MatchEngine.apply(RoundResultLite(roundIndex: 0, correct: true, exact: false, scoreAwarded: 100),
                              by: .one, to: m)
    }

    func testOversizedResultArrayIsTruncated() throws {
        let one = "{\"roundIndex\":0,\"correct\":true,\"exact\":false,\"scoreAwarded\":10}"
        let arr = Array(repeating: one, count: 500).joined(separator: ",")
        let p = { (s: String) in "{\"slot\":\"\(s)\",\"displayName\":\"a\",\"roundsCompleted\":0,\"correctCount\":0,\"score\":0,\"stillAlive\":true}" }
        let json = "{\"id\":\"\(UUID().uuidString)\",\"mode\":\"competitive\",\"seed\":1,\"totalRounds\":8,\"p1\":\(p("one")),\"p2\":\(p("two")),\"resultsP1\":[\(arr)]}"
        let m = try JSONDecoder().decode(MatchState.self, from: Data(json.utf8))
        XCTAssertEqual(m.resultsP1.count, 30)
    }
}
