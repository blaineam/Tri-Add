import Foundation

public enum MatchMode: String, Codable, Sendable {
    case coop          // alternate turns, build one shared streak
    case competitive   // both face the same seeded sequence, higher score wins
}

public enum PlayerSlot: String, Codable, Sendable, CaseIterable {
    case one, two
    public var opponent: PlayerSlot { self == .one ? .two : .one }
}

public enum MatchOutcome: String, Codable, Sendable {
    case inProgress
    case player1Won
    case player2Won
    case tied
    case coopSucceeded
    case coopFailed
}

/// A compact per-round result carried in the match payload. Full `Round`s are
/// never sent — both clients recompute them from the match `seed`, so the wire
/// payload stays tiny (matters for the iMessage URL size cap).
public struct RoundResultLite: Codable, Sendable, Equatable {
    public var roundIndex: Int
    public var correct: Bool
    public var exact: Bool
    public var scoreAwarded: Int
    public init(roundIndex: Int, correct: Bool, exact: Bool, scoreAwarded: Int) {
        self.roundIndex = roundIndex
        self.correct = correct
        self.exact = exact
        self.scoreAwarded = scoreAwarded
    }

    /// Wire bounds. A single round pays at most 750 points (100 x 3 x 2 x 1.25).
    static let maxScoreAwarded = 1_000

    /// An iMessage bubble is attacker-controlled, so decoded integers are clamped
    /// to sane ranges. Out-of-range values would otherwise reach unchecked Int
    /// arithmetic in `MatchEngine` and trap (crashing the extension every time
    /// the bubble is opened).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        roundIndex = min(MatchState.maxRounds, max(0, try c.decode(Int.self, forKey: .roundIndex)))
        correct = try c.decode(Bool.self, forKey: .correct)
        exact = try c.decode(Bool.self, forKey: .exact)
        scoreAwarded = min(Self.maxScoreAwarded, max(0, try c.decode(Int.self, forKey: .scoreAwarded)))
    }
}

public struct PlayerProgress: Codable, Sendable, Equatable {
    public var slot: PlayerSlot
    public var displayName: String
    public var roundsCompleted: Int
    public var correctCount: Int
    public var score: Int
    public var stillAlive: Bool
    public init(slot: PlayerSlot, displayName: String, roundsCompleted: Int = 0,
                correctCount: Int = 0, score: Int = 0, stillAlive: Bool = true) {
        self.slot = slot
        self.displayName = displayName
        self.roundsCompleted = roundsCompleted
        self.correctCount = correctCount
        self.score = score
        self.stillAlive = stillAlive
    }

    /// Wire bounds (see `RoundResultLite.init(from:)`): 30 rounds x 750 points
    /// is 22,500, so 100,000 leaves generous headroom.
    static let maxScore = 100_000
    public static let maxNameLength = 40

    private enum CodingKeys: String, CodingKey {
        case slot, displayName, roundsCompleted, correctCount, score, stillAlive
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        slot = try c.decode(PlayerSlot.self, forKey: .slot)
        displayName = String(try c.decode(String.self, forKey: .displayName).prefix(Self.maxNameLength))
        roundsCompleted = min(MatchState.maxRounds, max(0, try c.decode(Int.self, forKey: .roundsCompleted)))
        correctCount = min(MatchState.maxRounds, max(0, try c.decode(Int.self, forKey: .correctCount)))
        score = min(Self.maxScore, max(0, try c.decode(Int.self, forKey: .score)))
        stillAlive = try c.decode(Bool.self, forKey: .stillAlive)
    }
}

/// The Codable turn-based match state. Stored as JSON in `GKTurnBasedMatch`'s
/// `matchData` and ferried through iMessage as an LZFSE-compressed payload.
///
/// Custom `Decodable` with `decodeIfPresent` fallbacks so an older bubble /
/// matchData still decodes after a schema bump (the Ridgeshot pattern).
public struct MatchState: Codable, Sendable, Equatable, Identifiable {
    /// Engine round-count ceiling (also the clamp for every decoded counter).
    static let maxRounds = 30
    public let id: UUID
    public let mode: MatchMode
    public let seed: UInt64
    public let totalRounds: Int
    public var baseMode: MixMode

    public var currentTurn: PlayerSlot
    public var turnCounter: Int
    public var p1: PlayerProgress
    public var p2: PlayerProgress

    // Co-op
    public var sharedStreak: Int
    public var sharedStreakBroken: Bool

    // Competitive
    public var resultsP1: [RoundResultLite]
    public var resultsP2: [RoundResultLite]

    public var outcome: MatchOutcome
    public var iMessageOriginatorId: String?

    // Rematch handshake (iMessage): an invite carries no live game — the
    // recipient accepts (starts a fresh match) or declines.
    public var rematchInvite: Bool
    public var rematchDeclined: Bool

    public init(id: UUID = UUID(), mode: MatchMode, seed: UInt64, totalRounds: Int,
                baseMode: MixMode = .additive,
                p1: PlayerProgress, p2: PlayerProgress,
                iMessageOriginatorId: String? = nil,
                rematchInvite: Bool = false,
                rematchDeclined: Bool = false) {
        self.rematchInvite = rematchInvite
        self.rematchDeclined = rematchDeclined
        self.id = id
        self.mode = mode
        self.seed = seed
        self.totalRounds = min(30, max(1, totalRounds))
        self.baseMode = baseMode
        self.currentTurn = .one
        self.turnCounter = 0
        self.p1 = p1
        self.p2 = p2
        self.sharedStreak = 0
        self.sharedStreakBroken = false
        self.resultsP1 = []
        self.resultsP2 = []
        self.outcome = .inProgress
        self.iMessageOriginatorId = nil
        self.iMessageOriginatorId = iMessageOriginatorId
    }

    public func progress(for slot: PlayerSlot) -> PlayerProgress {
        slot == .one ? p1 : p2
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        mode = try c.decode(MatchMode.self, forKey: .mode)
        seed = try c.decode(UInt64.self, forKey: .seed)
        // Same 1...30 clamp as the memberwise init: a crafted / corrupt payload
        // (iMessage bubbles are attacker-controllable) must not yield a match
        // that can never complete (huge) or is complete before anyone plays (<= 0).
        totalRounds = min(30, max(1, try c.decode(Int.self, forKey: .totalRounds)))
        baseMode = try c.decodeIfPresent(MixMode.self, forKey: .baseMode) ?? .additive
        currentTurn = try c.decodeIfPresent(PlayerSlot.self, forKey: .currentTurn) ?? .one
        turnCounter = min(1_000, max(0, try c.decodeIfPresent(Int.self, forKey: .turnCounter) ?? 0))
        p1 = try c.decode(PlayerProgress.self, forKey: .p1)
        p2 = try c.decode(PlayerProgress.self, forKey: .p2)
        sharedStreak = min(1_000, max(0, try c.decodeIfPresent(Int.self, forKey: .sharedStreak) ?? 0))
        sharedStreakBroken = try c.decodeIfPresent(Bool.self, forKey: .sharedStreakBroken) ?? false
        // At most one result per round: a crafted payload can't carry a huge array.
        resultsP1 = Array((try c.decodeIfPresent([RoundResultLite].self, forKey: .resultsP1) ?? []).prefix(Self.maxRounds))
        resultsP2 = Array((try c.decodeIfPresent([RoundResultLite].self, forKey: .resultsP2) ?? []).prefix(Self.maxRounds))
        outcome = try c.decodeIfPresent(MatchOutcome.self, forKey: .outcome) ?? .inProgress
        iMessageOriginatorId = (try c.decodeIfPresent(String.self, forKey: .iMessageOriginatorId)).map { String($0.prefix(64)) }
        rematchInvite = try c.decodeIfPresent(Bool.self, forKey: .rematchInvite) ?? false
        rematchDeclined = try c.decodeIfPresent(Bool.self, forKey: .rematchDeclined) ?? false
    }
}
