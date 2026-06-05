import SwiftUI
import TriAddCore

/// Bridges the engine's framework-free `ColorValue` to a SwiftUI `Color`, plus a
/// readable-foreground helper for text drawn on top of player-chosen colors.
extension ColorValue {
    /// SwiftUI color in the sRGB space (channels are treated as gamma-encoded).
    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
}

extension Color {
    /// Best readable text color (black or white) against `tint`, via Rec. 601
    /// perceptual luminance. Threshold tuned slightly toward white text.
    static func bestForeground(on tint: ColorValue) -> Color {
        let luminance = 0.299 * tint.r + 0.587 * tint.g + 0.114 * tint.b
        return luminance > 0.62 ? .black : .white
    }
}
