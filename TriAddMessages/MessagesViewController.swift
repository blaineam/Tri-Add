import UIKit
import SwiftUI
import Messages
import TriAddCore

/// iMessage extension host. Starts a new Tri-Add match or continues an existing
/// one in-bubble, composing the updated `MatchState` into an MSMessage URL via
/// `MatchPayloadCodec`. Reuses `InMessageGameView` (which embeds the same
/// `MixBoardView`/`MatchEngine` as the app).
final class MessagesViewController: MSMessagesAppViewController {

    private var hosting: UIHostingController<AnyView>?
    /// True while the local player is mid-turn in the expanded board — used to
    /// bounce back to expanded if the tray gets collapsed so a swipe-down doesn't
    /// abandon a turn in progress (mirrors Pinline/Ridgeshot/Wise Flyer).
    private var isPlayingTurn = false
    /// Set right after the local player sends a turn. `selectedMessage` lags
    /// briefly behind the real state, so this forces a "waiting" view instead of
    /// re-offering the turn the player just took. Cleared on the next fresh
    /// activation (mirrors Pinline/Ridgeshot/Wise Flyer).
    private var didJustSendTurn = false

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
    private func resolveLocalSlot(_ state: MatchState, localID: String) -> PlayerSlot {
        #if targetEnvironment(simulator)
        return state.currentTurn
        #else
        return state.iMessageOriginatorId == localID ? .one : .two
        #endif
    }

    private func present(for conversation: MSConversation, style: MSMessagesAppPresentationStyle) {
        let localID = conversation.localParticipantIdentifier.uuidString

        // Screenshot mode (set out-of-band by the capture script): render a
        // seeded scene so App Store iMessage screenshots show real in-bubble play.
        if let mode = UserDefaults.standard.string(forKey: "triaddIMessageScreenshotMode") {
            if mode == "menu" {
                // The expanded new-match setup (mode + rounds + first turn).
                isPlayingTurn = false
                requestPresentationStyle(.expanded)
                setRoot(AnyView(NewMatchView(isExpanded: true, onRequestExpand: {}, onStart: { _, _ in })))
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
            ))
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
            let pendingProgress = IMessageMatchBridge.progress(in: pending)
            let bubbleReflects = existing.map {
                $0.id == pending.id && IMessageMatchBridge.progress(in: $0) >= pendingProgress
            } ?? false
            let sameOrNoMatch = existing == nil || existing?.id == pending.id
            if bubbleReflects {
                IMessageMatchBridge.clearPendingTurn()      // turn landed in the chat → fall through
            } else if sameOrNoMatch {
                let localSlot = resolveLocalSlot(pending, localID: localID)
                isPlayingTurn = false
                setRoot(AnyView(PendingTurnView(state: pending, localSlot: localSlot,
                    onResend: { [weak self] in self?.send(pending, in: conversation) })))
                return
            }
            // else: a different match is in the bubble — leave pending, play this one.
        }

        let root: AnyView
        if let state = existing {
            let localSlot = resolveLocalSlot(state, localID: localID)
            let complete = MatchEngine.isComplete(state)
            let myTurn = !didJustSendTurn && IMessageMatchBridge.isLocalTurn(in: state, localSlot: localSlot)

            if state.rematchDeclined {
                // Opponent declined our rematch.
                isPlayingTurn = false
                root = AnyView(RematchResultView(declined: true, onNewMatch: { [weak self] in
                    self?.startMatch(mode: state.mode, rounds: state.totalRounds, localID: localID, in: conversation)
                }))
            } else if state.rematchInvite {
                isPlayingTurn = false
                let inviteView = AnyView(RematchInviteView(
                    state: state,
                    onAccept: { [weak self] in
                        self?.startMatch(mode: state.mode, rounds: state.totalRounds, localID: localID, in: conversation)
                    },
                    onDecline: { [weak self] in
                        self?.sendRematchDecline(state, localID: localID, in: conversation)
                    }))
                #if targetEnvironment(simulator)
                root = inviteView   // single identity in the sim — always allow accept/decline
                #else
                // The requester sees "waiting"; the recipient gets accept/decline.
                root = state.iMessageOriginatorId == localID
                    ? AnyView(RematchResultView(declined: false, onNewMatch: {}))
                    : inviteView
                #endif
            } else if complete {
                isPlayingTurn = false
                root = AnyView(MatchOverView(state: state, localSlot: localSlot,
                                             isExpanded: style == .expanded,
                                             onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                                             onRematch: { [weak self] in
                                                 self?.sendRematchInvite(of: state, localID: localID, in: conversation)
                                             }))
            } else if myTurn {
                isPlayingTurn = style == .expanded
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
            } else {
                // Not your turn — show a read-only waiting view so play can't be
                // forced out of turn.
                isPlayingTurn = false
                root = AnyView(WaitingView(state: state, localSlot: localSlot))
            }
        } else {
            isPlayingTurn = false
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
        setRoot(root)
    }

    private func setRoot(_ view: AnyView) {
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

    private func decodeState(from message: MSMessage?) -> MatchState? {
        guard let url = message?.url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let payload = comps.queryItems?.first(where: { $0.name == "s" })?.value
        else { return nil }
        return MatchPayloadCodec.decode(payload)
    }

    private func startMatch(mode: MatchMode, rounds: Int, localID: String, in conversation: MSConversation) {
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
        setRoot(root)
    }

    /// Send a rematch INVITE (same mode/rounds, no live game) for the opponent to
    /// accept or decline — instead of starting a new game unilaterally.
    private func sendRematchInvite(of prior: MatchState, localID: String, in conversation: MSConversation) {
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
    private func sendRematchDecline(_ invite: MatchState, localID: String, in conversation: MSConversation) {
        var declined = invite
        declined.rematchInvite = false
        declined.rematchDeclined = true
        insert(declined, caption: String(localized: "Maybe next time! 🎨"), subcaption: String(localized: "Rematch declined"),
               trailing: invite.mode == .coop ? String(localized: "Co-op") : String(localized: "Versus"), in: conversation)
    }

    /// Insert a state-carrying bubble with a custom caption (used for rematch
    /// invites/declines, which aren't normal turns).
    private func insert(_ state: MatchState, caption: String, subcaption: String,
                        trailing: String, in conversation: MSConversation) {
        let senderSlot: PlayerSlot =
            state.iMessageOriginatorId == conversation.localParticipantIdentifier.uuidString ? .one : .two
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

    private func send(_ state: MatchState, in conversation: MSConversation) {
        isPlayingTurn = false
        didJustSendTurn = true
        // Save as a pending turn so a deleted/unsent draft can be re-sent (not
        // replayed). Progress is recorded only when a bubble is actually received
        // (in present), so an unsent turn never counts as played.
        IMessageMatchBridge.savePendingTurn(state)
        let senderSlot: PlayerSlot =
            state.iMessageOriginatorId == conversation.localParticipantIdentifier.uuidString ? .one : .two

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

    private func caption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        if MatchEngine.isComplete(state) {
            switch state.outcome {
            case .coopSucceeded: return String(localized: "We did it! Co-op streak \(state.sharedStreak) 🎨")
            case .coopFailed: return String(localized: "Streak broke at \(state.sharedStreak) — rematch?")
            case .player1Won: return senderSlot == .one ? String(localized: "I win! 🏆 Rematch?") : String(localized: "You win! 🏆")
            case .player2Won: return senderSlot == .two ? String(localized: "I win! 🏆 Rematch?") : String(localized: "You win! 🏆")
            case .tied: return String(localized: "Dead tie — rematch? 🎨")
            default: return String(localized: "Tri-Add match complete")
            }
        }
        if state.mode == .coop {
            return String(localized: "Streak \(state.sharedStreak) — your move! 🎨")
        }
        return String(localized: "Beat my \(state.progress(for: senderSlot).score)! 🎨")
    }

    private func subcaption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        if state.mode == .coop {
            return String(localized: "Together: \(state.p1.score + state.p2.score) pts")
        }
        let mine = state.progress(for: senderSlot).score
        let theirs = state.progress(for: senderSlot.opponent).score
        let played = state.progress(for: senderSlot.opponent).roundsCompleted > 0
        return played ? String(localized: "Score to beat: \(mine)  (they had \(theirs))") : String(localized: "Score to beat: \(mine)")
    }
}

/// New-match setup shown when no match is attached to the bubble — pick a mode
/// (Versus / Co-op) and a round cap, then take the first turn. Mirrors the main
/// app's Game Center lobby options, styled cohesively with the game.
private struct NewMatchView: View {
    let isExpanded: Bool
    var onRequestExpand: () -> Void
    var onStart: (MatchMode, Int) -> Void
    @State private var mode: MatchMode = .competitive
    @State private var rounds = 8

    var body: some View {
        ZStack {
            IMessageLandingBackground()
            if isExpanded {
                VStack(spacing: 14) {
                    TriAddWordmark(compact: false)
                    MatchSetupView(mode: $mode, rounds: $rounds,
                                   ctaTitle: String(localized: "Take the First Turn"), ctaIcon: "play.fill") {
                        onStart(mode, rounds)
                    }
                }
                .padding(20)
            } else {
                Button(action: onRequestExpand) {
                    VStack(spacing: 12) {
                        TriAddWordmark(compact: true)
                        Label("Start a Match", systemImage: "play.fill")
                            .font(.system(size: 15, weight: .heavy, design: .rounded))
                            .padding(.horizontal, 22).padding(.vertical, 11)
                            .background(LinearGradient(colors: [.cyan, .blue],
                                                       startPoint: .leading, endPoint: .trailing),
                                        in: Capsule())
                            .foregroundStyle(.white)
                            .shadow(color: .blue.opacity(0.5), radius: 10, y: 4)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
    }
}


/// Shown when it's NOT the local player's turn — read-only standing so play
/// can't be forced out of turn (anti-cheat gate).
private struct WaitingView: View {
    let state: MatchState
    let localSlot: PlayerSlot
    private var isCoop: Bool { state.mode == .coop }
    private var yourScore: Int { state.progress(for: localSlot).score }
    private var theirScore: Int { state.progress(for: localSlot.opponent).score }

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "hourglass")
                .font(.system(size: 44)).foregroundStyle(.secondary)
                .symbolEffect(.pulse, options: .repeating)
            Text("Waiting for your opponent")
                .font(.headline).multilineTextAlignment(.center)
            if isCoop {
                Text("Shared streak: \(state.sharedStreak)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            } else {
                HStack(spacing: 16) {
                    score(String(localized: "You"), yourScore)
                    Text("vs").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    score(String(localized: "Them"), theirScore)
                }
            }
            Text("They'll get this bubble to take their turn.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IMessageLandingBackground())
        .environment(\.colorScheme, .dark)
    }

    private func score(_ name: String, _ v: Int) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("\(v)").font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
        }
    }
}

/// Shown when the player has a composed turn that the conversation hasn't caught
/// up to (they deleted the staged message or it never sent). Offers to RE-SEND
/// the turn — never to replay it — until the opponent's turn comes back.
private struct PendingTurnView: View {
    let state: MatchState
    let localSlot: PlayerSlot
    var onResend: () -> Void
    private var isCoop: Bool { state.mode == .coop }
    private var yourScore: Int { state.progress(for: localSlot).score }
    private var theirScore: Int { state.progress(for: localSlot.opponent).score }

    var body: some View {
        ZStack {
            IMessageLandingBackground()
            VStack(spacing: 16) {
                Image(systemName: "paperplane.circle.fill").font(.system(size: 50)).foregroundStyle(.cyan)
                Text("Your turn's ready to send").font(.title2.weight(.heavy))
                    .foregroundStyle(.white).multilineTextAlignment(.center)
                Text("Send it so your opponent can take their turn.")
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                HStack(spacing: 16) {
                    cell(String(localized: "You"), yourScore)
                    Text("vs").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                    cell(isCoop ? String(localized: "Streak") : String(localized: "Them"), isCoop ? state.sharedStreak : theirScore)
                }
                Button(action: onResend) {
                    Label("Send Turn", systemImage: "paperplane.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.white)
                }
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 16))
                .buttonStyle(.plain).padding(.horizontal, 30)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .dark)
    }

    private func cell(_ name: String, _ v: Int) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            Text("\(v)").font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
        }
    }
}

/// Read-only completed-match view with a Rematch CTA (the final result already
/// lives in the bubble, so there's nothing to re-send here).
private struct MatchOverView: View {
    let state: MatchState
    let localSlot: PlayerSlot
    let isExpanded: Bool
    var onRequestExpand: () -> Void
    var onRematch: () -> Void

    private var isCoop: Bool { state.mode == .coop }
    private var yourScore: Int { state.progress(for: localSlot).score }
    private var theirScore: Int { state.progress(for: localSlot.opponent).score }
    private var didLocalWin: Bool? {
        switch state.outcome {
        case .player1Won: return localSlot == .one
        case .player2Won: return localSlot == .two
        case .tied: return nil
        default: return nil
        }
    }
    private var headline: String {
        if isCoop { return state.outcome == .coopSucceeded ? String(localized: "Co-op win! Streak \(state.sharedStreak)") : String(localized: "Streak broke at \(state.sharedStreak)") }
        switch didLocalWin {
        case .some(true): return String(localized: "You win! 🎉")
        case .some(false): return String(localized: "They win")
        case .none: return String(localized: "Tie game")
        }
    }
    private var tint: Color {
        if isCoop { return state.outcome == .coopSucceeded ? .green : .red }
        switch didLocalWin {
        case .some(true): return .yellow
        case .some(false): return .pink
        case .none: return .gray
        }
    }

    var body: some View {
        ZStack {
            IMessageLandingBackground()
            content
        }
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        if !isExpanded {
            Button(action: onRequestExpand) {
                HStack(spacing: 12) {
                    Image(systemName: "flag.checkered").font(.title2).foregroundStyle(tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Match complete").font(.headline)
                        Text(headline).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(); Image(systemName: "chevron.right").foregroundStyle(.secondary)
                }
                .padding(.horizontal, 18).padding(.vertical, 14)
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: 16) {
                Image(systemName: isCoop ? "person.2.fill" : "flag.checkered")
                    .font(.system(size: 50)).foregroundStyle(tint)
                Text(headline).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                if !isCoop {
                    HStack(spacing: 16) {
                        scoreCol(String(localized: "You"), yourScore, didLocalWin == true)
                        Text("vs").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        scoreCol(String(localized: "Them"), theirScore, didLocalWin == false)
                    }
                }
                Button(action: onRematch) {
                    Label("Rematch", systemImage: "arrow.clockwise")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.white)
                }
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 16))
                .buttonStyle(.plain).padding(.horizontal, 30)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scoreCol(_ name: String, _ v: Int, _ win: Bool) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("\(v)").font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(win ? Color.cyan : .primary)
        }
    }
}

/// Rematch invite — the recipient accepts (starts a fresh match, they go first)
/// or declines (notifies the requester).
private struct RematchInviteView: View {
    let state: MatchState
    var onAccept: () -> Void
    var onDecline: () -> Void
    private var isCoop: Bool { state.mode == .coop }
    var body: some View {
        ZStack {
            IMessageLandingBackground()
            VStack(spacing: 16) {
                Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                    .font(.system(size: 52)).foregroundStyle(.cyan)
                Text("Rematch?").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                Text("\(isCoop ? String(localized: "Co-op") : String(localized: "Versus")) · \(state.totalRounds) rounds")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                HStack(spacing: 12) {
                    Button(action: onDecline) {
                        Text("Decline").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16)).buttonStyle(.plain)
                    Button(action: onAccept) {
                        Label("Accept", systemImage: "checkmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.tint(.green).interactive(), in: .rect(cornerRadius: 16)).buttonStyle(.plain)
                }
                .padding(.horizontal, 22).padding(.top, 4)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Shown to the rematch requester: "waiting" until accepted, or "declined".
private struct RematchResultView: View {
    let declined: Bool
    var onNewMatch: () -> Void
    var body: some View {
        ZStack {
            IMessageLandingBackground()
            VStack(spacing: 14) {
                Image(systemName: declined ? "hand.wave.fill" : "hourglass")
                    .font(.system(size: 48)).foregroundStyle(declined ? .pink : .secondary)
                    .symbolEffect(.pulse, options: declined ? .nonRepeating : .repeating)
                Text(declined ? "Rematch declined" : "Rematch sent!")
                    .font(.title2.weight(.heavy)).foregroundStyle(.white)
                Text(declined ? "Maybe next time." : "Waiting for them to accept…")
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                if declined {
                    Button(action: onNewMatch) {
                        Label("New Match", systemImage: "play.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 16))
                    .buttonStyle(.plain).padding(.horizontal, 30)
                }
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Renders a themed score-card thumbnail for the message bubble: Tri-Add
/// spectrum background, the brand RGB-merge mark, and the headline score to beat.
private enum BubbleArtwork {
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
