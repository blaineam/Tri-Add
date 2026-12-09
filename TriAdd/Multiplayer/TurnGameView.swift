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

    init(active: ActiveMatch, onRematch: @escaping (ActiveMatch) -> Void = { _ in },
         showRematch: Bool = false) {
        self.active = active
        self.onRematch = onRematch
        _state = State(initialValue: active.state)
        _showRematch = State(initialValue: showRematch)
    }

    private var localSlot: PlayerSlot { gameCenter.localSlot(in: state, match: active.gkMatch) }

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
                commitTitle: Self.commitTitle(for: state),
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

    /// CTA label on the hand-off / summary card.
    static func commitTitle(for state: MatchState) -> String {
        MatchEngine.isComplete(state) ? String(localized: "Finish Match") : String(localized: "End Turn")
    }

    /// What happened when a turn was submitted to Game Center.
    enum CommitResult: Equatable {
        case turnSent
        case matchFinished
        case failed(String)
    }

    /// Submit `newState` to Game Center and, when it finished the match, record
    /// the completion (achievements / leaderboards). Extracted from the view so
    /// the submit path is testable against a fake match.
    @MainActor
    static func submit(_ newState: MatchState, match gk: GKTurnBasedMatch, localSlot: PlayerSlot,
                       gameCenter: GameCenterManager, store: GameStore) async -> CommitResult {
        do {
            try await gameCenter.endTurn(gk, state: newState)
            if MatchEngine.isComplete(newState) {
                store.recordMatchCompletion(newState, localSlot: localSlot)
                return .matchFinished
            }
            return .turnSent
        } catch {
            return .failed(String(localized: "Couldn't send turn: \(error.localizedDescription)"))
        }
    }

    private func commit(_ newState: MatchState) {
        state = newState
        sending = true
        let gk = UncheckedBox(active.gkMatch)
        let slot = localSlot
        Task {
            let result = await Self.submit(newState, match: gk.value, localSlot: slot,
                                           gameCenter: gameCenter, store: store)
            switch result {
            case .matchFinished:
                status = nil
                sending = false
                showRematch = true   // offer a quick rematch instead of just closing
                return
            case .turnSent:
                status = String(localized: "Turn sent — it's their move.")
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                dismiss()
            case .failed(let message):
                status = message
            }
            sending = false
        }
    }

}
