import SwiftUI
import TriAddCore

/// Top status bar: lives (hearts), score, a difficulty meter, and the mode badge.
struct HUDView: View {
    let lives: Int
    let maxLives: Int
    let score: Int
    let difficulty: Double
    let mode: MixMode
    let isInverted: Bool
    var onQuit: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Button(action: onQuit) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 3) {
                    ForEach(0..<maxLives, id: \.self) { i in
                        Image(systemName: i < lives ? "heart.fill" : "heart")
                            .foregroundStyle(i < lives ? .red : .secondary)
                            .font(.subheadline)
                    }
                }
                Spacer()
                ModeIndicatorView(mode: mode, isInverted: isInverted)
            }

            HStack {
                Text("\(score)")
                    .font(.title2.weight(.heavy).monospacedDigit())
                Spacer()
                difficultyMeter
            }
        }
        .padding(.horizontal)
    }

    private var difficultyMeter: some View {
        HStack(spacing: 6) {
            Image(systemName: "speedometer").font(.caption).foregroundStyle(.secondary)
            ProgressView(value: difficulty)
                .progressViewStyle(.linear)
                .frame(width: 120)
                .tint(difficulty > 0.85 ? .red : (difficulty > 0.5 ? .orange : .accentColor))
            Text("\(Int(difficulty * 100))%")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
