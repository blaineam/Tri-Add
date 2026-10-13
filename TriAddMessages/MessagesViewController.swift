import UIKit
import SwiftUI
import Messages
import TriAddCore
#if TRIADD_UNIT_TESTS
// The unit-test bundle compiles this file directly (the extension has no test
// host) and reaches the Shared/ screens through the host app module.
@testable import Tri_Add
#endif

/// iMessage extension host. Starts a new Tri-Add match or continues an existing
/// one in-bubble, composing the updated `MatchState` into an MSMessage URL via
/// `MatchPayloadCodec`. Reuses `InMessageGameView` (which embeds the same
/// `MixBoardView`/`MatchEngine` as the app).
final class MessagesViewController: MSMessagesAppViewController {

    /// Which screen the controller last put on display. Exposed (read-only) so
    /// the unit tests can assert the conversation-state → screen routing.
    enum DisplayedScreen: Equatable {
        case screenshotMenu, screenshotGame
        case pendingTurn, rematchDeclined, rematchInvite, rematchWaiting
        case matchOver, playTurn, waiting, newMatch, startedMatch
    }
    private(set) var displayedScreen: DisplayedScreen?

    private var hosting: UIHostingController<AnyView>?
    /// True while the local player is mid-turn in the expanded board — used to
    /// bounce back to expanded if the tray gets collapsed so a swipe-down doesn't
    /// abandon a turn in progress (mirrors Pinline/Ridgeshot/Wise Flyer).
    private(set) var isPlayingTurn = false
    /// Set right after the local player sends a turn. `selectedMessage` lags
    /// briefly behind the real state, so this forces a "waiting" view instead of
    /// re-offering the turn the player just took. Cleared on the next fresh
    /// activation (mirrors Pinline/Ridgeshot/Wise Flyer).
    private(set) var didJustSendTurn = false

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        didJustSendTurn = false
        present(for: conversation, style: presentationStyle)
    }

    override func willTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.willTransition(to: presentationStyle)
        if presentationStyle == .compact && isPlayingTurn {
            DispatchQueue.main.async { [weak self] in self?.requestPresentationStyle(.expanded) }
        }
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        if let conversation = activeConversation {
            present(for: conversation, style: presentationStyle)
        }
    }

    override func didStartSending(_ message: MSMessage, conversation: MSConversation) {
        super.didStartSending(message, conversation: conversation)
        // The staged turn was actually sent into the chat — clear the pending
        // re-send so we don't loop offering to send it again.
        IMessageMatchBridge.clearPendingTurn()
    }

    /// The local player's slot. On a real device this is fixed by who originated
    /// the match. The Simulator's Messages harness gives BOTH conversation sides
    /// the SAME participant id, so identity can't tell them apart and the match
    /// deadlocks (each side thinks it's the other's turn). There, treat whoever
    /// opens the bubble as the player whose turn it is, so you can alternate via
    /// the sender toggle. Real devices / TestFlight / App Store keep the identity
    /// rule — this fallback compiles out for them.
    func resolveLocalSlot(_ state: MatchState, localID: String) -> PlayerSlot {
        #if targetEnvironment(simulator)
        return state.currentTurn
        #else
        return IMessageTurnRouter.slot(of: localID, originatorID: state.iMessageOriginatorId)
        #endif
    }

    func present(for conversation: MSConversation, style: MSMessagesAppPresentationStyle) {
        let localID = conversation.localParticipantIdentifier.uuidString

        // Screenshot mode (set out-of-band by the capture script): render a
        // seeded scene so App Store iMessage screenshots show real in-bubble play.
        if let mode = UserDefaults.standard.string(forKey: "triaddIMessageScreenshotMode") {
            if mode == "menu" {
                // The expanded new-match setup (mode + rounds + first turn).
                isPlayingTurn = false
                requestPresentationStyle(.expanded)
                setRoot(AnyView(NewMatchView(isExpanded: true, onRequestExpand: {}, onStart: { _, _ in })), .screenshotMenu)
                return
            }
            let matchMode: MatchMode = mode.contains("coop") ? .coop : .competitive
            // Mid-turn states so screenshots show live play (HUD + board), not a summary.
            let p1: PlayerProgress
            let p2: PlayerProgress
            if matchMode == .coop {
                p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"), roundsCompleted: 2, correctCount: 2, score: 360)
                p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 1, correctCount: 1, score: 180)
            } else {
                p1 = PlayerProgress(slot: .one, displayName: String(localized: "You"), roundsCompleted: 3, correctCount: 3, score: 480)
                p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 8, correctCount: 6, score: 610)
            }
            var state = MatchState(mode: matchMode, seed: 0xC0FFEE_1234, totalRounds: 8,
                                   p1: p1, p2: p2, iMessageOriginatorId: localID)
            state.sharedStreak = 7
            isPlayingTurn = false
            requestPresentationStyle(.expanded)
            setRoot(AnyView(
                MultiplayerGameView(initialState: state, localSlot: .one,
                                    isExpanded: true, onRequestExpand: {}, onCommit: { _ in })
            ), .screenshotGame)
            return
        }

        // Anti-cheat: snap a decoded bubble to the highest-progress state we've
        // seen (ignores a deleted-then-replayed older bubble), and record the
        // resolved progress so future replays are caught too.
        let existing = decodeState(from: conversation.selectedMessage)
            .map { IMessageMatchBridge.resolveIncomingMatch($0) }
        if let state = existing { IMessageMatchBridge.recordMatchProgress(state) }

        // Pending outgoing turn: if the player composed a turn but the
        // conversation hasn't caught up to it (they deleted the staged message,
        // or it never sent), offer to RE-SEND it — never to replay the turn.
        if let pending = IMessageMatchBridge.loadPendingTurn() {
            switch IMessageTurnRouter.pendingAction(pending: pending, bubble: existing) {
            case .clearAndContinue:
                IMessageMatchBridge.clearPendingTurn()      // turn landed in the chat → fall through
            case .offerResend:
                let localSlot = resolveLocalSlot(pending, localID: localID)
                isPlayingTurn = false
                setRoot(AnyView(PendingTurnView(state: pending, localSlot: localSlot,
                    onResend: { [weak self] in self?.send(pending, in: conversation) })), .pendingTurn)
                return
            case .keepAndContinue, .none:
                break   // a different match is in the bubble — leave pending, play this one.
            }
        }

        let root: AnyView
        let screenKind: DisplayedScreen
        if let state = existing {
            let localSlot = resolveLocalSlot(state, localID: localID)
            #if targetEnvironment(simulator)
            let isRematchRequester = false   // single identity in the sim — always allow accept/decline
            #else
            // The requester sees "waiting"; the recipient gets accept/decline.
            let isRematchRequester = state.iMessageOriginatorId == localID
            #endif
            let screen = IMessageTurnRouter.screen(for: state, localSlot: localSlot,
                                                   didJustSendTurn: didJustSendTurn,
                                                   isRematchRequester: isRematchRequester)

            switch screen {
            case .rematchDeclined:
                // Opponent declined our rematch.
                isPlayingTurn = false
                screenKind = .rematchDeclined
                root = AnyView(RematchResultView(declined: true, onNewMatch: { [weak self] in
                    self?.startMatch(mode: state.mode, rounds: state.totalRounds, localID: localID, in: conversation)
                }))
            case .rematchInvite(let canRespond):
                isPlayingTurn = false
                let inviteView = AnyView(RematchInviteView(
                    state: state,
                    onAccept: { [weak self] in
                        self?.startMatch(mode: state.mode, rounds: state.totalRounds, localID: localID, in: conversation)
                    },
                    onDecline: { [weak self] in
                        self?.sendRematchDecline(state, localID: localID, in: conversation)
                    }))
                screenKind = canRespond ? .rematchInvite : .rematchWaiting
                root = canRespond ? inviteView : AnyView(RematchResultView(declined: false, onNewMatch: {}))
            case .matchOver:
                isPlayingTurn = false
                screenKind = .matchOver
                root = AnyView(MatchOverView(state: state, localSlot: localSlot,
                                             isExpanded: style == .expanded,
                                             onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                                             onRematch: { [weak self] in
                                                 self?.sendRematchInvite(of: state, localID: localID, in: conversation)
                                             }))
            case .playTurn:
                isPlayingTurn = style == .expanded
                screenKind = .playTurn
                root = AnyView(
                    MultiplayerGameView(
                        initialState: state,
                        localSlot: localSlot,
                        isExpanded: style == .expanded,
                        onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                        onCommit: { [weak self] newState in
                            self?.send(newState, in: conversation)
                        }
                    )
                )
            case .waiting, .newMatch:
                // Not your turn — show a read-only waiting view so play can't be
                // forced out of turn.
                isPlayingTurn = false
                screenKind = .waiting
                root = AnyView(WaitingView(state: state, localSlot: localSlot))
            }
        } else {
            isPlayingTurn = false
            screenKind = .newMatch
            root = AnyView(
                NewMatchView(
                    isExpanded: style == .expanded,
                    onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                    onStart: { [weak self] mode, rounds in
                        self?.startMatch(mode: mode, rounds: rounds, localID: localID, in: conversation)
                    }
                )
            )
        }
        setRoot(root, screenKind)
    }

    private func setRoot(_ view: AnyView, _ screen: DisplayedScreen) {
        displayedScreen = screen
        hosting?.willMove(toParent: nil)
        hosting?.view.removeFromSuperview()
        hosting?.removeFromParent()
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view0(host)
        host.didMove(toParent: self)
        hosting = host
    }

    private func view0(_ host: UIHostingController<AnyView>) {
        self.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - State <-> MSMessage

    func decodeState(from message: MSMessage?) -> MatchState? {
        guard let url = message?.url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let payload = comps.queryItems?.first(where: { $0.name == "s" })?.value
        else { return nil }
        return MatchPayloadCodec.decode(payload)
    }

    func startMatch(mode: MatchMode, rounds: Int, localID: String, in conversation: MSConversation) {
        IMessageMatchBridge.clearPendingTurn()   // fresh match — drop any stale pending turn
        let seed = UInt64.random(in: .min ... .max)
        let me = PlayerProgress(slot: .one, displayName: String(localized: "You"))
        let them = PlayerProgress(slot: .two, displayName: String(localized: "Friend"))
        let state = MatchState(mode: mode, seed: seed, totalRounds: rounds,
                               p1: me, p2: them, iMessageOriginatorId: localID)
        // Drop straight into the originator's first turn.
        let root = AnyView(
            MultiplayerGameView(initialState: state, localSlot: .one, isExpanded: true,
                                onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                                onCommit: { [weak self] newState in self?.send(newState, in: conversation) })
        )
        isPlayingTurn = true
        requestPresentationStyle(.expanded)
        setRoot(root, .startedMatch)
    }

    /// Send a rematch INVITE (same mode/rounds, no live game) for the opponent to
    /// accept or decline — instead of starting a new game unilaterally.
    func sendRematchInvite(of prior: MatchState, localID: String, in conversation: MSConversation) {
        IMessageMatchBridge.clearPendingTurn()
        let me = PlayerProgress(slot: .one, displayName: String(localized: "You"))
        let them = PlayerProgress(slot: .two, displayName: String(localized: "Friend"))
        let invite = MatchState(mode: prior.mode, seed: UInt64.random(in: .min ... .max),
                                totalRounds: prior.totalRounds, p1: me, p2: them,
                                iMessageOriginatorId: localID, rematchInvite: true)
        insert(invite, caption: String(localized: "Rematch? 🎨"), subcaption: String(localized: "Tap to accept or decline"),
               trailing: prior.mode == .coop ? String(localized: "Co-op") : String(localized: "Versus"), in: conversation)
    }

    /// Decline a rematch invite — let the requester know.
    func sendRematchDecline(_ invite: MatchState, localID: String, in conversation: MSConversation) {
        var declined = invite
        declined.rematchInvite = false
        declined.rematchDeclined = true
        insert(declined, caption: String(localized: "Maybe next time! 🎨"), subcaption: String(localized: "Rematch declined"),
               trailing: invite.mode == .coop ? String(localized: "Co-op") : String(localized: "Versus"), in: conversation)
    }

    /// Insert a state-carrying bubble with a custom caption (used for rematch
    /// invites/declines, which aren't normal turns).
    func insert(_ state: MatchState, caption: String, subcaption: String,
                        trailing: String, in conversation: MSConversation) {
        let senderSlot = IMessageTurnRouter.slot(of: conversation.localParticipantIdentifier.uuidString,
                                                 originatorID: state.iMessageOriginatorId)
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(state))]
        let layout = MSMessageTemplateLayout()
        layout.image = BubbleArtwork.render(for: state, senderSlot: senderSlot)
        layout.caption = caption
        layout.subcaption = subcaption
        layout.trailingCaption = trailing
        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.url = comps.url
        message.layout = layout
        message.summaryText = caption
        conversation.insert(message) { _ in }
        dismiss()
    }

    func send(_ state: MatchState, in conversation: MSConversation) {
        isPlayingTurn = false
        didJustSendTurn = true
        // Save as a pending turn so a deleted/unsent draft can be re-sent (not
        // replayed). Progress is recorded only when a bubble is actually received
        // (in present), so an unsent turn never counts as played.
        IMessageMatchBridge.savePendingTurn(state)
        let senderSlot = IMessageTurnRouter.slot(of: conversation.localParticipantIdentifier.uuidString,
                                                 originatorID: state.iMessageOriginatorId)

        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(state))]

        let layout = MSMessageTemplateLayout()
        layout.image = BubbleArtwork.render(for: state, senderSlot: senderSlot)
        layout.caption = caption(for: state, senderSlot: senderSlot)
        layout.subcaption = subcaption(for: state, senderSlot: senderSlot)
        layout.trailingCaption = state.mode == .coop ? String(localized: "Co-op") : String(localized: "Versus")

        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.url = comps.url
        message.layout = layout
        message.summaryText = caption(for: state, senderSlot: senderSlot)

        conversation.insert(message) { _ in }
        dismiss()
    }

    func caption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        switch IMessageTurnRouter.caption(for: state, senderSlot: senderSlot) {
        case .coopSucceeded(let streak): return String(localized: "We did it! Co-op streak \(streak) 🎨")
        case .coopFailed(let streak): return String(localized: "Streak broke at \(streak) — rematch?")
        case .senderWon: return String(localized: "I win! 🏆 Rematch?")
        case .recipientWon: return String(localized: "You win! 🏆")
        case .tied: return String(localized: "Dead tie — rematch? 🎨")
        case .complete: return String(localized: "Tri-Add match complete")
        case .coopYourMove(let streak): return String(localized: "Streak \(streak) — your move! 🎨")
        case .beatMyScore(let score): return String(localized: "Beat my \(score)! 🎨")
        }
    }

    func subcaption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        switch IMessageTurnRouter.subcaption(for: state, senderSlot: senderSlot) {
        case .together(let total): return String(localized: "Together: \(total) pts")
        case .scoreToBeat(let mine): return String(localized: "Score to beat: \(mine)")
        case .scoreToBeatVersus(let mine, let theirs):
            return String(localized: "Score to beat: \(mine)  (they had \(theirs))")
        }
    }
}

/// Renders a themed score-card thumbnail for the message bubble: Tri-Add
/// spectrum background, the brand RGB-merge mark, and the headline score to beat.
enum BubbleArtwork {
    static func render(for state: MatchState, senderSlot: PlayerSlot) -> UIImage {
        let size = CGSize(width: 540, height: 360)
        let renderer = UIGraphicsImageRenderer(size: size)
        let coop = state.mode == .coop
        let complete = MatchEngine.isComplete(state)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Background gradient.
            let space = CGColorSpaceCreateDeviceRGB()
            let bg = CGGradient(colorsSpace: space,
                                colors: [UIColor(red: 0.07, green: 0.07, blue: 0.10, alpha: 1).cgColor,
                                         UIColor(red: 0.13, green: 0.10, blue: 0.20, alpha: 1).cgColor] as CFArray,
                                locations: [0, 1])!
            cg.drawLinearGradient(bg, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])

            // Brand RGB-merge mark (right side, away from the icon reserve).
            cg.setBlendMode(.screen)
            let mark: [(UIColor, CGPoint)] = [
                (UIColor(red: 1, green: 0.2, blue: 0.85, alpha: 1), CGPoint(x: 380, y: 120)),
                (UIColor(red: 1, green: 0.95, blue: 0.25, alpha: 1), CGPoint(x: 450, y: 120)),
                (UIColor(red: 0.2, green: 0.85, blue: 1, alpha: 1), CGPoint(x: 415, y: 178)),
            ]
            for (c, p) in mark {
                c.setFill(); cg.fillEllipse(in: CGRect(x: p.x - 52, y: p.y - 52, width: 104, height: 104))
            }
            cg.setBlendMode(.normal)

            func draw(_ s: String, _ x: CGFloat, _ y: CGFloat, size fs: CGFloat, weight: UIFont.Weight, color: UIColor) {
                let a: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: fs, weight: weight), .foregroundColor: color]
                (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: a)
            }

            // Title (shifted right past the top-left app-icon reserve).
            draw("TRI-ADD", 120, 30, size: 30, weight: .heavy, color: .white)
            draw(coop ? String(localized: "CO-OP") : String(localized: "VERSUS"), 122, 70, size: 18, weight: .bold,
                 color: coop ? UIColor(red: 0.3, green: 0.9, blue: 0.5, alpha: 1)
                             : UIColor(red: 1, green: 0.4, blue: 0.7, alpha: 1))

            // Headline.
            if complete {
                let txt: String
                switch state.outcome {
                case .coopSucceeded: txt = String(localized: "STREAK \(state.sharedStreak)!")
                case .coopFailed: txt = String(localized: "STREAK \(state.sharedStreak)")
                case .player1Won, .player2Won: txt = String(localized: "MATCH OVER")
                default: txt = String(localized: "TIE GAME")
                }
                draw(txt, 40, 250, size: 40, weight: .heavy, color: .white)
            } else if coop {
                draw(String(localized: "STREAK"), 40, 230, size: 20, weight: .bold, color: .lightGray)
                draw("\(state.sharedStreak)", 40, 252, size: 60, weight: .heavy, color: .white)
            } else {
                draw(String(localized: "SCORE TO BEAT"), 40, 228, size: 20, weight: .bold, color: .lightGray)
                draw("\(state.progress(for: senderSlot).score)", 40, 250, size: 64, weight: .heavy, color: .white)
            }
        }
    }
}
