import SwiftUI
import TriAddCore

/// The target color the player is trying to reproduce, with an optional live
/// preview of the currently-dragged mix shown side-by-side for comparison.
struct TargetSwatchView: View {
    let target: ColorValue
    var preview: ColorValue?
    var mode: MixMode

    var body: some View {
        VStack(spacing: 8) {
            Text("MATCH THIS")
                .font(.caption.weight(.bold))
                .tracking(2)
                .foregroundStyle(.secondary)
            HStack(spacing: 12) {
                swatch(target, label: String(localized: "Target"))
                if let preview {
                    Image(systemName: "arrow.left.arrow.right")
                        .foregroundStyle(.secondary)
                    swatch(preview, label: String(localized: "Your mix"))
                }
            }
        }
    }

    // Neutral styling only — we never call out whether the mix matches. The
    // player decides if it's right and commits.
    private func swatch(_ color: ColorValue, label: String) -> some View {
        VStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(color.swiftUIColor)
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(.white.opacity(0.6), lineWidth: 2)
                )
                .frame(width: 120, height: 84)
                .shadow(color: .black.opacity(0.2), radius: 5, y: 3)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}
