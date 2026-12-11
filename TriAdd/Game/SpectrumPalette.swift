import SwiftUI

/// The three colours of the drifting backdrop behind the menu, the game and the
/// results. Purely decorative: the bubbles, targets and mixing maths never read
/// this, so a palette can never change what a puzzle looks like or how it
/// resolves. Lives in `Game/` (not `Store/`) because the backdrop is compiled
/// into the iMessage extension too, which always shows the classic one.
struct SpectrumPalette: Equatable, Sendable {
    let first: Color
    let second: Color
    let third: Color

    /// The free, original red / green / blue light-mixing backdrop.
    static let classic = SpectrumPalette(first: .red, second: .green, third: .blue)
}

private struct SpectrumPaletteKey: EnvironmentKey {
    static let defaultValue = SpectrumPalette.classic
}

extension EnvironmentValues {
    var spectrumPalette: SpectrumPalette {
        get { self[SpectrumPaletteKey.self] }
        set { self[SpectrumPaletteKey.self] = newValue }
    }
}
