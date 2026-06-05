import SwiftUI
import TriAddCore

/// The full Tri-Add experience embedded in an iMessage bubble — the same board,
/// HUD, celebration animations and sound effects as the host app, just with the
/// match facilitated over iMessage instead of Game Center. The recipient plays
/// their whole turn in-bubble (a run of rounds, back to back, with feedback),
/// always sees **their score vs the score to beat**, then sends the result.
struct InMessageGameView: View {
    let initialState: MatchState
    /// The local iMessage participant's identifier (UUID string).
    let localParticipantID: String
    /// Whether the drawer is expanded (compact shows a tappable summary).
    let isExpanded: Bool
    var onRequestExpand: () -> Void
    var onTurnTaken: (MatchState) -> Void

    @State private var state: MatchState
    @State private var audio: InMessageAudio?
    @State private var startIndex: Int = 0
    @State private var roundsThisTurn = 0
    @State private var streak = 0
    @State private var inputLocked = false
    @State private var finished = false

    // Effects
    @State private var banner: Banner?
    @State private var burst: UUID?
    @State private var burstColors: [Color] = []
    @State private var shake: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(initialState: MatchState, localParticipantID: String, isExpanded: Bool,
         onRequestExpand: @escaping () -> Void, onTurnTaken: @escaping (MatchState) -> Void) {
        self.initialState = initialState
        self.localParticipantID = localParticipantID
        self.isExpanded = isExpanded
        self.onRequestExpand = onRequestExpand
        self.onTurnTaken = onTurnTaken
        _state = State(initialValue: initialState)
    }

    private struct Banner: Equatable { let id = UUID(); let title: String; let subtitle: String?; let tint: Color }

    // MARK: - Derived state

    private var localSlot: PlayerSlot {
        state.iMessageOriginatorId == localParticipantID ? .one : .two
    }
    private var isCoop: Bool { state.mode == .coop }

    private var currentIndex: Int {
        isCoop ? state.p1.roundsCompleted + state.p2.roundsCompleted
               : state.progress(for: localSlot).roundsCompleted
    }

    private var turnQuota: Int {
        isCoop ? min(4, max(1, state.totalRounds - startIndex)) : state.totalRounds
    }

    private var matchDone: Bool {
        MatchEngine.isComplete(state) || currentIndex >= state.totalRounds
    }

    private var turnDone: Bool {
        finished || matchDone || roundsThisTurn >= turnQuota
    }

    private var yourScore: Int { state.progress(for: localSlot).score }
    private var theirScore: Int { state.progress(for: localSlot.opponent).score }
    private var theyPlayed: Bool { state.progress(for: localSlot.opponent).roundsCompleted > 0 }

    // MARK: - Body

    var body: some View {
        Group {
            if !isExpanded {
                compactSummary
            } else if turnDone {
                summary
            } else {
                playing
            }
        }
        .onAppear {
            if isExpanded && audio == nil { audio = InMessageAudio() }
            startIndex = currentIndex
        }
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
        .background(AnimatedSpectrumBackground(opacity: 0.12))
        .overlay {
            if let burst {
                ParticleBurst(colors: burstColors, count: 26, spread: 200).id(burst)
            }
        }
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
                    .font(.caption.weight(.bold)).tracking(1)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                scoreChip(label: "YOU", value: "\(yourScore)",
                          tint: .cyan, leading: !isCoop && yourScore >= theirScore)
                if isCoop {
                    scoreChip(label: "STREAK", value: "\(state.sharedStreak)", tint: .orange, leading: false)
                } else {
                    scoreChip(label: "TO BEAT", value: theyPlayed ? "\(theirScore)" : "—",
                              tint: .pink, leading: theyPlayed && theirScore > yourScore)
                }
            }
        }
        .padding(.horizontal, 14)
    }

    private var modePill: some View {
        let tint: Color = isCoop ? .green : .pink
        return Label(isCoop ? "Co-op" : "Versus",
                     systemImage: isCoop ? "person.2.fill" : "flag.checkered")
            .font(.caption.weight(.heavy))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(tint.opacity(0.22)))
            .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
            .foregroundStyle(tint)
    }

    private func scoreChip(label: String, value: String, tint: Color, leading: Bool) -> some View {
        VStack(spacing: 1) {
            Text(label).font(.caption2.weight(.bold)).tracking(1).foregroundStyle(.secondary)
            Text(value).font(.system(size: 26, weight: .heavy, design: .rounded).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(leading ? tint : .primary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(tint.opacity(leading ? 0.18 : 0.08)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(tint.opacity(leading ? 0.9 : 0.25), lineWidth: leading ? 2 : 1))
    }

    @ViewBuilder private var bannerView: some View {
        if let banner {
            VStack(spacing: 2) {
                Text(banner.title).font(.title2.weight(.heavy))
                if let s = banner.subtitle { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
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

    private var compactSummary: some View {
        Button(action: onRequestExpand) {
            HStack(spacing: 12) {
                Image(systemName: isCoop ? "person.2.fill" : "flag.checkered")
                    .font(.title2).foregroundStyle(isCoop ? .green : .pink)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tri-Add \(isCoop ? "Co-op" : "Versus")").font(.headline)
                    Text(matchDone ? "Match complete — tap to view"
                                   : (theyPlayed ? "Beat \(theirScore) — tap to play" : "Tap to take your turn"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
        }
        .buttonStyle(.plain)
    }

    private var summary: some View {
        VStack(spacing: 16) {
            Image(systemName: outcomeIcon).font(.system(size: 52)).foregroundStyle(outcomeTint)
            Text(outcomeText).font(.title2.weight(.heavy)).multilineTextAlignment(.center)
            HStack(spacing: 16) {
                finalScore(name: "You", score: yourScore, win: didLocalWin == true)
                Text("vs").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                finalScore(name: "Them", score: theirScore, win: didLocalWin == false && theyPlayed)
            }
            if !matchDone {
                Button {
                    audio?.playMenuTap()
                    onTurnTaken(state)
                } label: {
                    Label(theyPlayed ? "Send Result" : "Send Challenge", systemImage: "paperplane.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain).padding(.horizontal, 30)
            } else {
                Button {
                    audio?.playMenuTap()
                    onTurnTaken(state)
                } label: {
                    Label("Post Final Result", systemImage: "checkmark.seal.fill")
                        .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(outcomeTint.gradient, in: RoundedRectangle(cornerRadius: 16))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain).padding(.horizontal, 30)
            }
        }
        .padding(.vertical, 24).padding(.horizontal, 16)
        .background(AnimatedSpectrumBackground(opacity: 0.12))
    }

    private func finalScore(name: String, score: Int, win: Bool) -> some View {
        VStack(spacing: 2) {
            Text(name).font(.caption.weight(.bold)).foregroundStyle(.secondary)
            Text("\(score)").font(.system(size: 30, weight: .heavy, design: .rounded).monospacedDigit())
                .foregroundStyle(win ? Color.cyan : .primary)
        }
    }

    private var didLocalWin: Bool? {
        switch state.outcome {
        case .player1Won: return localSlot == .one
        case .player2Won: return localSlot == .two
        case .tied: return nil
        default: return theyPlayed ? yourScore > theirScore : nil
        }
    }

    private var outcomeText: String {
        if isCoop {
            switch state.outcome {
            case .coopSucceeded: return "Co-op win!\nStreak \(state.sharedStreak)"
            case .coopFailed: return "Streak broke at \(state.sharedStreak)"
            default: return "Streak \(state.sharedStreak) — pass it on!"
            }
        }
        if !matchDone { return theyPlayed ? "Your run is in!" : "You set the bar!" }
        switch didLocalWin {
        case .some(true): return "You win! 🎉"
        case .some(false): return "They win"
        case .none: return "Tie game"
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

    // MARK: - Turn logic

    private func takeTurn(_ i: Int, _ j: Int, round r: Round) {
        guard !inputLocked, !turnDone else { return }
        inputLocked = true
        audio?.playColorJoin()

        let correct = r.isSolvedBy(i, j)
        let exact = correct && MixEngine.isExact(r.bubbles[i].color, r.bubbles[j].color,
                                                 target: r.target, mode: r.mode)
        streak = correct ? streak + 1 : 0
        var score = ScoreModel()
        let pts = correct ? score.award(exact: exact, d: r.d, streak: max(1, streak)) : 0
        let lite = RoundResultLite(roundIndex: currentIndex, correct: correct, exact: exact, scoreAwarded: pts)
        state = MatchEngine.apply(lite, by: localSlot, to: state)
        roundsThisTurn += 1

        // Feedback (sound + animation), mirroring the app.
        if correct {
            audio?.playCorrect(exact: exact)
            if exact {
                showBanner(.init(title: "Perfect!", subtitle: streak >= 3 ? "Streak \(streak)" : "+\(pts)", tint: .yellow))
                spawnBurst([.yellow, .orange, .white, .pink])
            } else {
                showBanner(.init(title: "Nice!", subtitle: "+\(pts)", tint: .green))
                spawnBurst([.green, .mint, .cyan, .blue])
            }
        } else {
            audio?.playIncorrect()
            showBanner(.init(title: "Missed", subtitle: isCoop ? "Streak broke" : nil, tint: .red))
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.4)) { shake += 1 } }
        }

        // Co-op: a miss ends the turn (and the streak). Otherwise advance until quota.
        let endNow = isCoop && !correct

        // Brief beat so the celebration reads before the next round / summary.
        let lock = reduceMotion ? 0.35 : 0.6
        DispatchQueue.main.asyncAfter(deadline: .now() + lock) {
            inputLocked = false
            if endNow || roundsThisTurn >= turnQuota || matchDone {
                withAnimation { finished = true }
            }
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
