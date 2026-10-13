import SwiftUI
import TriAddCore

/// Pure presentation rules for the multiplayer turn / result surfaces
/// (`MultiplayerGameView`). Extracted from the view so the headline text,
/// icon and tint for every outcome are unit-testable without rendering.
enum MatchPresentation {

    /// Result of the local player's single round this turn.
    struct TurnResult: Equatable {
        let correct: Bool
        let exact: Bool
        let points: Int
    }

    /// Did the local player win a finished versus match? nil for a tie / not
    /// finished / co-op.
    static func didLocalWin(_ state: MatchState, localSlot: PlayerSlot) -> Bool? {
        switch state.outcome {
        case .player1Won: return localSlot == .one
        case .player2Won: return localSlot == .two
        default: return nil
        }
    }

    static func handoffTitle(state: MatchState, last: TurnResult?) -> String {
        guard let r = last else { return String(localized: "Your turn's in!") }
        if state.mode == .coop {
            return r.correct ? String(localized: "Streak \(state.sharedStreak)!") : String(localized: "Streak broke")
        }
        return r.exact ? String(localized: "Perfect — +\(r.points)!")
            : (r.correct ? String(localized: "Nice — +\(r.points)!") : String(localized: "Missed!"))
    }

    static func outcomeText(state: MatchState, localSlot: PlayerSlot) -> String {
        if state.mode == .coop {
            switch state.outcome {
            case .coopSucceeded: return String(localized: "Co-op win!\nStreak \(state.sharedStreak)")
            case .coopFailed: return String(localized: "Streak broke at \(state.sharedStreak)")
            default: return String(localized: "Streak \(state.sharedStreak)")
            }
        }
        switch didLocalWin(state, localSlot: localSlot) {
        case .some(true): return String(localized: "You win! 🎉")
        case .some(false): return String(localized: "\(state.progress(for: localSlot.opponent).displayName) wins")
        case .none: return String(localized: "Tie game")
        }
    }

    static func outcomeIcon(state: MatchState, localSlot: PlayerSlot) -> String {
        if state.mode == .coop { return state.outcome == .coopFailed ? "heart.slash.fill" : "person.2.fill" }
        switch didLocalWin(state, localSlot: localSlot) {
        case .some(true): return "trophy.fill"
        case .some(false): return "flag.checkered"
        case .none: return "equal.circle.fill"
        }
    }

    static func outcomeTint(state: MatchState, localSlot: PlayerSlot) -> Color {
        if state.mode == .coop { return state.outcome == .coopFailed ? .red : .green }
        switch didLocalWin(state, localSlot: localSlot) {
        case .some(true): return .yellow
        case .some(false): return .pink
        case .none: return .gray
        }
    }

    /// The celebration / miss feedback shown right after the local player's
    /// single round.
    struct TurnFeedback: Equatable {
        let title: String
        let subtitle: String?
        let tint: Color
        /// Particle colors for a hit; nil on a miss (which shakes instead).
        let burstColors: [Color]?
    }

    static func feedback(correct: Bool, exact: Bool, points: Int, isCoop: Bool) -> TurnFeedback {
        if correct && exact {
            return TurnFeedback(title: String(localized: "Perfect!"), subtitle: "+\(points)", tint: .yellow,
                                burstColors: [.yellow, .orange, .white, .pink])
        }
        if correct {
            return TurnFeedback(title: String(localized: "Nice!"), subtitle: "+\(points)", tint: .green,
                                burstColors: [.green, .mint, .cyan, .blue])
        }
        return TurnFeedback(title: String(localized: "Missed"),
                            subtitle: isCoop ? String(localized: "Streak broke") : nil,
                            tint: .red, burstColors: nil)
    }
}
