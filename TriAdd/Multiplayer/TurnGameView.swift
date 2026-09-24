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
    /// Called with a freshly-created rematch so the lobby can present it.
    var onRematch: (ActiveMatch) -> Void = { _ in }

    @EnvironmentObject private var gameCenter: GameCenterManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.dismiss) private var dismiss

    @State private var state: MatchState
    @State private var sending = false
    @State private var status: String?
    @State private var showRematch = false

    init(active: ActiveMatch, onRematch: @escaping (ActiveMatch) -> Void = { _ in }) {
        self.active = active
        self.onRematch = onRematch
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
                commitTitle: MatchEngine.isComplete(state) ? String(localized: "Finish Match") : String(localized: "End Turn"),
                onCommit: { newState in commit(newState) }
            )

            if sending { ProgressView().padding(.bottom, 4) }
            if let status { Text(status).font(.caption).foregroundStyle(.secondary).padding(.bottom, 8) }
        }
        .overlay { if showRematch { rematchPrompt } }
    }

    private var rematchPrompt: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
            VStack(spacing: 16) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 50)).foregroundStyle(.cyan)
                Text("Play again?").font(.title2.weight(.heavy))
                Text("Game Center will invite your opponent.")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                HStack(spacing: 12) {
                    Button("Done") { dismiss() }
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                    Button { doRematch() } label: {
                        Label("Rematch", systemImage: "checkmark").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                            .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 16))
                    }
                }
                .buttonStyle(.plain).padding(.horizontal, 30)
            }
        }
    }

    private func doRematch() {
        let gk = UncheckedBox(active.gkMatch)
        let mode = state.mode, rounds = state.totalRounds
        Task {
            if let new = try? await gameCenter.rematch(gk.value, mode: mode, totalRounds: rounds) {
                onRematch(new)   // lobby swaps the sheet to the new match
            } else {
                dismiss()
            }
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
                    sending = false
                    showRematch = true   // offer a quick rematch instead of just closing
                    return
                } else {
                    status = String(localized: "Turn sent — it's their move.")
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    dismiss()
                }
            } catch {
                status = String(localized: "Couldn't send turn: \(error.localizedDescription)")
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
