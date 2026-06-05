import SwiftUI
import TriAddCore

/// The playable surface: a target swatch on top and three draggable bubbles in a
/// triangle below. Drag one bubble onto another to mix them; releasing on a
/// valid target fires `onMix(i, j)`. Pure SwiftUI + TriAddCore — no game session,
/// audio, or GameKit dependency, so it embeds in the iMessage extension and the
/// interactive tutorial unchanged.
struct MixBoardView: View {
    let round: Round
    var interactive: Bool = true
    /// Optional hint (tutorial / co-op assist): highlights the solving pair.
    var hint: BubblePair?
    /// Called with the two board indices the player combined.
    var onMix: (Int, Int) -> Void

    @State private var draggingIndex: Int?
    @State private var dragOffset: CGSize = .zero
    @State private var dropTargetIndex: Int?

    private let bubbleDiameter: CGFloat = 92

    var body: some View {
        VStack(spacing: 28) {
            TargetSwatchView(target: round.target, preview: previewColor, mode: round.mode)
            GeometryReader { geo in
                let positions = bubblePositions(in: geo.size)
                ZStack {
                    ForEach(Array(round.bubbles.enumerated()), id: \.element.id) { idx, bubble in
                        BubbleView(
                            color: bubble.color,
                            diameter: bubbleDiameter,
                            isDragging: draggingIndex == idx,
                            isDropTarget: dropTargetIndex == idx,
                            isHinted: hint.map { idx == $0.a || idx == $0.b } ?? false
                        )
                        .position(positions[idx])
                        .offset(draggingIndex == idx ? dragOffset : .zero)
                        .zIndex(draggingIndex == idx ? 1 : 0)
                        .gesture(interactive ? dragGesture(idx: idx, positions: positions) : nil)
                    }
                }
            }
            .frame(height: 280)
        }
    }

    // MARK: - Live preview of the in-flight mix

    private var previewColor: ColorValue? {
        guard let from = draggingIndex, let to = dropTargetIndex else { return nil }
        return round.preview(from, to)
    }

    // MARK: - Geometry

    private func bubblePositions(in size: CGSize) -> [CGPoint] {
        let cx = size.width / 2
        let topY = bubbleDiameter / 2 + 8
        let bottomY = size.height - bubbleDiameter / 2 - 8
        let leftX = bubbleDiameter / 2 + 12
        let rightX = size.width - bubbleDiameter / 2 - 12
        // Triangle: one on top center, two on the bottom corners.
        return [
            CGPoint(x: cx, y: topY),
            CGPoint(x: leftX, y: bottomY),
            CGPoint(x: rightX, y: bottomY)
        ]
    }

    // MARK: - Drag

    private func dragGesture(idx: Int, positions: [CGPoint]) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if draggingIndex == nil { draggingIndex = idx }
                dragOffset = value.translation
                let draggedCenter = CGPoint(x: positions[idx].x + value.translation.width,
                                            y: positions[idx].y + value.translation.height)
                dropTargetIndex = nearestOther(to: draggedCenter, from: idx, positions: positions)
            }
            .onEnded { _ in
                if let from = draggingIndex, let to = dropTargetIndex, from != to {
                    onMix(from, to)
                }
                draggingIndex = nil
                dropTargetIndex = nil
                dragOffset = .zero
            }
    }

    private func nearestOther(to point: CGPoint, from index: Int, positions: [CGPoint]) -> Int? {
        var best: Int?
        var bestDist = bubbleDiameter * 0.85   // must overlap meaningfully
        for (i, p) in positions.enumerated() where i != index {
            let d = hypot(p.x - point.x, p.y - point.y)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }
}
