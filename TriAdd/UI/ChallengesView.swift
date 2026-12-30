import SwiftUI
import TriAddCore

/// The list of challenge packs. Free for everyone to browse; playing one needs
/// it unlocked (bought, the free pick, or Player Won). A locked pack opens the
/// pack sheet instead of starting.
struct ChallengesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var audio: AudioManager
    private let store = PackStore.shared
    private let progress = ChallengeProgress.shared
    @State private var packsRequest: PacksRequest?
    @State private var playing: GamePack?

    var body: some View {
        NavigationStack {
            ZStack {
                AnimatedSpectrumBackground(opacity: 0.2)
                ScrollView {
                    VStack(spacing: 14) {
                        Text("Fixed sets of 20 puzzles, the same for everyone. A miss costs the round, never the run.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        ForEach(GamePack.challengePacks) { pack in row(pack) }
                        Button("Optional Packs") { packsRequest = PacksRequest() }
                            .padding(.top, 8)
                            .accessibilityIdentifier("challenges.packs")
                    }
                    .padding()
                }
            }
            .navigationTitle("Challenges")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("challenges.done")
                }
            }
        }
        .packSheet($packsRequest)
        .fullScreenCover(item: $playing) { pack in
            ChallengePlayView(pack: pack) { playing = nil }
                .environmentObject(audio)
        }
    }

    private func row(_ pack: GamePack) -> some View {
        let unlocked = store.isUnlocked(pack)
        let best = progress.best(for: pack)
        return Button {
            audio.playMenuTap()
            if unlocked { playing = pack } else { packsRequest = PacksRequest(focus: pack) }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: unlocked ? pack.symbol : "lock.fill")
                    .font(.title2).frame(width: 34).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(pack.displayName).font(.headline)
                    Text(pack.summary).font(.footnote).foregroundStyle(.secondary)
                    if let best {
                        HStack(spacing: 2) {
                            ForEach(0..<3, id: \.self) { i in
                                Image(systemName: i < best.stars ? "star.fill" : "star")
                                    .foregroundStyle(i < best.stars ? .yellow : .secondary)
                            }
                            Text(verbatim: " \(best.correct)/\(best.roundCount) · \(best.score)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Best: \(best.correct) of \(best.roundCount), \(best.stars) stars"))
                        .accessibilityIdentifier("challenge.best.\(pack.rawValue)")
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
        .accessibilityIdentifier("challenge.row.\(pack.rawValue)")
        .uiTestValue(unlocked ? "unlocked" : "locked")
    }
}

/// One run through a challenge: 20 fixed rounds, then a result with stars.
struct ChallengePlayView: View {
    let pack: GamePack
    var onClose: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var run: ChallengeRun
    @State private var inputLocked = false
    @State private var lastWasCorrect: Bool?
    @State private var isNewBest = false

    init(pack: GamePack, onClose: @escaping () -> Void) {
        self.pack = pack
        self.onClose = onClose
        _run = State(initialValue: ChallengeRun(pack.challenge ?? ChallengeCatalog.precision))
    }

    var body: some View {
        ZStack {
            AnimatedSpectrumBackground(opacity: 0.14)
            if run.isFinished {
                resultView
            } else if let round = run.current {
                VStack(spacing: 12) {
                    header(round)
                    Spacer(minLength: 0)
                    MixBoardView(round: round, interactive: !inputLocked, previewBudget: round.previewBudget) { i, j in
                        submit(i, j)
                    }
                    .padding(.horizontal)
                    .id(round.id)
                    Spacer(minLength: 0)
                }
                .overlay(alignment: .top) { feedbackBadge }
            }
        }
        .onAppear { if let r = run.current { audio.handle(.roundPresented(r)) } }
        .onDisappear { audio.handle(.gameOver(finalScore: 0, level: 0, maxD: 0)) }
    }

    private func header(_ round: Round) -> some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: { audio.playMenuTap(); onClose() }) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .accessibilityLabel(Text("Close"))
                .accessibilityIdentifier("challenge.close")
                Spacer()
                VStack(spacing: -2) {
                    Text("ROUND").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(.secondary)
                    Text(verbatim: "\(run.index + 1) / \(run.definition.roundCount)")
                        .font(.system(size: 28, weight: .heavy, design: .rounded).monospacedDigit())
                        .accessibilityIdentifier("challenge.round")
                }
                .padding(.horizontal, 20).padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                Spacer()
                ModeIndicatorView(mode: round.mode, isInverted: round.isInversionRound)
                    .uiTestElement("challenge.mode", value: round.mode.shortLabel)
            }
            HStack {
                Text(pack.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "\(run.score)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("challenge.score")
            }
        }
        .padding(.horizontal)
    }

    @ViewBuilder
    private var feedbackBadge: some View {
        if let ok = lastWasCorrect {
            Label(ok ? "Nice!" : "Missed", systemImage: ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.headline)
                .foregroundStyle(ok ? .green : .red)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .glassEffect(.regular, in: .capsule)
                .padding(.top, 96)
                .transition(.opacity)
                .accessibilityIdentifier("challenge.feedback")
                .uiTestValue(ok ? "correct" : "missed")
        }
    }

    private func submit(_ i: Int, _ j: Int) {
        guard !inputLocked, let round = run.current else { return }
        inputLocked = true
        audio.playColorJoin()
        let prevMode = round.mode
        let ok = run.submit(pair: BubblePair(i, j))
        audio.handle(ok ? .correct(exact: false, streak: 0) : .incorrect(livesRemaining: 0))
        withAnimation(.easeInOut(duration: 0.2)) { lastWasCorrect = ok }
        if run.isFinished {
            isNewBest = ChallengeProgress.shared.record(run.result)
            audio.playLogo()
        } else if let next = run.current {
            if next.mode != prevMode { audio.handle(.inversionBegan(to: next.mode)) }
            audio.handle(.roundPresented(next))
        }
        Task {
            try? await Task.sleep(nanoseconds: reduceMotion ? 250_000_000 : 600_000_000)
            withAnimation(.easeInOut(duration: 0.2)) { lastWasCorrect = nil }
            inputLocked = false
        }
    }

    private var resultView: some View {
        let result = run.result
        return VStack(spacing: 18) {
            Spacer()
            Text(isNewBest ? "New Best!" : "Challenge Complete")
                .font(.system(size: 32, weight: .black, design: .rounded))
                .accessibilityIdentifier("challenge.result.title")
            HStack(spacing: 6) {
                ForEach(0..<3, id: \.self) { i in
                    Image(systemName: i < result.stars ? "star.fill" : "star")
                        .font(.system(size: 44))
                        .foregroundStyle(i < result.stars ? .yellow : .secondary)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(result.stars) of 3 stars"))
            .accessibilityIdentifier("challenge.result.stars")
            .uiTestValue("\(result.stars)")
            Text("\(result.correct) of \(result.roundCount) right")
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier("challenge.result.correct")
            Text("Score \(result.score)")
                .font(.headline).foregroundStyle(.secondary)
                .accessibilityIdentifier("challenge.result.score")
            Spacer()
            VStack(spacing: 14) {
                Button {
                    audio.playMenuTap()
                    run = ChallengeRun(run.definition)
                    isNewBest = false
                    if let r = run.current { audio.handle(.roundPresented(r)) }
                } label: {
                    Label("Try Again", systemImage: "arrow.clockwise")
                        .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                        .foregroundStyle(.white).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 18))
                .accessibilityIdentifier("challenge.retry")
                Button { audio.playMenuTap(); onClose() } label: {
                    Label("Back to Challenges", systemImage: "chevron.left")
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
                .accessibilityIdentifier("challenge.back")
            }
            .padding(.horizontal, 28)
            Spacer()
        }
    }
}
