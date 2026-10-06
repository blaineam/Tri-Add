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
    var onPause: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Button(action: onPause) {
                    Image(systemName: "pause.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("hud.pause")
                Spacer()
                VStack(spacing: -2) {
                    Text("LEVEL").font(.caption2.weight(.bold)).tracking(2).foregroundStyle(.secondary)
                    Text("\(level)").font(.system(size: 34, weight: .heavy, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .accessibilityIdentifier("hud.level")
                }
                .padding(.horizontal, 20).padding(.vertical, 5)
                .glassEffect(.regular, in: .capsule)
                Spacer()
                ModeIndicatorView(mode: mode, isInverted: isInverted)
                    .uiTestElement("hud.mode", value: mode.shortLabel + (isInverted ? " inverted" : ""))
            }
            HStack(spacing: 3) {
                ForEach(0..<maxLives, id: \.self) { i in
                    Image(systemName: i < lives ? "heart.fill" : "heart")
                        .foregroundStyle(i < lives ? .red : .secondary.opacity(0.4))
                        .font(.subheadline)
                        .accessibilityIdentifier(i < lives ? "hud.heart.full" : "hud.heart.empty")
                }
                Spacer()
            }
        }
        .padding(.horizontal)
    }
}
