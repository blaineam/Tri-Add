import SwiftUI
import TriAddCore

/// A single draggable color bubble rendered as clean Liquid Glass — the color
/// tints the glass, with a soft specular highlight and rim. Given a shared
/// `GlassEffectContainer` namespace + id (from `MixBoardView`), bubbles fluidly
/// "glob" together when dragged onto each other. Pure presentation — no
/// game/audio/GameKit deps, so it links into the iMessage extension + tutorial.
struct BubbleView: View {
    let color: ColorValue
    var diameter: CGFloat = 92
    var isDragging: Bool = false
    var isDropTarget: Bool = false
    var isHinted: Bool = false
    var glassNamespace: Namespace.ID
    var glassID: Int

    var body: some View {
        Circle()
            .fill(color.swiftUIColor.opacity(0.92))
            .overlay(
                // Specular highlight for a glassy, liquid sheen.
                Circle()
                    .fill(
                        RadialGradient(colors: [.white.opacity(0.55), .clear],
                                       center: UnitPoint(x: 0.35, y: 0.28),
                                       startRadius: 1, endRadius: diameter * 0.55))
            )
            .overlay(Circle().strokeBorder(.white.opacity(0.85),
                                           lineWidth: isDropTarget ? 5 : 2))
            .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: isHinted ? 4 : 0))
            .frame(width: diameter, height: diameter)
            .glassEffect(.regular.tint(color.swiftUIColor.opacity(0.5)).interactive(),
                         in: .circle)
            .glassEffectID(glassID, in: glassNamespace)
            .shadow(color: color.swiftUIColor.opacity(isDragging ? 0.6 : 0.3),
                    radius: isDragging ? 18 : 8, x: 0, y: isDragging ? 8 : 3)
            .scaleEffect(isDragging ? 1.12 : (isDropTarget ? 1.08 : 1.0))
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDragging)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDropTarget)
            .accessibilityLabel(Text("Color bubble"))
    }
}
