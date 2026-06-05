import SwiftUI
import GameKit
import TriAddCore

/// Game Center turn-based gameplay. Uses the shared `MultiplayerGameView` so it
/// looks and feels exactly like solo play (HUD, celebration animations, sound,
/// summary). Rounds are recomputed deterministically from the match seed so both
/// players solve identical puzzles; on commit the turn is handed back via
/// `GameCenterManager.endTurn`.
struct TurnGameView: View {
    let active: ActiveMatch

    @EnvironmentObject private var gameCenter: GameCenterManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.dismiss) private var dismiss

    @State private var state: MatchState
    @State private var sending = false
    @State private var status: String?

    init(active: ActiveMatch) {
        self.active = active
        _state = State(initialValue: active.state)
    }

    private var localSlot: PlayerSlot { gameCenter.localSlot(in: state) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button("Close") { dismiss() }
                Spacer()
            }
            .padding(.horizontal).padding(.top, 8)

            MultiplayerGameView(
                initialState: state,
                localSlot: localSlot,
                isExpanded: true,
                commitTitle: MatchEngine.isComplete(state) ? "Finish Match" : "End Turn",
                onCommit: { newState in commit(newState) }
            )

            if sending { ProgressView().padding(.bottom, 4) }
            if let status { Text(status).font(.caption).foregroundStyle(.secondary).padding(.bottom, 8) }
        }
    }

    private func commit(_ newState: MatchState) {
        state = newState
        sending = true
        let gk = UncheckedBox(active.gkMatch)
        Task {
            do {
                try await gameCenter.endTurn(gk.value, state: newState)
                if MatchEngine.isComplete(newState) {
                    recordCompletion(newState)
                    status = nil
                    dismiss()
                } else {
                    status = "Turn sent — it's their move."
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    dismiss()
                }
            } catch {
                status = "Couldn't send turn: \(error.localizedDescription)"
            }
            sending = false
        }
    }

    private func recordCompletion(_ s: MatchState) {
        switch s.outcome {
        case .coopSucceeded:
            store.achievementsRecordCoop()
        case .player1Won where localSlot == .one,
             .player2Won where localSlot == .two:
            store.achievementsRecordWin()
            gameCenter.report(score: 1, leaderboard: Leaderboards.multiplayerWins)
        default:
            break
        }
        if s.mode == .coop {
            gameCenter.report(score: s.sharedStreak, leaderboard: Leaderboards.coopBestStreak)
        }
    }
}
