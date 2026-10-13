import GameKit
import TriAddCore
@testable import Tri_Add

/// A `GKPlayer` with fixed identity (the Simulator has no Game Center session).
final class FakeGKPlayer: GKPlayer {
    private let fakeID: String
    private let fakeName: String
    init(id: String, name: String) {
        fakeID = id
        fakeName = name
        super.init()
    }
    override var gamePlayerID: String { fakeID }
    override var displayName: String { fakeName }
}

final class FakeGKParticipant: GKTurnBasedParticipant {
    private let fakePlayer: GKPlayer?
    private var outcome: GKTurnBasedMatch.Outcome = .none
    init(player: GKPlayer?) {
        fakePlayer = player
        super.init()
    }
    override var player: GKPlayer? { fakePlayer }
    override var matchOutcome: GKTurnBasedMatch.Outcome {
        get { outcome }
        set { outcome = newValue }
    }
}

/// A `GKTurnBasedMatch` that records the calls the manager makes instead of
/// talking to Game Center. Set `failure` to make the network calls throw.
final class FakeGKMatch: GKTurnBasedMatch {
    struct EndTurnCall {
        let next: [GKTurnBasedParticipant]
        let timeout: TimeInterval
        let data: Data
    }

    var fakeID = "match-1"
    var fakeData: Data?
    var fakeParticipants: [GKTurnBasedParticipant] = []
    var failure: Error?
    var rematchResult: FakeGKMatch?

    private(set) var savedTurns: [Data] = []
    private(set) var endedMatches: [Data] = []
    private(set) var endTurnCalls: [EndTurnCall] = []
    /// Outcomes on each participant at the moment the match was ended.
    private(set) var outcomesAtEnd: [GKTurnBasedMatch.Outcome] = []

    override var matchID: String { fakeID }
    override var matchData: Data? { fakeData }
    override var participants: [GKTurnBasedParticipant] { fakeParticipants }

    override func saveCurrentTurn(withMatch matchData: Data, completionHandler: (@Sendable (Error?) -> Void)?) {
        savedTurns.append(matchData)
        completionHandler?(failure)
    }

    override func endMatchInTurn(withMatch matchData: Data, completionHandler: (@Sendable (Error?) -> Void)?) {
        endedMatches.append(matchData)
        outcomesAtEnd = fakeParticipants.map(\.matchOutcome)
        completionHandler?(failure)
    }

    override func endTurn(withNextParticipants nextParticipants: [GKTurnBasedParticipant],
                          turnTimeout timeout: TimeInterval, match matchData: Data,
                          completionHandler: (@Sendable (Error?) -> Void)?) {
        endTurnCalls.append(EndTurnCall(next: nextParticipants, timeout: timeout, data: matchData))
        completionHandler?(failure)
    }

    override func rematch(completionHandler: (@Sendable (GKTurnBasedMatch?, Error?) -> Void)?) {
        completionHandler?(failure == nil ? rematchResult : nil, failure)
    }
}

struct FakeGCError: LocalizedError {
    var errorDescription: String? { "network down" }
}
