import SwiftUI
import TriAddCore

/// Interactive walkthrough that replaces the old guide video. The learner reads
/// each step and, on practice steps, actually drags the correct bubbles together
/// (with a hint highlight) to advance — teaching additive, subtractive, and
/// inversion by doing.
struct WalkthroughView: View {
    var onDone: () -> Void

    @EnvironmentObject private var audio: AudioManager
    private let steps = TutorialScript.steps()
    @State private var index = 0
    @State private var solved = false
    @State private var wrongShake = false

    private var step: TutorialStep { steps[index] }

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Button("Skip") { audio.playMenuTap(); onDone() }
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(index + 1) / \(steps.count)")
                    .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            VStack(spacing: 8) {
                Text(step.title).font(.title.weight(.heavy)).multilineTextAlignment(.center)
                Text(step.body).font(.body).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).padding(.horizontal)
            }

            if let demo = step.demoRound {
                MixBoardView(
                    round: demo,
                    interactive: step.action == .solveRound && !solved,
                    hint: step.action == .solveRound ? demo.solutionPair : nil
                ) { i, j in
                    handleDemoMix(demo: demo, i: i, j: j)
                }
                .padding(.horizontal)
                .modifier(ShakeEffect(animatable: wrongShake ? 1 : 0))
            } else {
                Spacer()
            }

            Spacer()

            if step.action == .tapToContinue || (step.action == .solveRound && solved) {
                Button(action: advance) {
                    Text(index == steps.count - 1 ? "Start Playing" : "Continue")
                        .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 28)
            } else if step.action == .solveRound {
                Text("Drag the two highlighted bubbles together")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical)
    }

    private func handleDemoMix(demo: Round, i: Int, j: Int) {
        if demo.isSolvedBy(i, j) {
            audio.handle(.correct(exact: false, streak: 1))
            withAnimation { solved = true }
        } else {
            audio.handle(.incorrect(livesRemaining: 3))
            withAnimation(.default) { wrongShake.toggle() }
        }
    }

    private func advance() {
        audio.playMenuTap()
        if index == steps.count - 1 { onDone(); return }
        withAnimation {
            index += 1
            solved = false
        }
    }
}

/// Small horizontal shake for wrong tutorial attempts.
struct ShakeEffect: GeometryEffect {
    var animatable: CGFloat
    var animatableData: CGFloat {
        get { animatable }
        set { animatable = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        let translation = 8 * sin(animatable * .pi * 4)
        return ProjectionTransform(CGAffineTransform(translationX: translation, y: 0))
    }
}
