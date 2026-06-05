import SwiftUI
import TriAddCore

/// The playable surface: a target swatch on top and three draggable bubbles in a
/// triangle below. Drag one bubble onto another to mix them; releasing on a
/// valid target fires `onMix(i, j)`.
///
/// A *preview budget* limits how many times the player can peek at a mix result
/// before committing — combined with the per-round timer this prevents
/// brute-forcing every pair. Pure SwiftUI + TriAddCore (no session/audio/GameKit
/// dependency), so it embeds in the iMessage extension and the tutorial.
struct MixBoardView: View {
    let round: Round
    var interactive: Bool = true
    /// Live previews allowed before the player must commit blind.
    var previewBudget: Int = 99
    /// Optional hint (tutorial / co-op assist): highlights the solving pair.
    var hint: BubblePair?
    /// Called with the two board indices the player combined.
    var onMix: (Int, Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNS
    @State private var draggingIndex: Int?
    @State private var dragOffset: CGSize = .zero
    @State private var dropTargetIndex: Int?
    @State private var previewsUsed = 0
    /// Pairs whose preview has already been "paid for" this round — re-showing one
    /// of these is free; revealing a NEW combination is what spends a peek.
    @State private var paidPairs: Set<String> = []
    @State private var mergeFX: MergeFX?

    private let bubbleDiameter: CGFloat = 92
    private var previewsLeft: Int { max(0, previewBudget - previewsUsed) }

    private func pairKey(_ a: Int, _ b: Int) -> String { "\(min(a, b))-\(max(a, b))" }

    var body: some View {
        VStack(spacing: 24) {
            TargetSwatchView(target: round.target, preview: previewColor, mode: round.mode)
            GeometryReader { geo in
                let positions = bubblePositions(in: geo.size)
                // Gentle idle life: each bubble slowly bobs + pulses (staggered),
                // so the board isn't static between moves. Frozen for Reduce Motion.
                TimelineView(.animation(paused: reduceMotion)) { ctx in
                    let t = ctx.date.timeIntervalSinceReferenceDate
                    ZStack {
                        // GlassEffectContainer lets the Liquid Glass bubbles
                        // fluidly merge ("glob") when dragged onto each other.
                        GlassEffectContainer(spacing: 24) {
                            ForEach(Array(round.bubbles.enumerated()), id: \.element.id) { idx, bubble in
                                let dragging = draggingIndex == idx
                                let phase = Double(idx) * 2.1
                                let bobY = dragging ? dragOffset.height
                                    : (reduceMotion ? 0 : sin(t * 1.25 + phase) * 5)
                                let bobX = dragging ? dragOffset.width : 0
                                let pulse = (dragging || reduceMotion) ? 1
                                    : 1 + sin(t * 1.05 + phase) * 0.03
                                BubbleView(
                                    color: bubble.color,
                                    diameter: bubbleDiameter,
                                    isDragging: dragging,
                                    isDropTarget: dropTargetIndex == idx,
                                    isHinted: hint.map { idx == $0.a || idx == $0.b } ?? false,
                                    glassNamespace: glassNS,
                                    glassID: idx
                                )
                                .scaleEffect(pulse)
                                .position(positions[idx])
                                .offset(x: bobX, y: bobY)
                                .zIndex(dragging ? 1 : 0)
                                .gesture(interactive ? dragGesture(idx: idx, positions: positions) : nil)
                            }
                        }
                        if let fx = mergeFX {
                            MergeFlash(color: fx.color)
                                .position(fx.point)
                                .id(fx.id)
                        }
                    }
                }
            }
            .frame(height: 270)
            if previewBudget <= 5 {
                previewMeter
            }
        }
        .animation(.easeInOut(duration: 0.2), value: previewsLeft)
        .onChange(of: round.id) { _, _ in
            previewsUsed = 0
            paidPairs = []
        }
    }

    @ViewBuilder private var previewMeter: some View {
        if previewBudget == 0 {
            Label("No previews — read & commit", systemImage: "eye.slash")
                .font(.caption2).foregroundStyle(.secondary)
        } else {
            HStack(spacing: 6) {
                Image(systemName: "eye").font(.caption2).foregroundStyle(.secondary)
                ForEach(0..<previewBudget, id: \.self) { i in
                    Circle()
                        .fill(i < previewsLeft ? Color.accentColor : Color.secondary.opacity(0.3))
                        .frame(width: 8, height: 8)
                }
                Text("previews").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var previewColor: ColorValue? {
        guard let from = draggingIndex, let to = dropTargetIndex, from != to else { return nil }
        // Only reveal a combination we've paid a peek for.
        guard paidPairs.contains(pairKey(from, to)) else { return nil }
        return round.preview(from, to)
    }

    private func bubblePositions(in size: CGSize) -> [CGPoint] {
        let cx = size.width / 2
        let topY = bubbleDiameter / 2 + 8
        let bottomY = size.height - bubbleDiameter / 2 - 8
        let leftX = bubbleDiameter / 2 + 12
        let rightX = size.width - bubbleDiameter / 2 - 12
        return [
            CGPoint(x: cx, y: topY),
            CGPoint(x: leftX, y: bottomY),
            CGPoint(x: rightX, y: bottomY)
        ]
    }

    private func dragGesture(idx: Int, positions: [CGPoint]) -> some Gesture {
        DragGesture()
            .onChanged { value in
                if draggingIndex == nil { draggingIndex = idx }
                dragOffset = value.translation
                let draggedCenter = CGPoint(x: positions[idx].x + value.translation.width,
                                            y: positions[idx].y + value.translation.height)
                let target = nearestOther(to: draggedCenter, from: idx, positions: positions)
                dropTargetIndex = target
                // Revealing a NEW combination spends one peek. Holding the same
                // one, or returning to one already revealed, is free.
                if let to = target, to != idx {
                    let key = pairKey(idx, to)
                    if !paidPairs.contains(key) && previewsUsed < previewBudget {
                        previewsUsed += 1
                        paidPairs.insert(key)
                    }
                }
            }
            .onEnded { _ in
                if let from = draggingIndex, let to = dropTargetIndex, from != to {
                    // Merge burst at the midpoint, in the mixed color.
                    let mid = CGPoint(x: (positions[from].x + positions[to].x) / 2,
                                      y: (positions[from].y + positions[to].y) / 2)
                    if let c = round.preview(from, to) {
                        mergeFX = MergeFX(point: mid, color: c.swiftUIColor)
                    }
                    onMix(from, to)
                }
                draggingIndex = nil
                dropTargetIndex = nil
                dragOffset = .zero
            }
    }

    struct MergeFX: Equatable {
        let id = UUID()
        let point: CGPoint
        let color: Color
        static func == (l: MergeFX, r: MergeFX) -> Bool { l.id == r.id }
    }

    private func nearestOther(to point: CGPoint, from index: Int, positions: [CGPoint]) -> Int? {
        var best: Int?
        var bestDist = bubbleDiameter * 0.85
        for (i, p) in positions.enumerated() where i != index {
            let d = hypot(p.x - point.x, p.y - point.y)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }
}
