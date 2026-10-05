import Foundation
import TriAddCore

/// Tamper-resistant state for iMessage turn-based matches — the same anti-cheat
/// Wise Flyer / Pinline / Ridgeshot apply. Backed by the App Group shared
/// UserDefaults (`SharedDefaults.store`) so the host app and the extension agree
/// on the highest-progress state we've seen for each match.
///
/// The exploit it blocks: a player deletes their last bubble, re-opens an
/// EARLIER bubble, and replays from a stale state to get a better result. We
/// stamp a monotonic progress counter (total rounds completed across both
/// players) plus a full snapshot at the highest progress; if an incoming bubble
/// regresses, we ignore it and use the cached newer state instead.
public enum IMessageMatchBridge {
    public static let appGroupID = SharedDefaults.appGroupID

    /// Test-only seam: when set, used instead of the App Group suite so unit
    /// tests run against an isolated, throwaway `UserDefaults` domain. Always
    /// nil in production.
    nonisolated(unsafe) static var storeOverride: UserDefaults?

    private static var shared: UserDefaults? {
        if let o = storeOverride { return o }
        if let s = SharedDefaults.store { return s }
        print("[TRI-ADD] App Group not configured — iMessage anti-cheat disabled.")
        return nil
    }

    private static func progressKey(_ id: UUID) -> String { "triadd.matchProgress.\(id.uuidString)" }
    private static func snapshotKey(_ id: UUID) -> String { "triadd.matchSnapshot.\(id.uuidString)" }
    private static let pendingKey = "triadd.pendingOutgoingTurn"

    // MARK: - Pending outgoing turn

    /// Save the just-composed turn so that if the player deletes the staged
    /// message (or it never sends) and re-opens the extension, we can offer to
    /// RE-SEND it instead of letting them replay the turn.
    public static func savePendingTurn(_ m: MatchState) {
        guard let d = shared, let data = try? JSONEncoder().encode(m) else { return }
        d.set(data, forKey: pendingKey)
    }
    public static func loadPendingTurn() -> MatchState? {
        guard let d = shared, let data = d.data(forKey: pendingKey) else { return nil }
        return try? JSONDecoder().decode(MatchState.self, from: data)
    }
    public static func clearPendingTurn() { shared?.removeObject(forKey: pendingKey) }

    /// Monotonic per-match progress: total rounds completed across both players.
    /// Every committed turn strictly increases this, so it doubles as a tamper
    /// detector (a replayed older bubble has a lower value).
    public static func progress(in m: MatchState) -> Int {
        m.p1.roundsCompleted + m.p2.roundsCompleted
    }

    /// Record the most-advanced state we've seen for a match. Called after the
    /// local player commits a turn AND whenever an incoming bubble is decoded,
    /// so the "highest progress" record stays accurate across re-opens.
    public static func recordMatchProgress(_ m: MatchState) {
        guard let d = shared else { return }
        let p = progress(in: m)
        if p > d.integer(forKey: progressKey(m.id)) {
            d.set(p, forKey: progressKey(m.id))
            if let data = try? JSONEncoder().encode(m) { d.set(data, forKey: snapshotKey(m.id)) }
        }
    }

    /// Validate an incoming bubble against our highest-progress snapshot. Returns
    /// the state the caller should actually use: the incoming one if it's a
    /// genuine forward step, otherwise the cached newer snapshot (ignoring a
    /// replay/rewind attempt).
    public static func resolveIncomingMatch(_ incoming: MatchState) -> MatchState {
        guard let d = shared else { return incoming }
        let stored = d.integer(forKey: progressKey(incoming.id))
        if progress(in: incoming) >= stored { return incoming }
        if let data = d.data(forKey: snapshotKey(incoming.id)),
           let cached = try? JSONDecoder().decode(MatchState.self, from: data) {
            return cached
        }
        return incoming
    }

    // MARK: - Turn ownership

    /// Whether it's `localSlot`'s turn to play in `m` — used to gate the board so
    /// a player can't take the opponent's turn or re-take a finished run. Turns
    /// are a single round each and alternate, so `currentTurn` (flipped by
    /// `MatchEngine.apply` after every round) is authoritative.
    public static func isLocalTurn(in m: MatchState, localSlot: PlayerSlot) -> Bool {
        guard !MatchEngine.isComplete(m) else { return false }
        guard m.progress(for: localSlot).roundsCompleted < m.totalRounds else { return false }
        return m.currentTurn == localSlot
    }
}

public extension UUID {
    /// Deterministic rematch id so both players' "Rematch" taps converge on one
    /// match instead of forking two parallel games. Pure folding hash — same
    /// input → same output on every device.
    static func deterministicRematchID(from prior: UUID) -> UUID {
        let seed = "\(prior.uuidString)-triadd-rematch-v1"
        var h = [UInt8](repeating: 0, count: 16)
        for (i, b) in [UInt8](seed.utf8).enumerated() {
            h[i & 0x0F] = h[i & 0x0F] &+ b &+ UInt8(i & 0xFF)
            h[i & 0x0F] ^= UInt8((Int(b) &* 31) & 0xFF)
        }
        h[6] = (h[6] & 0x0F) | 0x40
        h[8] = (h[8] & 0x3F) | 0x80
        return NSUUID(uuidBytes: h) as UUID
    }
}
