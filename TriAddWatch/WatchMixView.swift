import SwiftUI
import WatchKit
import TriAddCore

/// Simplified tap-to-mix Tri-Add for Apple Watch. Tap two bubbles to combine
/// them; match the target. Reuses the same `GameSession` engine as the phone,
/// with haptic feedback instead of procedural music.
struct WatchMixView: View {
    @State private var session = GameSession(seed: UInt64.random(in: .min ... .max))
    @State private var started = false
    @State private var firstPick: Int?
    @State private var flash: FlashKind?
    @State private var gameOver = false

    enum FlashKind { case correct, wrong }

    private var defaults: UserDefaults { SharedDefaults.resolved }

    var body: some View {
        Group {
            if gameOver {
                gameOverView
            } else if let round = session.current {
                playing(round)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            session.start()
        }
    }

    private func playing(_ round: Round) -> some View {
        VStack(spacing: 6) {
            HStack {
                ForEach(0..<session.state.lives.current, id: \.self) { _ in
                    Image(systemName: "heart.fill").foregroundStyle(.red).font(.caption2)
                }
                Spacer()
                Text("\(session.state.score.score)").font(.caption.monospacedDigit().weight(.bold))
            }
            RoundedRectangle(cornerRadius: 8)
                .fill(round.target.swiftUIColor)
                .frame(height: 38)
                .overlay(Text(round.mode.shortLabel).font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.bestForeground(on: round.target)))
            HStack(spacing: 8) {
                ForEach(Array(round.bubbles.enumerated()), id: \.element.id) { idx, bubble in
                    Circle()
                        .fill(bubble.color.swiftUIColor)
                        .overlay(Circle().strokeBorder(firstPick == idx ? Color.accentColor : .white.opacity(0.5),
                                                       lineWidth: firstPick == idx ? 3 : 1))
                        .frame(height: 44)
                        .onTapGesture { pick(idx) }
                }
            }
        }
        .padding(.horizontal, 6)
        .overlay { flashOverlay }
    }

    private var gameOverView: some View {
        VStack(spacing: 8) {
            Text("Game Over").font(.headline)
            Text("\(session.state.score.score)").font(.title2.weight(.heavy))
            Button("Play Again") { restart() }.buttonStyle(.borderedProminent)
        }
    }

    @ViewBuilder private var flashOverlay: some View {
        if let flash {
            Image(systemName: flash == .correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 50))
                .foregroundStyle(flash == .correct ? .green : .red)
                .transition(.scale.combined(with: .opacity))
        }
    }

    private func pick(_ idx: Int) {
        guard let round = session.current else { return }
        guard let first = firstPick else {
            firstPick = idx
            WKInterfaceDevice.current().play(.click)
            return
        }
        if first == idx { firstPick = nil; return }

        let correct = round.isSolvedBy(first, idx)
        _ = session.submit(pair: BubblePair(first, idx), elapsed: 3)
        firstPick = nil
        showFlash(correct ? .correct : .wrong)
        WKInterfaceDevice.current().play(correct ? .success : .failure)

        if session.current == nil {
            commitScore()
            gameOver = true
        }
    }

    private func showFlash(_ kind: FlashKind) {
        withAnimation { flash = kind }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            withAnimation { flash = nil }
        }
    }

    private func commitScore() {
        let best = defaults.integer(forKey: SharedDefaults.kBestScore)
        if session.state.score.score > best {
            defaults.set(session.state.score.score, forKey: SharedDefaults.kBestScore)
        }
    }

    private func restart() {
        session = GameSession(seed: UInt64.random(in: .min ... .max))
        session.start()
        gameOver = false
        firstPick = nil
    }
}
