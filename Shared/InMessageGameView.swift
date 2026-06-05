import SwiftUI
import TriAddCore

/// The full Tri-Add board embedded in an iMessage bubble. Reuses the same
/// `MixBoardView` and `MatchEngine` as the app, so the recipient takes their
/// turn in-bubble without an app redirect. On a completed turn it calls
/// `onTurnTaken` with the updated state for the controller to compose into a
/// reply message.
struct InMessageGameView: View {
    let initialState: MatchState
    /// The local iMessage participant's identifier (UUID string).
    let localParticipantID: String
    /// Whether the drawer is expanded (compact mode shows a summary only).
    let isExpanded: Bool
    var onRequestExpand: () -> Void
    var onTurnTaken: (MatchState) -> Void

    @State private var state: MatchState

    init(initialState: MatchState, localParticipantID: String, isExpanded: Bool,
         onRequestExpand: @escaping () -> Void, onTurnTaken: @escaping (MatchState) -> Void) {
        self.initialState = initialState
        self.localParticipantID = localParticipantID
        self.isExpanded = isExpanded
        self.onRequestExpand = onRequestExpand
        self.onTurnTaken = onTurnTaken
        _state = State(initialValue: initialState)
    }

    private var localSlot: PlayerSlot {
        state.iMessageOriginatorId == localParticipantID ? .one : .two
    }

    private var roundIndex: Int {
        switch state.mode {
        case .coop: return state.p1.roundsCompleted + state.p2.roundsCompleted
        case .competitive: return state.progress(for: localSlot).roundsCompleted
        }
    }

    private var done: Bool {
        MatchEngine.isComplete(state) || roundIndex >= state.totalRounds
    }

    var body: some View {
        VStack(spacing: 12) {
            if !isExpanded {
                compactSummary
            } else if done {
                summary
            } else {
                Text(state.mode == .coop ? "Co-op — keep the streak alive" : "Your turn — beat their score")
                    .font(.subheadline.weight(.semibold))
                MixBoardView(round: MatchEngine.round(for: state, index: roundIndex)) { i, j in
                    takeTurn(i, j)
                }
                .padding(.horizontal)
            }
        }
        .padding(.vertical)
    }

    private var compactSummary: some View {
        Button(action: onRequestExpand) {
            VStack(spacing: 6) {
                Image(systemName: "paintpalette.fill").font(.title)
                Text("Tri-Add \(state.mode == .coop ? "Co-op" : "Versus")").font(.headline)
                Text(done ? "Match complete — tap to view" : "Tap to take your turn")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity).padding()
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(spacing: 8) {
            Image(systemName: "flag.checkered.circle.fill").font(.system(size: 44)).foregroundStyle(.orange)
            Text(outcomeText).font(.headline).multilineTextAlignment(.center)
        }
    }

    private var outcomeText: String {
        switch state.outcome {
        case .coopSucceeded: return "Co-op done! Streak \(state.sharedStreak)"
        case .coopFailed: return "Streak broke at \(state.sharedStreak)"
        case .player1Won: return localSlot == .one ? "You win!" : "They win"
        case .player2Won: return localSlot == .two ? "You win!" : "They win"
        case .tied: return "Tie game"
        case .inProgress: return "Waiting for the other player"
        }
    }

    private func takeTurn(_ i: Int, _ j: Int) {
        let r = MatchEngine.round(for: state, index: roundIndex)
        let correct = r.isSolvedBy(i, j)
        let exact = correct && MixEngine.isExact(r.bubbles[i].color, r.bubbles[j].color,
                                                 target: r.target, mode: r.mode)
        var score = ScoreModel()
        let pts = correct ? score.award(exact: exact, d: r.d, elapsed: 3,
                                        softLimit: r.softTimeLimit, streak: 1) : 0
        let lite = RoundResultLite(roundIndex: roundIndex, correct: correct, exact: exact, scoreAwarded: pts)
        let newState = MatchEngine.apply(lite, by: localSlot, to: state)
        state = newState
        onTurnTaken(newState)
    }
}
