import SwiftUI
import TriAddCore

/// Top status bar: pause, the prominent Level, the mode badge, lives, and the
/// per-round countdown ring. Difficulty is intentionally hidden — it's a
/// behind-the-scenes curve, not something the player should watch.
struct HUDView: View {
    let level: Int
    let lives: Int
    let maxLives: Int
    let mode: MixMode
    let isInverted: Bool
    let timeFraction: Double
    let secondsRemaining: Double
    var onPause: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: onPause) {
                    Image(systemName: "pause.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(spacing: -2) {
                    Text("LEVEL").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(.secondary)
                    Text("\(level)").font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                }
                Spacer()
                ModeIndicatorView(mode: mode, isInverted: isInverted)
            }
            HStack {
                HStack(spacing: 3) {
                    ForEach(0..<maxLives, id: \.self) { i in
                        Image(systemName: i < lives ? "heart.fill" : "heart")
                            .foregroundStyle(i < lives ? .red : .secondary.opacity(0.4))
                            .font(.subheadline)
                            .scaleEffect(i == lives - 1 ? 1.0 : 1.0)
                    }
                }
                Spacer()
                ZStack {
                    CountdownRing(fraction: timeFraction, lineWidth: 5)
                        .frame(width: 40, height: 40)
                }
            }
        }
        .padding(.horizontal)
    }
}
