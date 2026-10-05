import Foundation
import TriAddCore

/// The pure decisions behind the iMessage extension's presentation
/// (`MessagesViewController`): which screen a bubble opens to, what to do with
/// a pending (composed but possibly unsent) turn, and what the outgoing
/// bubble's caption / subcaption say. Kept free of UIKit / Messages so the
/// anti-cheat routing is unit-testable; the view controller maps these values
/// onto views and localized strings.
enum IMessageTurnRouter {

    /// What to do with a saved pending outgoing turn when the extension opens.
    enum PendingAction: Equatable {
        /// No pending turn saved.
        case none
        /// The selected bubble already reflects the pending turn — it landed in
        /// the chat, so drop it and route normally.
        case clearAndContinue
        /// The conversation hasn't caught up (deleted / unsent draft): offer to
        /// RE-SEND the pending turn, never to replay it.
        case offerResend
        /// A different match is in the selected bubble — keep the pending turn
        /// and route the selected match normally.
        case keepAndContinue
    }

    static func pendingAction(pending: MatchState?, bubble: MatchState?) -> PendingAction {
        guard let pending else { return .none }
        let pendingProgress = IMessageMatchBridge.progress(in: pending)
        let bubbleReflects = bubble.map {
            $0.id == pending.id && IMessageMatchBridge.progress(in: $0) >= pendingProgress
        } ?? false
        if bubbleReflects { return .clearAndContinue }
        let sameOrNoMatch = bubble == nil || bubble?.id == pending.id
        return sameOrNoMatch ? .offerResend : .keepAndContinue
    }

    /// The screen a decoded bubble opens to.
    enum Screen: Equatable {
        case newMatch
        case rematchDeclined
        /// `canRespond`: false for the requester (who just waits).
        case rematchInvite(canRespond: Bool)
        case matchOver
        case playTurn
        case waiting
    }

    static func screen(for state: MatchState?, localSlot: PlayerSlot, didJustSendTurn: Bool,
                       isRematchRequester: Bool) -> Screen {
        guard let state else { return .newMatch }
        if state.rematchDeclined { return .rematchDeclined }
        if state.rematchInvite { return .rematchInvite(canRespond: !isRematchRequester) }
        if MatchEngine.isComplete(state) { return .matchOver }
        let myTurn = !didJustSendTurn && IMessageMatchBridge.isLocalTurn(in: state, localSlot: localSlot)
        return myTurn ? .playTurn : .waiting
    }

    /// The slot of whoever is identified by `participantID`, given the match
    /// originator (always player one).
    static func slot(of participantID: String, originatorID: String?) -> PlayerSlot {
        originatorID == participantID ? .one : .two
    }

    enum Caption: Equatable {
        case coopSucceeded(streak: Int)
        case coopFailed(streak: Int)
        case senderWon
        case recipientWon
        case tied
        case complete
        case coopYourMove(streak: Int)
        case beatMyScore(Int)
    }

    static func caption(for state: MatchState, senderSlot: PlayerSlot) -> Caption {
        if MatchEngine.isComplete(state) {
            switch state.outcome {
            case .coopSucceeded: return .coopSucceeded(streak: state.sharedStreak)
            case .coopFailed: return .coopFailed(streak: state.sharedStreak)
            case .player1Won: return senderSlot == .one ? .senderWon : .recipientWon
            case .player2Won: return senderSlot == .two ? .senderWon : .recipientWon
            case .tied: return .tied
            default: return .complete
            }
        }
        if state.mode == .coop { return .coopYourMove(streak: state.sharedStreak) }
        return .beatMyScore(state.progress(for: senderSlot).score)
    }

    enum Subcaption: Equatable {
        case together(Int)
        case scoreToBeat(Int)
        case scoreToBeatVersus(mine: Int, theirs: Int)
    }

    static func subcaption(for state: MatchState, senderSlot: PlayerSlot) -> Subcaption {
        if state.mode == .coop { return .together(state.p1.score + state.p2.score) }
        let mine = state.progress(for: senderSlot).score
        let theirs = state.progress(for: senderSlot.opponent).score
        let played = state.progress(for: senderSlot.opponent).roundsCompleted > 0
        return played ? .scoreToBeatVersus(mine: mine, theirs: theirs) : .scoreToBeat(mine)
    }
}
