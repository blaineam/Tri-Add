import SwiftUI
import TriAddCore

// The iMessage extension's non-game screens (new match, waiting, pending
// re-send, match over, rematch invite / result). They live in Shared/ so the
// app target compiles them too: the DEBUG UI-test host scene renders each one
// in-app with a seeded match, since driving the real Messages app is not
// deterministic. `MessagesViewController` decides which one to show.

/// New-match setup shown when no match is attached to the bubble — pick a mode
/// (Versus / Co-op) and a round cap, then take the first turn. Mirrors the main
/// app's Game Center lobby options, styled cohesively with the game.
struct NewMatchView: View {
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
                .accessibilityIdentifier("imsg.newMatch.start")
            }
        }
    }
}


/// Shown when it's NOT the local player's turn — read-only standing so play
/// can't be forced out of turn (anti-cheat gate).
struct WaitingView: View {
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
                .accessibilityIdentifier("imsg.waiting.title")
            if isCoop {
                Text("Shared streak: \(state.sharedStreak)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
            } else {
                HStack(spacing: 16) {
                    score(String(localized: "You"), yourScore, id: "imsg.waiting.you")
                    Text("vs").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    score(String(localized: "Them"), theirScore, id: "imsg.waiting.them")
                }
            }
            Text("They'll get this bubble to take their turn.")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(IMessageLandingBackground())
        .environment(\.colorScheme, .dark)
    }

    private func score(_ name: String, _ v: Int, id: String) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("\(v)").font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .accessibilityIdentifier(id)
        }
    }
}

/// Shown when the player has a composed turn that the conversation hasn't caught
/// up to (they deleted the staged message or it never sent). Offers to RE-SEND
/// the turn — never to replay it — until the opponent's turn comes back.
struct PendingTurnView: View {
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
                    .accessibilityIdentifier("imsg.pending.title")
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
                .accessibilityIdentifier("imsg.pending.resend")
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
struct MatchOverView: View {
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
                // Whole card is the tap target (plain buttons only hit-test glyphs).
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("imsg.matchOver.expand")
        } else {
            VStack(spacing: 16) {
                Image(systemName: isCoop ? "person.2.fill" : "flag.checkered")
                    .font(.system(size: 50)).foregroundStyle(tint)
                Text(headline).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                    .accessibilityIdentifier("imsg.matchOver.headline")
                if !isCoop {
                    HStack(spacing: 16) {
                        scoreCol(String(localized: "You"), yourScore, didLocalWin == true, id: "imsg.matchOver.you")
                        Text("vs").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                        scoreCol(String(localized: "Them"), theirScore, didLocalWin == false, id: "imsg.matchOver.them")
                    }
                }
                Button(action: onRematch) {
                    Label("Rematch", systemImage: "arrow.clockwise")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .foregroundStyle(.white)
                }
                .accessibilityIdentifier("imsg.matchOver.rematch")
                .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 16))
                .buttonStyle(.plain).padding(.horizontal, 30)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func scoreCol(_ name: String, _ v: Int, _ win: Bool, id: String) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("\(v)").font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(win ? Color.cyan : .primary)
                .accessibilityIdentifier(id)
        }
    }
}

/// Rematch invite — the recipient accepts (starts a fresh match, they go first)
/// or declines (notifies the requester).
struct RematchInviteView: View {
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
                    .accessibilityIdentifier("imsg.rematch.title")
                Text("\(isCoop ? String(localized: "Co-op") : String(localized: "Versus")) · \(state.totalRounds) rounds")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.75))
                    .accessibilityIdentifier("imsg.rematch.detail")
                HStack(spacing: 12) {
                    Button(action: onDecline) {
                        Text("Decline").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16)).buttonStyle(.plain)
                    .accessibilityIdentifier("imsg.rematch.decline")
                    Button(action: onAccept) {
                        Label("Accept", systemImage: "checkmark").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.tint(.green).interactive(), in: .rect(cornerRadius: 16)).buttonStyle(.plain)
                    .accessibilityIdentifier("imsg.rematch.accept")
                }
                .padding(.horizontal, 22).padding(.top, 4)
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .dark)
    }
}

/// Shown to the rematch requester: "waiting" until accepted, or "declined".
struct RematchResultView: View {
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
                    .accessibilityIdentifier("imsg.rematchResult.title")
                Text(declined ? "Maybe next time." : "Waiting for them to accept…")
                    .font(.caption).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                if declined {
                    Button(action: onNewMatch) {
                        Label("New Match", systemImage: "play.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).foregroundStyle(.white)
                    }
                    .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 16))
                    .buttonStyle(.plain).padding(.horizontal, 30)
                    .accessibilityIdentifier("imsg.rematchResult.newMatch")
                }
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .environment(\.colorScheme, .dark)
    }
}
