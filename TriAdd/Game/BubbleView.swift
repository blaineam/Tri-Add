import SwiftUI
import TriAddCore

/// A single color bubble rendered as real **Liquid Glass** — the color tints the
/// glass directly. Sharing a `GlassEffectContainer` namespace + `glassEffectID`
/// with its siblings (see `MixBoardView`), bubbles fluidly **glob together** when
/// dragged near each other. The `tint` animates, so a connected pair can fade to
/// the mixed preview color. Pure presentation (no game/audio/GameKit deps) so it
/// links into the iMessage extension + tutorial.
struct BubbleView: View {
    let tint: Color
    var diameter: CGFloat = 104
    var glassNamespace: Namespace.ID
    var glassID: Int
    var isHinted: Bool = false
    var isDragging: Bool = false

    var body: some View {
        Color.clear
            .frame(width: diameter, height: diameter)
            .glassEffect(.regular.tint(tint), in: .circle)
            .glassEffectID(glassID, in: glassNamespace)
            .overlay(
                Circle().strokeBorder(Color.accentColor, lineWidth: isHinted ? 3 : 0)
            )
            .shadow(color: tint.opacity(isDragging ? 0.5 : 0.3),
                    radius: isDragging ? 16 : 7, x: 0, y: isDragging ? 7 : 3)
            .scaleEffect(isDragging ? 1.08 : 1)
            .animation(.easeInOut(duration: 0.3), value: tint)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isDragging)
            .accessibilityLabel(Text("Color bubble"))
    }
}
