import SwiftUI
import TriAddCore

/// Themed iMessage landing backdrop: a deep gradient + a few soft color "globs"
/// drifting behind the content + the animated spectrum wash — the game's
/// identity. Gentle motion only (extension lifetimes are short). Shared so both
/// the extension landing and an in-app preview can use it.
struct IMessageLandingBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.06), Color(red: 0.10, green: 0.08, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
            FloatingColorOrbs()
            AnimatedSpectrumBackground(opacity: 0.16)
        }
        .ignoresSafeArea()
    }
}

private struct FloatingColorOrbs: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    // (color, x-fraction, y-fraction, phase)
    private let orbs: [(Color, CGFloat, CGFloat, Double)] = [
        (.pink,   0.22, 0.24, 0.0),
        (.cyan,   0.78, 0.30, 1.7),
        (.yellow, 0.30, 0.74, 3.1),
        (.green,  0.72, 0.80, 4.6),
        (.purple, 0.50, 0.50, 2.3),
    ]
    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation(paused: reduceMotion)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate
                ZStack {
                    ForEach(orbs.indices, id: \.self) { i in
                        let o = orbs[i]
                        let dx = reduceMotion ? 0 : sin(t * 0.35 + o.3) * 26
                        let dy = reduceMotion ? 0 : cos(t * 0.28 + o.3 * 1.3) * 22
                        Circle()
                            .fill(RadialGradient(colors: [o.0.opacity(0.55), o.0.opacity(0)],
                                                 center: .center, startRadius: 2, endRadius: 90))
                            .frame(width: 180, height: 180)
                            .blendMode(.plusLighter)
                            .position(x: geo.size.width * o.1 + dx, y: geo.size.height * o.2 + dy)
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Glowing TRI-ADD wordmark: the petal mark, a spectrum-gradient title with an
/// underglow, and a tracked subtitle — the iMessage landing's brand block
/// (mirrors Ridgeshot's titleBlock).
struct TriAddWordmark: View {
    var compact: Bool
    private var spectrum: LinearGradient {
        LinearGradient(colors: [Color(red: 1, green: 0.3, blue: 0.85),
                                Color(red: 1, green: 0.92, blue: 0.3),
                                Color(red: 0.3, green: 0.85, blue: 1)],
                       startPoint: .leading, endPoint: .trailing)
    }
    var body: some View {
        VStack(spacing: 8) {
            TriAddMark(size: compact ? 46 : 56)
            ZStack {
                wordmark.blur(radius: 12).opacity(0.7)
                wordmark
            }
            HStack(spacing: 8) {
                Circle().fill(.pink).frame(width: 5, height: 5)
                Text("COLOR MIXING DUEL")
                    .font(.system(size: 10, weight: .heavy, design: .rounded)).tracking(4)
                    .foregroundStyle(.white.opacity(0.75))
                Circle().fill(.cyan).frame(width: 5, height: 5)
            }
        }
    }
    private var wordmark: some View {
        Text("TRI-ADD")
            .font(.system(size: compact ? 34 : 40, weight: .black, design: .rounded)).kerning(4)
            .foregroundStyle(spectrum)
    }
}
