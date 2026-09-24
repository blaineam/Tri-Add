import SwiftUI
import TriAddCore

/// Persistent badge showing the active mixing mode. During an inversion stage it
/// switches label/icon/tint and pulses, so the player always knows whether
/// colors are adding (LIGHT) or subtracting (PAINT).
struct ModeIndicatorView: View {
    let mode: MixMode
    var isInverted: Bool = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var icon: String {
        mode == .additive ? "sun.max.fill" : "paintpalette.fill"
    }

    private var tint: Color {
        mode == .additive ? .yellow : .purple
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: icon)
            Text(mode.shortLabel)
                .font(.caption.weight(.heavy))
                .tracking(1)
            if isInverted {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.caption2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(
            Capsule().fill(tint.opacity(isInverted ? 0.9 : 0.22))
        )
        .foregroundStyle(isInverted ? Color.bestForeground(on: ColorValue(r: tint.componentsRGB.0, g: tint.componentsRGB.1, b: tint.componentsRGB.2)) : tint)
        .overlay(Capsule().strokeBorder(tint, lineWidth: isInverted ? 0 : 1.5))
        .scaleEffect(pulse && isInverted ? 1.08 : 1.0)
        .onChange(of: isInverted) { _, nowInverted in
            guard nowInverted, !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.5).repeatCount(3, autoreverses: true)) {
                pulse = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { pulse = false }
        }
        .accessibilityLabel(Text(isInverted ? String(localized: "Inverted: \(mode.displayName)") : mode.displayName))
    }
}

private extension Color {
    /// Rough RGB extraction for the contrast helper (good enough for the two
    /// fixed tints used here).
    var componentsRGB: (Double, Double, Double) {
        #if canImport(UIKit)
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return (Double(r), Double(g), Double(b))
        #else
        return (0.5, 0.5, 0.5)
        #endif
    }
}
