import Foundation
import GameKit
import UIKit
import TriAddCore

/// Wraps GKLocalPlayer authentication, achievement/leaderboard reporting, and
/// GKTurnBasedMatch matchmaking. Match state is the Codable `MatchState` stored
/// in `matchData` (no backend). NSObject-free + `@MainActor`; the GK listener is
/// a separate NSObject proxy (the sibling-games pattern).
@MainActor
final class GameCenterManager: ObservableObject, GameCenterReporting {

    @Published var isAuthenticated = false
    @Published var localDisplayName: String = ""
    @Published var lastError: String?

    private var turnListener: TurnListener?
    var onTurnEvent: ((TurnEvent) async -> Void)?

    /// Identity seams. Production reads `GKLocalPlayer.local`; unit tests inject
    /// fixed values (the Simulator has no Game Center session).
    var localIDProvider: () -> String = { GKLocalPlayer.local.gamePlayerID }
    var localDisplayNameProvider: () -> String = { GKLocalPlayer.local.displayName }

    init() {}

    // MARK: Authentication

    func authenticate() {
        // UI-test stub: never touch GameKit (no sign-in sheet over the app under
        // test); the signed-in state comes from `-UITestGameCenterSignedIn`.
        if UITestMode.isActive {
            isAuthenticated = UITestMode.gameCenterSignedIn
            return
        }
        Task { await authenticateAsync() }
    }

    func authenticateAsync() async {
        if GKLocalPlayer.local.isAuthenticated {
            isAuthenticated = true
            localDisplayName = GKLocalPlayer.local.displayName
            return
        }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            let guardBox = ResumeOnce()
            GKLocalPlayer.local.authenticateHandler = { [weak self] vc, error in
                if let vc {
                    UIApplication.shared.firstKeyWindow?.rootViewController?.present(vc, animated: true)
                    return
                }
                guard let self else { guardBox.resumeIfNeeded(cont); return }
                if GKLocalPlayer.local.isAuthenticated {
                    self.isAuthenticated = true
                    self.localDisplayName = GKLocalPlayer.local.displayName
                } else {
                    self.lastError = error?.localizedDescription
                }
                guardBox.resumeIfNeeded(cont)
            }
        }
    }

    // MARK: Dashboard

    func showDashboard() {
        if UITestMode.isActive { return }
        guard isAuthenticated else { authenticate(); return }
        // GKGameCenterViewController is deprecated in iOS 26; the access point's
        // trigger presents the same dashboard without the deprecated VC.
        GKAccessPoint.shared.trigger(state: .dashboard) { }
    }

    // MARK: Reporting (GameCenterReporting)

    func report(achievements ids: [String]) {
        guard isAuthenticated, !ids.isEmpty, !UITestMode.isActive else { return }
        let achievements = ids.map { id -> GKAchievement in
            let a = GKAchievement(identifier: id)
            a.percentComplete = 100
            a.showsCompletionBanner = true
            return a
        }
        Task {
            do { try await GKAchievement.report(achievements) }
            catch { /* telemetry only */ }
        }
    }

    func report(score: Int, leaderboard: String) {
        guard isAuthenticated, !UITestMode.isActive else { return }
        Task {
            do {
                try await GKLeaderboard.submitScore(score, context: 0,
                                                    player: GKLocalPlayer.local,
                                                    leaderboardIDs: [leaderboard])
            } catch { /* telemetry only */ }
        }
    }

    // MARK: Turn-based matchmaking

    var localID: String { localIDProvider() }

    func findMatch(mode: MatchMode, totalRounds: Int) async throws -> (GKTurnBasedMatch, MatchState) {
        guard isAuthenticated else { throw GCError.notAuthenticated }
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.defaultNumberOfPlayers = 2
        let gk = try await GKTurnBasedMatch.find(for: request)
        let state = try await resolveMatch(gk, mode: mode, totalRounds: totalRounds)
        return (gk, state)
    }

    /// Decode existing matchData, or seed a fresh `MatchState` for a new match.
    /// Slots assigned by lexically comparing gamePlayerIDs so both devices agree.
    func resolveMatch(_ gk: GKTurnBasedMatch, mode: MatchMode, totalRounds: Int) async throws -> MatchState {
        if let data = gk.matchData, !data.isEmpty,
           let decoded = try? JSONDecoder().decode(MatchState.self, from: data) {
            return decoded
        }
        let localName = localDisplayNameProvider()
        guard let opp = gk.participants.first(where: { $0.player?.gamePlayerID != localID })?.player else {
            throw GCError.notAuthenticated
        }
        let oppName = opp.displayName.isEmpty ? String(localized: "Opponent") : opp.displayName
        let p1Local = Self.isPlayerOneLocal(localID: localID, opponentID: opp.gamePlayerID)
        let seed = UInt64.random(in: .min ... .max)
        let p1 = PlayerProgress(slot: .one, displayName: p1Local ? localName : oppName)
        let p2 = PlayerProgress(slot: .two, displayName: p1Local ? oppName : localName)
        let state = MatchState(mode: mode, seed: seed, totalRounds: totalRounds,
                               p1: p1, p2: p2, iMessageOriginatorId: nil)
        let data = try JSONEncoder().encode(state)
        try await gk.saveCurrentTurn(withMatch: data)
        return state
    }

    /// The slot the local player occupies, by name match against the state.
    func localSlot(in state: MatchState, match gk: GKTurnBasedMatch? = nil) -> PlayerSlot {
        // Slots were assigned by id comparison at seed time; recompute the same
        // way using participant ids when available (a display name is chosen by
        // the opponent, so it must not decide whose turn / who won), else fall
        // back to name.
        let ids = gk?.participants.compactMap { $0.player?.gamePlayerID } ?? []
        return Self.localSlot(in: state, localDisplayName: localDisplayNameProvider(),
                              localID: ids.isEmpty ? nil : localID, participantIDs: ids)
    }

    // MARK: Pure helpers (unit-tested without a Game Center session)

    /// Slot assignment at seed time: lexical comparison of the two
    /// gamePlayerIDs, so both devices independently agree on who is player 1.
    nonisolated static func isPlayerOneLocal(localID: String, opponentID: String) -> Bool {
        localID <= opponentID
    }

    /// Display-name slot lookup used by `localSlot(in:)`; falls back to `.one`.
    /// When both players' gamePlayerIDs are known the slot follows the same id
    /// rule used at seed time (`isPlayerOneLocal`), so an opponent who picks an
    /// identical or lookalike name can't invert the local board / outcome.
    nonisolated static func localSlot(in state: MatchState, localDisplayName: String,
                                      localID: String? = nil, participantIDs: [String] = []) -> PlayerSlot {
        if let localID, let opp = participantIDs.first(where: { $0 != localID }) {
            return isPlayerOneLocal(localID: localID, opponentID: opp) ? .one : .two
        }
        // Decoded names are truncated to `PlayerProgress.maxNameLength`; compare like with like.
        let name = String(localDisplayName.prefix(PlayerProgress.maxNameLength))
        if state.p1.displayName == name { return .one }
        if state.p2.displayName == name { return .two }
        return .one
    }

    /// The Game Center outcome to stamp on a participant when a match ends.
    nonisolated static func participantOutcome(for outcome: MatchOutcome, isLocalParticipant: Bool,
                                               localSlot: PlayerSlot) -> GKTurnBasedMatch.Outcome {
        switch outcome {
        case .coopSucceeded, .coopFailed: return .tied
        case .tied: return .tied
        case .inProgress: return .none
        case .player1Won, .player2Won:
            let localWon = (outcome == .player1Won && localSlot == .one)
                || (outcome == .player2Won && localSlot == .two)
            if isLocalParticipant { return localWon ? .won : .lost }
            return localWon ? .lost : .won
        }
    }

    func endTurn(_ gk: GKTurnBasedMatch, state: MatchState) async throws {
        let data = try JSONEncoder().encode(state)
        if MatchEngine.isComplete(state) {
            for p in gk.participants {
                p.matchOutcome = outcome(for: p, in: state, match: gk)
            }
            try await gk.endMatchInTurn(withMatch: data)
            return
        }
        let next = gk.participants.filter { $0.player?.gamePlayerID != localID }
        // One-week turn timeout (GKTurnTimeoutDefault is a global var that trips
        // strict-concurrency; use an explicit interval).
        let oneWeek: TimeInterval = 7 * 24 * 60 * 60
        try await gk.endTurn(withNextParticipants: next, turnTimeout: oneWeek, match: data)
    }

    /// Quick rematch: Game Center makes a new match with the same players and
    /// sends the opponent an invite they accept/decline natively. Returns the
    /// resolved new match (local player goes first) or nil.
    func rematch(_ gk: GKTurnBasedMatch, mode: MatchMode, totalRounds: Int) async throws -> ActiveMatch? {
        let new = try await gk.rematch()
        let state = try await resolveMatch(new, mode: mode, totalRounds: totalRounds)
        return ActiveMatch(id: new.matchID, gkMatch: new, state: state)
    }

    private func outcome(for participant: GKTurnBasedParticipant, in state: MatchState, match gk: GKTurnBasedMatch) -> GKTurnBasedMatch.Outcome {
        Self.participantOutcome(for: state.outcome,
                                isLocalParticipant: participant.player?.gamePlayerID == localID,
                                localSlot: localSlot(in: state, match: gk))
    }

    // MARK: Turn listener

    enum TurnEvent {
        case turnEnded(GKTurnBasedMatch)
        case matchEnded(GKTurnBasedMatch)
        case matchRemoved
    }

    func registerTurnListener(onEvent: @escaping @MainActor (TurnEvent) async -> Void) {
        self.onTurnEvent = onEvent
        if turnListener == nil {
            let listener = TurnListener(owner: self)
            turnListener = listener
            GKLocalPlayer.local.register(listener)
        }
    }

    enum GCError: LocalizedError {
        case notAuthenticated
        var errorDescription: String? {
            switch self { case .notAuthenticated: return String(localized: "Sign into Game Center to play online.") }
        }
    }
}

extension UIApplication {
    var firstKeyWindow: UIWindow? {
        connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
    }
}

/// Boxes a non-Sendable GKTurnBasedMatch for a single main-actor hop from the
/// nonisolated listener callbacks (the match is only ever used on the main actor).
private struct MatchBox: @unchecked Sendable {
    let value: GKTurnBasedMatch
    init(_ value: GKTurnBasedMatch) { self.value = value }
}

private final class ResumeOnce {
    private var resumed = false
    func resumeIfNeeded(_ cont: CheckedContinuation<Void, Never>) {
        if resumed { return }
        resumed = true
        cont.resume()
    }
}

/// NSObject proxy adopting GKLocalPlayerListener, forwarding into the manager's
/// @MainActor closure.
final class TurnListener: NSObject, GKLocalPlayerListener {
    weak var owner: GameCenterManager?
    init(owner: GameCenterManager) { self.owner = owner; super.init() }

    func player(_ player: GKPlayer, receivedTurnEventFor match: GKTurnBasedMatch, didBecomeActive: Bool) {
        let owner = self.owner
        let box = MatchBox(match)
        Task { @MainActor in await owner?.onTurnEvent?(.turnEnded(box.value)) }
    }
    func player(_ player: GKPlayer, matchEnded match: GKTurnBasedMatch) {
        let owner = self.owner
        let box = MatchBox(match)
        Task { @MainActor in await owner?.onTurnEvent?(.matchEnded(box.value)) }
    }
    func player(_ player: GKPlayer, wantsToQuitMatch match: GKTurnBasedMatch) {
        let owner = self.owner
        Task { @MainActor in await owner?.onTurnEvent?(.matchRemoved) }
    }
}
