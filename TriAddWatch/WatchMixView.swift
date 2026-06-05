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
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<session.state.lives.current, id: \.self) { _ in
                    Image(systemName: "heart.fill").foregroundStyle(.red).font(.system(size: 10))
                }
                Spacer(minLength: 4)
                modePill(round.mode)
                Spacer(minLength: 4)
                Text("Lv \(session.state.level)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .fixedSize()
            }
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(round.target.swiftUIColor)
                .frame(height: 34)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1))
                .shadow(color: round.target.swiftUIColor.opacity(0.5), radius: 6)
            HStack(spacing: 10) {
                ForEach(Array(round.bubbles.enumerated()), id: \.element.id) { idx, bubble in
                    glossyCircle(bubble.color, selected: firstPick == idx)
                        .onTapGesture { pick(idx) }
                }
            }
        }
        .padding(.horizontal, 6)
        .overlay { flashOverlay }
    }

    private func modePill(_ mode: MixMode) -> some View {
        let tint: Color = mode == .additive ? .yellow : .purple
        return HStack(spacing: 3) {
            Image(systemName: mode == .additive ? "sun.max.fill" : "paintpalette.fill")
            Text(mode.shortLabel)
        }
        .font(.system(size: 9, weight: .heavy))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.25)))
        .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
        .foregroundStyle(tint)
    }

    private func glossyCircle(_ color: ColorValue, selected: Bool) -> some View {
        Circle()
            .fill(color.swiftUIColor)
            .overlay(
                Circle().fill(RadialGradient(colors: [.white.opacity(0.6), .clear],
                                             center: UnitPoint(x: 0.35, y: 0.28),
                                             startRadius: 1, endRadius: 28)))
            .overlay(Circle().strokeBorder(selected ? Color.accentColor : .white.opacity(0.5),
                                           lineWidth: selected ? 3 : 1))
            .frame(height: 46)
            .shadow(color: color.swiftUIColor.opacity(0.5), radius: selected ? 8 : 4)
    }

    private var gameOverView: some View {
        VStack(spacing: 6) {
            Text("Game Over").font(.headline)
            Text("Level \(session.state.level)")
                .font(.title3.weight(.heavy))
                .foregroundStyle(LinearGradient(colors: [.cyan, .blue],
                                                startPoint: .leading, endPoint: .trailing))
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
        _ = session.submit(pair: BubblePair(first, idx))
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
        if session.state.score.score > defaults.integer(forKey: SharedDefaults.kBestScore) {
            defaults.set(session.state.score.score, forKey: SharedDefaults.kBestScore)
        }
        if session.state.level > defaults.integer(forKey: SharedDefaults.kBestLevel) {
            defaults.set(session.state.level, forKey: SharedDefaults.kBestLevel)
        }
    }

    private func restart() {
        session = GameSession(seed: UInt64.random(in: .min ... .max))
        session.start()
        gameOver = false
        firstPick = nil
    }
}
