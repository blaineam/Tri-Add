import SwiftUI
import TriAddCore

/// Interactive walkthrough that replaces the old guide video. The learner reads
/// each step and, on practice steps, drags the correct bubbles together (with a
/// hint highlight) to advance — teaching additive, subtractive, and inversion by
/// doing. Elegant: the Tri-Add mark, progress pips, gradient headline, a soft
/// card for the demo board, and celebratory particles on success.
struct WalkthroughView: View {
    var onDone: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverOn
    private let steps = TutorialScript.steps()
    @State private var index = 0
    @State private var solved = false
    @State private var wrongShake: CGFloat = 0
    @State private var burstID: UUID?
    @State private var autoAdvance: Task<Void, Never>?

    private var step: TutorialStep { steps[index] }
    /// Manual pacing: VoiceOver users, and the DEBUG UI tests (whose timing
    /// must not race a reading-time auto-advance), get explicit Continue
    /// buttons and no auto-advance.
    private var manualPacing: Bool { voiceOverOn || UITestMode.isActive }
    private var isLast: Bool { index == steps.count - 1 }

    var body: some View {
        VStack(spacing: 18) {
            header

            VStack(spacing: 10) {
                Text(step.title)
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [.cyan, .purple],
                                                    startPoint: .leading, endPoint: .trailing))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("tutorial.title")
                Text(step.body)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .transition(.opacity)
            .id("text-\(step.id)")

            if let demo = step.demoRound {
                MixBoardView(
                    round: demo,
                    interactive: step.action == .solveRound && !solved,
                    previewBudget: 99,
                    hint: step.action == .solveRound ? demo.solutionPair : nil
                ) { i, j in handleDemoMix(demo: demo, i: i, j: j) }
                .padding(16)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .frame(maxWidth: 560, maxHeight: 460)
                .padding(.horizontal)
                .modifier(ShakeEffect(animatableData: wrongShake))
                .overlay { if let burstID { ParticleBurst(colors: [.green, .mint, .cyan, .yellow], count: 28).id(burstID) } }
                .id("demo-\(step.id)")
                .transition(.scale.combined(with: .opacity))
            } else {
                Spacer(minLength: 12)
                TriAddMark(size: 130)
                    .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                Spacer(minLength: 12)
            }

            Spacer(minLength: 0)
            footer
        }
        .padding(.vertical)
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: index)
        .animation(.spring(response: 0.4, dampingFraction: 0.7), value: solved)
        .onAppear { scheduleAutoAdvanceIfReadOnly() }
        .onChange(of: index) { _, _ in scheduleAutoAdvanceIfReadOnly() }
        .onDisappear { autoAdvance?.cancel() }
    }

    private var header: some View {
        HStack {
            Button("Skip") { audio.playMenuTap(); onDone() }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("tutorial.skip")
            Spacer()
            HStack(spacing: 6) {
                ForEach(steps.indices, id: \.self) { i in
                    Capsule()
                        .fill(i == index ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: i == index ? 20 : 7, height: 7)
                        .animation(.spring(response: 0.3), value: index)
                }
            }
            .uiTestElement("tutorial.pips", value: "\(index + 1)/\(steps.count)")
            Spacer()
            // Balance the Skip button width.
            Text("Skip").font(.subheadline.weight(.medium)).opacity(0)
        }
        .padding(.horizontal)
    }

    @ViewBuilder private var footer: some View {
        if step.action == .tapToContinue {
            Button(action: advance) {
                Text(isLast ? "Start Playing" : "Continue")
                    .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(
                        LinearGradient(colors: [.cyan, .blue], startPoint: .leading, endPoint: .trailing),
                        in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .foregroundStyle(.white)
                    .shadow(color: .blue.opacity(0.4), radius: 12, y: 6)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tutorial.continue")
            .padding(.horizontal, 28)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if step.action == .solveRound {
            // No Continue button on practice steps — a correct mix celebrates
            // and flows to the next slide by itself. Exception: VoiceOver has
            // auto-advance disabled, so it keeps an explicit Continue.
            if solved && manualPacing {
                Button("Continue", action: advance)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("tutorial.continue")
                    .padding(.bottom, 8)
            } else if solved {
                Label("Nice!", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.green)
                    .padding(.bottom, 8)
                    .transition(.scale.combined(with: .opacity))
            } else {
                Label("Drag the highlighted bubbles together", systemImage: "hand.draw.fill")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .padding(.bottom, 8)
            }
        }
    }

    private func handleDemoMix(demo: Round, i: Int, j: Int) {
        if demo.isSolvedBy(i, j) {
            audio.handle(.correct(exact: false, streak: 1))
            burstID = UUID()
            withAnimation { solved = true }
            // Let the celebration land, then move on by itself.
            scheduleAutoAdvance(after: 1.2)
        } else {
            audio.handle(.incorrect(livesRemaining: 3))
            if !reduceMotion { withAnimation(.easeInOut(duration: 0.4)) { wrongShake += 1 } }
        }
    }

    // MARK: - Auto-advance

    /// Read-only slides flow on their own after a reading-time delay; practice
    /// slides wait for a correct mix (scheduled from `handleDemoMix`). VoiceOver
    /// users keep full manual control.
    private func scheduleAutoAdvanceIfReadOnly() {
        guard step.action == .tapToContinue else { return }
        scheduleAutoAdvance(after: readingDelay(for: step))
    }

    /// ~Reading speed with generous floor/ceiling so nobody feels rushed.
    private func readingDelay(for step: TutorialStep) -> Double {
        min(8, max(4, 2 + Double(step.body.count) * 0.045))
    }

    private func scheduleAutoAdvance(after delay: Double) {
        autoAdvance?.cancel()
        guard !manualPacing else { return }
        let target = index
        autoAdvance = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, index == target else { return }
            advance()
        }
    }

    private func advance() {
        autoAdvance?.cancel()
        autoAdvance = nil
        audio.playMenuTap()
        if isLast { onDone(); return }
        withAnimation {
            index += 1
            solved = false
            burstID = nil
        }
    }
}
