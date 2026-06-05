import SwiftUI
import GameKit
import TriAddCore

/// Play one round of a turn-based match, then hand the turn back. The round is
/// recomputed deterministically from the match seed so both players solve the
/// exact same puzzle. Co-op extends a shared streak; competitive accumulates
/// each player's own score over the same sequence.
struct TurnGameView: View {
    let active: ActiveMatch

    @EnvironmentObject private var gameCenter: GameCenterManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.dismiss) private var dismiss

    @State private var state: MatchState
    @State private var submitting = false
    @State private var status: String?

    init(active: ActiveMatch) {
        self.active = active
        _state = State(initialValue: active.state)
    }

    private var localSlot: PlayerSlot { gameCenter.localSlot(in: state) }

    private var roundIndex: Int {
        switch state.mode {
        case .coop: return state.p1.roundsCompleted + state.p2.roundsCompleted
        case .competitive: return state.progress(for: localSlot).roundsCompleted
        }
    }

    private var round: Round { MatchEngine.round(for: state, index: roundIndex) }

    var body: some View {
        VStack(spacing: 16) {
            header
            if MatchEngine.isComplete(state) {
                completionView
            } else if roundIndex >= state.totalRounds {
                waitingView
            } else {
                MixBoardView(round: round) { i, j in submit(i, j) }
                    .padding(.horizontal)
                    .disabled(submitting)
                Text(state.mode == .coop
                     ? "Shared streak: \(state.sharedStreak)"
                     : "You: \(state.progress(for: localSlot).score)  ·  Them: \(state.progress(for: localSlot.opponent).score)")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
            Spacer()
        }
        .padding(.top)
    }

    private var header: some View {
        HStack {
            Button("Close") { dismiss() }
            Spacer()
            Text(state.mode == .coop ? "Co-op" : "Competitive").font(.headline)
            Spacer()
            Text("Round \(min(roundIndex + 1, state.totalRounds))/\(state.totalRounds)")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }

    private var waitingView: some View {
        VStack(spacing: 12) {
            Image(systemName: "hourglass").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("You're done — waiting for your opponent.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button("Close") { dismiss() }.buttonStyle(.borderedProminent)
        }.padding()
    }

    private var completionView: some View {
        VStack(spacing: 12) {
            Image(systemName: "flag.checkered.circle.fill").font(.system(size: 56)).foregroundStyle(.orange)
            Text(outcomeText).font(.title2.weight(.bold)).multilineTextAlignment(.center)
            Button("Done") { dismiss() }.buttonStyle(.borderedProminent)
        }.padding()
    }

    private var outcomeText: String {
        switch state.outcome {
        case .coopSucceeded: return "Co-op complete! Streak \(state.sharedStreak)"
        case .coopFailed: return "Streak broken at \(state.sharedStreak)"
        case .tied: return "It's a tie!"
        case .player1Won: return localSlot == .one ? "You win! 🎉" : "You lost"
        case .player2Won: return localSlot == .two ? "You win! 🎉" : "You lost"
        case .inProgress: return "In progress"
        }
    }

    private func submit(_ i: Int, _ j: Int) {
        guard !submitting else { return }
        submitting = true
        audio.playColorJoin()
        let r = round
        let correct = r.isSolvedBy(i, j)
        let exact = correct && MixEngine.isExact(r.bubbles[i].color, r.bubbles[j].color,
                                                 target: r.target, mode: r.mode)
        var score = ScoreModel()
        let pts = correct ? score.award(exact: exact, d: r.d, elapsed: 3,
                                        softLimit: r.softTimeLimit, streak: 1) : 0
        let lite = RoundResultLite(roundIndex: roundIndex, correct: correct, exact: exact, scoreAwarded: pts)
        let newState = MatchEngine.apply(lite, by: localSlot, to: state)
        state = newState

        audio.handle(correct ? .correct(exact: exact, streak: 1) : .incorrect(livesRemaining: 0))

        Task {
            do {
                try await gameCenter.endTurn(active.gkMatch, state: newState)
                if MatchEngine.isComplete(newState) { recordCompletion(newState) }
                status = MatchEngine.isComplete(newState) ? nil : "Turn sent. It's their move."
            } catch {
                status = "Couldn't send turn: \(error.localizedDescription)"
            }
            submitting = false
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
