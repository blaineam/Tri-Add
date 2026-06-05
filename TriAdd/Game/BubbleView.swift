import SwiftUI
import TriAddCore

/// A single draggable color bubble. Pure presentation — no game/audio/GameKit
/// dependencies, so it links into the iMessage extension and the tutorial.
struct BubbleView: View {
    let color: ColorValue
    var diameter: CGFloat = 96
    var isDragging: Bool = false
    var isDropTarget: Bool = false
    var isHinted: Bool = false

    var body: some View {
        Circle()
            .fill(color.swiftUIColor)
            .overlay(
                Circle().strokeBorder(.white.opacity(0.85), lineWidth: isDropTarget ? 5 : 2)
            )
            .overlay(
                Circle().strokeBorder(Color.accentColor, lineWidth: isHinted ? 4 : 0)
            )
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.25), radius: isDragging ? 14 : 6,
                    x: 0, y: isDragging ? 8 : 3)
            .scaleEffect(isDragging ? 1.12 : (isDropTarget ? 1.08 : 1.0))
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDragging)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isDropTarget)
            .accessibilityLabel(Text("Color bubble"))
    }
}
