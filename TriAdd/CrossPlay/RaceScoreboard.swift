import Foundation
import TetherKit

/// Live standings for a cross-play race. Pure value type: the model feeds it
/// `result` messages and roster changes, the view renders `standings`.
struct RaceScoreboard: Equatable {
    struct Progress: Equatable {
        var score = 0
        var done = 0
    }

    struct Row: Equatable, Identifiable {
        let id: Int
        let name: String
        let score: Int
        let done: Int
        let isMe: Bool
        let isHost: Bool
        let finished: Bool
    }

    let rounds: Int
    private(set) var progress: [Int: Progress] = [:]

    /// Defensive cap: a guest is untrusted, so a bogus huge score can't blow up the UI.
    static let maxScore = 1_000_000

    init(rounds: Int) { self.rounds = rounds }

    /// Apply a peer's `result`. Out-of-range or stale (not advancing) results
    /// are ignored, so duplicates and reordering can't move a player backwards.
    @discardableResult
    mutating func apply(from id: Int, index: Int, score: Int) -> Bool {
        guard (0..<rounds).contains(index), score >= 0 else { return false }
        var p = progress[id] ?? Progress()
        guard index + 1 > p.done else { return false }
        p.done = index + 1
        p.score = min(score, Self.maxScore)
        progress[id] = p
        return true
    }

    /// A reconnect can hand us a new peer id; carry our own progress over.
    mutating func rekey(from old: Int, to new: Int) {
        guard old != new, let p = progress.removeValue(forKey: old) else { return }
        progress[new] = p
    }

    /// Drop players that left the lobby.
    mutating func prune(keeping ids: Set<Int>) {
        progress = progress.filter { ids.contains($0.key) }
    }

    func standings(peers: [Peer], myId: Int?, hostId: Int?) -> [Row] {
        peers.map { peer in
            let p = progress[peer.id] ?? Progress()
            return Row(id: peer.id, name: peer.name, score: p.score, done: p.done,
                       isMe: peer.id == myId, isHost: peer.id == hostId, finished: p.done >= rounds)
        }
        .sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.done != b.done { return a.done > b.done }
            return a.id < b.id
        }
    }

    /// Everyone still in the lobby has played every round.
    func allFinished(peers: [Peer]) -> Bool {
        !peers.isEmpty && peers.allSatisfy { (progress[$0.id]?.done ?? 0) >= rounds }
    }

    /// Winner ids of a finished race (several on an exact score tie).
    func winners(peers: [Peer]) -> [Int] {
        let top = peers.map { progress[$0.id]?.score ?? 0 }.max() ?? 0
        guard top > 0 else { return [] }
        return peers.filter { (progress[$0.id]?.score ?? 0) == top }.map(\.id)
    }
}
