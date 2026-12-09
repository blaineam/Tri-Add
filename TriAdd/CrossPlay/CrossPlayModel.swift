import Foundation
import Combine
import Network
import TetherKit
import TriAddCore

/// Drives an "Invite by link" match: owns the TetherKit `Lobby`, turns relay
/// messages into race state, and scores the local player's rounds with the same
/// Swift engine (`MatchEngine` / `ScoreModel`) the rest of the app uses. The
/// engine is bit-identical to the Rust core the web guests run, so every player
/// solves the same seeded rounds.
@MainActor
final class CrossPlayModel: ObservableObject {
    enum Phase: Equatable { case lobby, racing, finished }

    let lobby: Lobby
    @Published private(set) var phase: Phase = .lobby
    @Published private(set) var setup: RaceSetup?
    @Published private(set) var board = RaceScoreboard(rounds: RaceSetup.defaultRounds)
    @Published private(set) var index = 0
    @Published private(set) var streak = 0
    @Published private(set) var score = 0
    @Published private(set) var lastCorrect = false
    @Published private(set) var isOnline = true

    private var channel: GameChannel<TriAddMsg>?
    private var listener: Task<Void, Never>?
    private let monitor = NWPathMonitor()

    /// The public relay + web guest client (`Info.plist` key `TetherRelayURL`).
    static let defaultRelay = URL(string: "https://tether-relay.wemiller.workers.dev")!

    static func relayURL(bundle: Bundle = .main) -> URL {
        // TetherKit maps http -> ws (cleartext), so only ever accept an https relay
        // from configuration; anything else falls back to the public relay.
        guard let raw = bundle.object(forInfoDictionaryKey: "TetherRelayURL") as? String,
              let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host?.isEmpty == false
        else { return defaultRelay }
        return url
    }

    init(displayName: String, baseURL: URL = CrossPlayModel.relayURL(), lobby: Lobby? = nil) {
        self.lobby = lobby ?? Lobby(baseURL: baseURL, displayName: String(Self.cleanName(displayName)))
        monitor.pathUpdateHandler = { [weak self] path in
            let ok = path.status == .satisfied
            Task { @MainActor in self?.isOnline = ok }
        }
        monitor.start(queue: DispatchQueue(label: "crossplay.path"))
    }

    deinit { monitor.cancel(); listener?.cancel() }

    /// Web guests truncate names to 16 characters; match that, and never go empty.
    static func cleanName(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? String(localized: "Player") : String(t.prefix(16))
    }

    // MARK: lifecycle

    /// Start listening for lobby traffic. Idempotent.
    func begin() {
        guard listener == nil else { return }
        let ch = lobby.channel(TriAddMsg.self)
        channel = ch
        listener = Task { @MainActor [weak self] in
            for await m in ch.incoming { self?.handle(from: m.from, m.message) }
        }
    }

    func leave() async {
        listener?.cancel(); listener = nil
        await lobby.leave()
        phase = .lobby; setup = nil
    }

    // MARK: host / guest actions

    /// Host taps Start (or Play again): pick a seed, tell everyone, begin locally.
    func hostStart() {
        guard lobby.isHost, lobby.isConnected else { return }
        let s = RaceSetup.random()
        broadcast(s.message)
        startRace(s)
    }

    private func startRace(_ s: RaceSetup) {
        setup = s
        board = RaceScoreboard(rounds: s.rounds)
        board.prune(keeping: Set(lobby.peers.map(\.id)))
        index = 0; streak = 0; score = 0; lastCorrect = false
        phase = .racing
    }

    // MARK: play

    /// The deterministic round the local player faces now (nil when done / not racing).
    var currentRound: Round? {
        guard phase != .lobby, let s = setup, index < s.rounds else { return nil }
        return MatchEngine.round(for: Self.matchState(for: s), index: index)
    }

    static func matchState(for s: RaceSetup) -> MatchState {
        MatchState(mode: .competitive, seed: s.seed, totalRounds: s.rounds,
                   baseMode: s.subtractive ? .subtractive : .additive,
                   p1: PlayerProgress(slot: .one, displayName: ""),
                   p2: PlayerProgress(slot: .two, displayName: ""))
    }

    struct Judged: Equatable { let correct: Bool; let exact: Bool; let points: Int }

    /// Pure scoring for one answer. Mirrors the web client (`award_points` with
    /// the streak *before* this answer) so a point is worth the same everywhere.
    static func judge(round r: Round, pair i: Int, _ j: Int, streak: Int) -> Judged {
        let correct = r.isSolvedBy(i, j)
        let exact = correct && MixEngine.isExact(r.bubbles[i].color, r.bubbles[j].color,
                                                 target: r.target, mode: r.mode)
        var m = ScoreModel()
        let pts = correct ? m.award(exact: exact, d: r.d, streak: streak) : 0
        return Judged(correct: correct, exact: exact, points: pts)
    }

    @discardableResult
    func submit(_ i: Int, _ j: Int) -> Judged? {
        guard phase == .racing, let r = currentRound else { return nil }
        let j = Self.judge(round: r, pair: i, j, streak: streak)
        streak = j.correct ? streak + 1 : 0
        score += j.points
        lastCorrect = j.correct
        if let me = lobby.myId { board.apply(from: me, index: index, score: score) }
        broadcast(.result(index: index, total: score, correct: j.correct))
        index += 1
        evaluateFinish()
        return j
    }

    // MARK: lobby signals (called by the view's onChange handlers)

    func myIdChanged(from old: Int?, to new: Int?) {
        if let old, let new { board.rekey(from: old, to: new) }
        resendProgress()
    }

    func rosterChanged() {
        board.prune(keeping: Set(lobby.peers.map(\.id)))
        evaluateFinish()
    }

    func connectionChanged() {
        if lobby.isConnected { resendProgress() }
    }

    /// After a reconnect, re-announce our last result so others' boards catch up.
    private func resendProgress() {
        guard phase != .lobby, index > 0, lobby.isConnected else { return }
        if let me = lobby.myId { board.apply(from: me, index: index - 1, score: score) }
        broadcast(.result(index: index - 1, total: score, correct: lastCorrect))
    }

    private func evaluateFinish() {
        guard phase == .racing, board.allFinished(peers: lobby.peers) else { return }
        phase = .finished
    }

    // MARK: incoming

    func handle(from id: Int, _ m: TriAddMsg) {
        switch m {
        case .start(let seed, let sub, let total):
            // Only the current host may start a match.
            guard id == lobby.hostId, let s = RaceSetup(seed: seed, sub: sub, total: total) else { return }
            startRace(s)
        case .result(let idx, let total, _):
            guard phase != .lobby, id != lobby.myId else { return }
            board.apply(from: id, index: idx, score: total)
            evaluateFinish()
        case .unknown:
            break
        }
    }

    private func broadcast(_ m: TriAddMsg) {
        guard let channel else { return }
        Task { try? await channel.send(m) }
    }

    // MARK: derived

    var standings: [RaceScoreboard.Row] {
        board.standings(peers: lobby.peers, myId: lobby.myId, hostId: lobby.hostId)
    }

    var iWon: Bool { lobby.myId.map { board.winners(peers: lobby.peers).contains($0) } ?? false }
    var winnerNames: [String] {
        let w = Set(board.winners(peers: lobby.peers))
        return lobby.peers.filter { w.contains($0.id) }.map(\.name)
    }
}
