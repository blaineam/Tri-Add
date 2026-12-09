import XCTest
import TriAddCore
@testable import Tri_Add

/// iMessage anti-cheat: monotonic per-match progress, rewind rejection,
/// pending-turn re-send storage and turn-ownership gating. Runs against an
/// isolated defaults domain via `IMessageMatchBridge.storeOverride`.
final class IMessageMatchBridgeTests: XCTestCase {

    private func useIsolatedStore() {
        IMessageMatchBridge.storeOverride = makeIsolatedDefaults()
        addTeardownBlock { IMessageMatchBridge.storeOverride = nil }
    }

    private func match(_ mode: MatchMode = .competitive, rounds: Int = 3,
                       id: UUID = UUID()) -> MatchState {
        MatchState(id: id, mode: mode, seed: 42, totalRounds: rounds,
                   p1: PlayerProgress(slot: .one, displayName: "You"),
                   p2: PlayerProgress(slot: .two, displayName: "Friend"))
    }

    private func play(_ m: MatchState, _ slot: PlayerSlot, correct: Bool = true) -> MatchState {
        MatchEngine.apply(RoundResultLite(roundIndex: m.progress(for: slot).roundsCompleted,
                                          correct: correct, exact: false,
                                          scoreAwarded: correct ? 100 : 0),
                          by: slot, to: m)
    }

    // MARK: Progress + rewind protection

    func testProgressCountsRoundsAcrossBothPlayers() {
        var m = match()
        XCTAssertEqual(IMessageMatchBridge.progress(in: m), 0)
        m = play(m, .one); m = play(m, .two); m = play(m, .one)
        XCTAssertEqual(IMessageMatchBridge.progress(in: m), 3)
    }

    func testIncomingWithNoSnapshotIsTrusted() {
        useIsolatedStore()
        let m = play(match(), .one)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(m), m)
    }

    func testReplayedOlderBubbleIsReplacedByTheNewestSnapshot() {
        useIsolatedStore()
        let t0 = match()
        let t1 = play(t0, .one)
        let t2 = play(t1, .two)
        let t3 = play(t2, .one)
        IMessageMatchBridge.recordMatchProgress(t3)

        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(t1), t3,
                       "a deleted-and-reopened older bubble must not rewind the match")
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(t0), t3)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(t3), t3, "equal progress is accepted")
        let t4 = play(t3, .two)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(t4), t4, "a genuine forward step is accepted")
    }

    func testRecordedProgressOnlyEverIncreases() {
        useIsolatedStore()
        let t1 = play(match(), .one)
        let t2 = play(t1, .two)
        IMessageMatchBridge.recordMatchProgress(t2)
        IMessageMatchBridge.recordMatchProgress(t1)   // stale — must be ignored
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(t1), t2,
                       "recording an older state must not lower the high-water mark or replace the snapshot")
    }

    func testProgressIsTrackedPerMatch() {
        useIsolatedStore()
        let a = play(play(match(), .one), .two)
        let b = match()
        IMessageMatchBridge.recordMatchProgress(a)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(b), b,
                       "another match's progress must not affect this one")
        let b1 = play(b, .one)
        IMessageMatchBridge.recordMatchProgress(b1)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(b), b1)
        XCTAssertEqual(IMessageMatchBridge.resolveIncomingMatch(a), a)
    }

    // MARK: Pending outgoing turn

    func testPendingTurnSaveLoadClear() {
        useIsolatedStore()
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
        let m = play(match(.coop), .one)
        IMessageMatchBridge.savePendingTurn(m)
        XCTAssertEqual(IMessageMatchBridge.loadPendingTurn(), m)
        let newer = play(m, .two)
        IMessageMatchBridge.savePendingTurn(newer)
        XCTAssertEqual(IMessageMatchBridge.loadPendingTurn(), newer, "only the latest pending turn is kept")
        IMessageMatchBridge.clearPendingTurn()
        XCTAssertNil(IMessageMatchBridge.loadPendingTurn())
    }

    // MARK: Turn ownership

    func testIsLocalTurnGating() {
        var m = match(rounds: 2)
        XCTAssertTrue(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .one))
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .two), "not your turn")
        m = play(m, .one)
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .one), "can't take two turns")
        XCTAssertTrue(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .two))
        m = play(m, .two)
        m = play(m, .one)
        // p1 has played all its rounds; even if the turn pointer came back to
        // p1 (a forged bubble), it must not be offered another round.
        var forged = m
        forged.currentTurn = .one
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: forged, localSlot: .one))
        XCTAssertTrue(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .two))
        m = play(m, .two)
        XCTAssertTrue(MatchEngine.isComplete(m))
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .one))
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .two), "no turns after the match ends")
    }

    func testCoopFailureEndsTurnsForBoth() {
        var m = match(.coop, rounds: 6)
        m = play(m, .one, correct: false)
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .two))
        XCTAssertFalse(IMessageMatchBridge.isLocalTurn(in: m, localSlot: .one))
    }
}

/// The iMessage URL payload codec: LZFSE + base64 with a "z." marker, plus the
/// raw-JSON base64 fallback older bubbles used.
final class MatchPayloadCodecTests: XCTestCase {

    private func midMatch(_ mode: MatchMode, rounds: Int) -> MatchState {
        var m = MatchState(mode: mode, seed: 0x1234_5678_9ABC_DEF0, totalRounds: rounds,
                           baseMode: .subtractive,
                           p1: PlayerProgress(slot: .one, displayName: "You"),
                           p2: PlayerProgress(slot: .two, displayName: "Friend"),
                           iMessageOriginatorId: UUID().uuidString)
        for i in 0..<rounds {
            for slot in PlayerSlot.allCases {
                m = MatchEngine.apply(RoundResultLite(roundIndex: i, correct: i % 3 != 0, exact: i % 4 == 0,
                                                      scoreAwarded: 100 + i * 7), by: slot, to: m)
            }
        }
        return m
    }

    func testRoundTripBothModes() throws {
        for mode in [MatchMode.competitive, .coop] {
            let m = midMatch(mode, rounds: 5)
            let encoded = MatchPayloadCodec.encode(m)
            XCTAssertFalse(encoded.isEmpty)
            XCTAssertEqual(try XCTUnwrap(MatchPayloadCodec.decode(encoded)), m)
        }
    }

    func testCompressedPayloadUsesMarkerAndIsSmallerThanRawJSON() throws {
        let m = midMatch(.competitive, rounds: 30)
        let encoded = MatchPayloadCodec.encode(m)
        XCTAssertTrue(encoded.hasPrefix("z."), "a full match compresses")
        let raw = try JSONEncoder().encode(m).base64EncodedString()
        XCTAssertLessThan(encoded.count, raw.count)
        XCTAssertLessThan(encoded.utf8.count, 16 * 1024, "stays under the practical MSMessage URL cap")
        XCTAssertEqual(MatchPayloadCodec.decode(encoded), m)
    }

    func testLegacyRawJSONBase64StillDecodes() throws {
        let m = midMatch(.coop, rounds: 3)
        let legacy = try JSONEncoder().encode(m).base64EncodedString()
        XCTAssertFalse(legacy.hasPrefix("z."))
        XCTAssertEqual(MatchPayloadCodec.decode(legacy), m)
    }

    func testGarbageDecodesToNilWithoutCrashing() throws {
        let valid = MatchPayloadCodec.encode(midMatch(.competitive, rounds: 4))
        XCTAssertTrue(valid.hasPrefix("z."))
        let truncatedBody = String(valid.dropFirst(2).prefix(24))
        let truncatedLZFSE = try XCTUnwrap(Data(base64Encoded: String(valid.dropFirst(2))))
            .prefix(20).base64EncodedString()
        for bad in ["", "z.", "hello world", "z.!!!notbase64!!!", "z." + truncatedBody,
                    "z." + truncatedLZFSE, Data("{\"id\":1}".utf8).base64EncodedString(),
                    Data("not json".utf8).base64EncodedString()] {
            XCTAssertNil(MatchPayloadCodec.decode(bad), "\(bad.prefix(30)) must be rejected")
        }
    }

    func testPayloadSurvivesTheMessageURLQueryRoundTrip() throws {
        // Mirrors MessagesViewController.send / decodeState: the payload rides
        // in the "s" query item of the MSMessage URL ('+' and '/' included).
        for seed in 0..<20 {
            var m = midMatch(seed.isMultiple(of: 2) ? .coop : .competitive, rounds: 6)
            m.iMessageOriginatorId = "seed-\(seed)"
            var comps = URLComponents()
            comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(m))]
            let url = try XCTUnwrap(comps.url)
            let back = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
            let payload = try XCTUnwrap(back.queryItems?.first { $0.name == "s" }?.value)
            XCTAssertEqual(MatchPayloadCodec.decode(payload), m)
        }
    }

    func testCraftedPayloadIsClampedOnDecode() throws {
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(midMatch(.competitive, rounds: 2))) as? [String: Any])
        dict["totalRounds"] = 1_000_000
        let crafted = try JSONSerialization.data(withJSONObject: dict).base64EncodedString()
        XCTAssertEqual(try XCTUnwrap(MatchPayloadCodec.decode(crafted)).totalRounds, 30)
    }

    /// An oversized (hostile) payload is rejected before any base64 / LZFSE work.
    func testOversizedPayloadIsRejected() {
        let huge = "z." + String(repeating: "A", count: MatchPayloadCodec.maxPayloadLength + 4)
        XCTAssertNil(MatchPayloadCodec.decode(huge))
        XCTAssertNil(MatchPayloadCodec.decode(String(repeating: "A", count: MatchPayloadCodec.maxPayloadLength + 4)))
    }
}

/// `UUID.deterministicRematchID` — both players' Rematch taps must converge.
final class RematchIDTests: XCTestCase {
    func testDeterministicDistinctAndRFC4122() {
        let prior = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        let a = UUID.deterministicRematchID(from: prior)
        XCTAssertEqual(a, UUID.deterministicRematchID(from: prior), "same input → same id on every device")
        XCTAssertNotEqual(a, prior)
        XCTAssertNotEqual(UUID.deterministicRematchID(from: a), a, "a rematch of a rematch is new again")

        var ids = Set<UUID>()
        for _ in 0..<500 { ids.insert(UUID.deterministicRematchID(from: UUID())) }
        XCTAssertEqual(ids.count, 500, "different priors never collide in practice")

        for id in Array(ids.prefix(50)) + [a] {
            let b = id.uuid
            XCTAssertEqual(b.6 >> 4, 0x4, "version 4 nibble")
            XCTAssertEqual(b.8 >> 6, 0b10, "RFC 4122 variant")
        }
    }
}
