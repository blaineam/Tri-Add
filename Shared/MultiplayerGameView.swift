import SwiftUI
import TriAddCore

/// The shared, polished turn-based gameplay surface used by BOTH Game Center
/// (`TurnGameView`) and the iMessage extension (`MessagesViewController`).
///
/// Turn model: **one round per turn**, alternating — you solve a single color
/// puzzle, then hand the bubble/match back (send / end turn). Matches every
/// other turn-based iMessage game. The same liquid-glass board, HUD (your score
/// vs the score to beat / shared streak), celebration banners + bursts + shake
/// + sound as solo, then a per-turn hand-off card (or a match-complete summary).
///
/// Themed opaque dark backdrop + forced dark color scheme so it's readable in
/// the Messages extension regardless of the host appearance. Pure SwiftUI +
/// TriAddCore (owns its own `InMessageAudio`) so it links into the extension.
struct MultiplayerGameView: View {
    let initialState: MatchState
    let localSlot: PlayerSlot
    var isExpanded: Bool = true
    var commitTitle: String?
    var onRequestExpand: () -> Void = {}
    var onCommit: (MatchState) -> Void

    @State private var state: MatchState
    @State private var audio: InMessageAudio?
    @State private var playedThisTurn = false
    @State private var lastResult: (correct: Bool, exact: Bool, points: Int)?
    @State private var streak = 0
    @State private var inputLocked = false
    @State private var committed = false

    @State private var banner: Banner?
    @State private var burst: UUID?
    @State private var burstColors: [Color] = []
    @State private var summaryPop = false
    @State private var summaryBurst: UUID?

    /// Display name for a slot — the Game Center alias when present, else the
    /// per-side default ("You" / "Friend").
    private func name(_ slot: PlayerSlot) -> String { state.progress(for: slot).displayName }
    @State private var shake: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initialState: MatchState, localSlot: PlayerSlot, isExpanded: Bool = true,
         commitTitle: String? = nil, onRequestExpand: @escaping () -> Void = {},
         onCommit: @escaping (MatchState) -> Void) {
        self.initialState = initialState
        self.localSlot = localSlot
        self.isExpanded = isExpanded
        self.commitTitle = commitTitle
        self.onRequestExpand = onRequestExpand
        self.onCommit = onCommit
        _state = State(initialValue: initialState)
    }

    private struct Banner: Equatable { let id = UUID(); let title: String; let subtitle: String?; let tint: Color }

    // MARK: - Derived

    private var isCoop: Bool { state.mode == .coop }
    private var currentIndex: Int { MatchTurnScoring.currentIndex(in: state, localSlot: localSlot) }
    private var matchComplete: Bool { MatchEngine.isComplete(state) }
    /// The player's single round for this turn is done (or there's nothing left
    /// to play), so show a hand-off / summary instead of the board.
    private var turnOver: Bool { playedThisTurn || matchComplete || currentIndex >= state.totalRounds }

    private var yourScore: Int { state.progress(for: localSlot).score }
    private var theirScore: Int { state.progress(for: localSlot.opponent).score }
    private var theyPlayed: Bool { state.progress(for: localSlot.opponent).roundsCompleted > 0 }

    // MARK: - Body

    var body: some View {
        ZStack {
            backdrop
            Group {
                if !isExpanded { compactCard }
                else if turnOver { summary }
                else { playing }
            }
        }
        .environment(\.colorScheme, .dark)
        .onAppear { if isExpanded && audio == nil { audio = InMessageAudio() } }
    }

    private var backdrop: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.06), Color(red: 0.10, green: 0.08, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
            AnimatedSpectrumBackground(opacity: 0.16)
        }
        .ignoresSafeArea()
    }

    private var playing: some View {
        VStack(spacing: 10) {
            hud
            let round = MatchEngine.round(for: state, index: currentIndex)
            MixBoardView(round: round, interactive: !inputLocked,
                         previewBudget: round.previewBudget) { i, j in
                takeTurn(i, j, round: round)
            }
            .id(round.id)
            .modifier(ShakeEffect(animatableData: shake))
            .transition(reduceMotion ? .opacity : .asymmetric(
                insertion: .move(edge: .trailing).combined(with: .opacity),
                removal: .scale.combined(with: .opacity)))
        }
        .padding(.vertical, 8)
        .overlay { if let burst { ParticleBurst(colors: burstColors, count: 26, spread: 200).id(burst) } }
        .overlay { bannerView }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: state)
    }

    // MARK: - HUD

    private var hud: some View {
        VStack(spacing: 8) {
            HStack {
                modePill
                Spacer()
                Text("ROUND \(min(currentIndex + 1, state.totalRounds))/\(state.totalRounds)")
                    .font(.caption.weight(.bold)).tracking(1).foregroundStyle(.white.opacity(0.7))
                    .accessibilityIdentifier("mp.round")
            }
            HStack(spacing: 12) {
                scoreChip(label: String(localized: "YOU"), value: "\(yourScore)", tint: .cyan,
                          leading: !isCoop && yourScore >= theirScore, id: "mp.score.you")
                if isCoop {
                    scoreChip(label: String(localized: "STREAK"), value: "\(state.sharedStreak)", tint: .orange, leading: false,
                              id: "mp.score.other")
                } else {
                    scoreChip(label: String(localized: "TO BEAT"), value: theyPlayed ? "\(theirScore)" : "—",
                              tint: .pink, leading: theyPlayed && theirScore > yourScore, id: "mp.score.other")
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private var modePill: some View {
        let tint: Color = isCoop ? .green : .pink
        return Label(isCoop ? String(localized: "Co-op") : String(localized: "Versus"), systemImage: isCoop ? "person.2.fill" : "flag.checkered")
            .font(.caption.weight(.heavy))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.22)))
            .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
            .foregroundStyle(tint)
    }

    private func scoreChip(label: String, value: String, tint: Color, leading: Bool, id: String) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.white.opacity(0.7))
            Text(value).font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(leading ? tint : .white)
                .accessibilityIdentifier(id)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(tint.opacity(leading ? 0.18 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(tint.opacity(leading ? 0.9 : 0.25), lineWidth: leading ? 2 : 1))
    }

    @ViewBuilder private var bannerView: some View {
        if let banner {
            VStack(spacing: 2) {
                Text(banner.title).font(.title2.weight(.heavy))
                if let s = banner.subtitle { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8)) }
            }
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(banner.tint, lineWidth: 2))
            .foregroundStyle(banner.tint)
            .transition(.scale(scale: 0.7).combined(with: .opacity))
            .id(banner.id)
        }
    }

    // MARK: - Compact / summary

    private var compactCard: some View {
        Button(action: onRequestExpand) {
            HStack(spacing: 12) {
                Image(systemName: isCoop ? "person.2.fill" : "flag.checkered")
                    .font(.title2).foregroundStyle(isCoop ? .green : .pink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tri-Add \(isCoop ? String(localized: "Co-op") : String(localized: "Versus"))").font(.headline).foregroundStyle(.white)
                    Text(matchComplete ? "Match complete — tap to view"
                                       : (theyPlayed ? "Beat \(theirScore) — tap to play" : "Tap to take your turn"))
                        .font(.caption).foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.6))
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            // The whole card is the tap target — a plain-style button otherwise
            // only hit-tests its glyphs, so a tap on the Spacer did nothing.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mp.expand")
    }

    @ViewBuilder private var summary: some View {
        if matchComplete { outcomeSummary } else { handoffCard }
    }

    /// Shown after the local player takes their single round and the match is
    /// still going — hand the bubble back to the opponent.
    private var handoffCard: some View {
        VStack(spacing: 16) {
            Image(systemName: "paperplane.circle.fill").font(.system(size: 50)).foregroundStyle(.cyan)
            Text(handoffTitle).font(.title2.weight(.heavy)).foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .accessibilityIdentifier("mp.handoffTitle")
            HStack(spacing: 16) {
                finalScore(String(localized: "You"), yourScore, false)
                Text("vs").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                if isCoop {
                    finalScore(String(localized: "Streak"), state.sharedStreak, true)
                } else {
                    finalScore(String(localized: "Them"), theirScore, false)
                }
            }
            commitButton(label: commitTitle ?? String(localized: "Send Turn"), icon: "paperplane.fill", tint: .accentColor)
        }
        .padding(.vertical, 24).padding(.horizontal, 16)
    }

    private var handoffTitle: String {
        guard let r = lastResult else { return String(localized: "Your turn's in!") }
        if isCoop { return r.correct ? String(localized: "Streak \(state.sharedStreak)!") : String(localized: "Streak broke") }
        return r.exact ? String(localized: "Perfect — +\(r.points)!") : (r.correct ? String(localized: "Nice — +\(r.points)!") : String(localized: "Missed!"))
    }

    private var outcomeSummary: some View {
        VStack(spacing: 16) {
            Image(systemName: outcomeIcon).font(.system(size: 60)).foregroundStyle(outcomeTint)
                .shadow(color: outcomeTint.opacity(0.6), radius: 16)
                .scaleEffect(summaryPop ? 1 : 0.3)
                .rotationEffect(.degrees(summaryPop ? 0 : -25))
            Text(outcomeText).font(.system(size: 30, weight: .black, design: .rounded))
                .foregroundStyle(.white).multilineTextAlignment(.center)
                .scaleEffect(summaryPop ? 1 : 0.6).opacity(summaryPop ? 1 : 0)
                .accessibilityIdentifier("mp.outcome")
            if !isCoop {
                HStack(spacing: 16) {
                    finalScore(name(localSlot), yourScore, didLocalWin == true)
                    Text("vs").font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.6))
                    finalScore(name(localSlot.opponent), theirScore, didLocalWin == false && theyPlayed)
                }
                .opacity(summaryPop ? 1 : 0)
            }
            commitButton(label: commitTitle ?? String(localized: "Post Final Result"), icon: "checkmark.seal.fill", tint: outcomeTint)
                .opacity(summaryPop ? 1 : 0)
        }
        .padding(.vertical, 24).padding(.horizontal, 16)
        .overlay {
            if let summaryBurst {
                ParticleBurst(colors: burstColors, count: 48, spread: 320, shapeKind: .confetti)
                    .id(summaryBurst).allowsHitTesting(false)
            }
        }
        .onAppear {
            withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { summaryPop = true }
            // Celebrate a win (or a co-op success) with a confetti burst.
            let won = didLocalWin == true || (isCoop && state.outcome == .coopSucceeded)
            if won {
                burstColors = [.yellow, .orange, .pink, .white, .cyan]
                summaryBurst = UUID()
                audio?.playLifeGained()
            }
        }
    }

    private func commitButton(label: String, icon: String, tint: Color) -> some View {
        Button {
            guard !committed else { return }
            committed = true
            audio?.playMenuTap()
            onCommit(state)
        } label: {
            Label(label, systemImage: icon)
                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                .foregroundStyle(.white)
                .contentShape(Rectangle())
        }
        .glassEffect(.regular.tint(tint).interactive(), in: .rect(cornerRadius: 16))
        .buttonStyle(.plain).padding(.horizontal, 30)
        .opacity(committed ? 0.5 : 1).disabled(committed)
        .accessibilityIdentifier("mp.commit")
    }

    private func finalScore(_ name: String, _ v: Int, _ win: Bool) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.white.opacity(0.7))
            Text("\(v)").font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(win ? Color.cyan : .white)
        }
    }

    private var didLocalWin: Bool? {
        switch state.outcome {
        case .player1Won: return localSlot == .one
        case .player2Won: return localSlot == .two
        case .tied: return nil
        default: return nil
        }
    }
    private var outcomeText: String {
        if isCoop {
            switch state.outcome {
            case .coopSucceeded: return String(localized: "Co-op win!\nStreak \(state.sharedStreak)")
            case .coopFailed: return String(localized: "Streak broke at \(state.sharedStreak)")
            default: return String(localized: "Streak \(state.sharedStreak)")
            }
        }
        switch didLocalWin {
        case .some(true): return String(localized: "You win! 🎉")
        case .some(false): return String(localized: "\(name(localSlot.opponent)) wins")
        case .none: return String(localized: "Tie game")
        }
    }
    private var outcomeIcon: String {
        if isCoop { return state.outcome == .coopFailed ? "heart.slash.fill" : "person.2.fill" }
        switch didLocalWin {
        case .some(true): return "trophy.fill"
        case .some(false): return "flag.checkered"
        case .none: return "equal.circle.fill"
        }
    }
    private var outcomeTint: Color {
        if isCoop { return state.outcome == .coopFailed ? .red : .green }
        switch didLocalWin {
        case .some(true): return .yellow
        case .some(false): return .pink
        case .none: return .gray
        }
    }

    // MARK: - Turn logic (one round, then hand off)

    private func takeTurn(_ i: Int, _ j: Int, round r: Round) {
        guard !inputLocked, !turnOver else { return }
        inputLocked = true
        audio?.playColorJoin()

        let turn = MatchTurnScoring.takeTurn(pair: i, j, round: r, streak: streak,
                                             localSlot: localSlot, state: state)
        let correct = turn.result.correct, exact = turn.result.exact, pts = turn.result.scoreAwarded
        streak = turn.streak
        state = turn.state
        lastResult = (correct, exact, pts)

        if correct {
            audio?.playCorrect(exact: exact)
            if exact {
                showBanner(.init(title: String(localized: "Perfect!"), subtitle: "+\(pts)", tint: .yellow))
                spawnBurst([.yellow, .orange, .white, .pink])
            } else {
                showBanner(.init(title: String(localized: "Nice!"), subtitle: "+\(pts)", tint: .green))
                spawnBurst([.green, .mint, .cyan, .blue])
            }
        } else {
            audio?.playIncorrect()
            showBanner(.init(title: String(localized: "Missed"), subtitle: isCoop ? String(localized: "Streak broke") : nil, tint: .red))
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.4)) { shake += 1 } }
        }

        let lock = reduceMotion ? 0.5 : 0.85
        DispatchQueue.main.asyncAfter(deadline: .now() + lock) {
            inputLocked = false
            withAnimation { playedThisTurn = true }
        }
    }

    private func showBanner(_ b: Banner) {
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { banner = b }
        let id = b.id
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
            if banner?.id == id { withAnimation { banner = nil } }
        }
    }
    private func spawnBurst(_ colors: [Color]) {
        guard !reduceMotion else { return }
        burstColors = colors
        burst = UUID()
    }
}
