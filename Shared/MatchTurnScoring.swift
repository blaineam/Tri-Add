import Foundation
import TriAddCore

/// The pure scoring step behind one multiplayer turn (`MultiplayerGameView`):
/// resolve the chosen pair against the round, score it with the solo
/// `ScoreModel`, and fold the result into the match via `MatchEngine.apply`.
/// Extracted from the view so the turn logic is unit-testable.
enum MatchTurnScoring {

    struct Outcome: Equatable {
        let state: MatchState
        let result: RoundResultLite
        let streak: Int
    }

    /// The round index the local player plays next: co-op shares one sequence
    /// across both players; competitive races each player through their own.
    static func currentIndex(in state: MatchState, localSlot: PlayerSlot) -> Int {
        state.mode == .coop
            ? state.p1.roundsCompleted + state.p2.roundsCompleted
            : state.progress(for: localSlot).roundsCompleted
    }

    static func takeTurn(pair i: Int, _ j: Int, round r: Round, streak: Int,
                         localSlot: PlayerSlot, state: MatchState) -> Outcome {
        let correct = r.isSolvedBy(i, j)
        let exact = correct && MixEngine.isExact(r.bubbles[i].color, r.bubbles[j].color,
                                                 target: r.target, mode: r.mode)
        let newStreak = correct ? streak + 1 : 0
        var score = ScoreModel()
        let pts = correct ? score.award(exact: exact, d: r.d, streak: max(1, newStreak)) : 0
        let lite = RoundResultLite(roundIndex: currentIndex(in: state, localSlot: localSlot),
                                   correct: correct, exact: exact, scoreAwarded: pts)
        return Outcome(state: MatchEngine.apply(lite, by: localSlot, to: state),
                       result: lite, streak: newStreak)
    }
}
