import SwiftUI
import TriAddCore

/// The playable surface: a target swatch on top and three Liquid Glass color
/// bubbles in a triangle that floats across the play area. Drag one bubble into
/// another — they fluidly **glob together** (native Liquid Glass morph via
/// `GlassEffectContainer` + `glassEffectID`). The glob IS the preview: while
/// previews remain, the connected pair fades to the actual mixed color; once
/// previews run out they just merge with their own colors (no answer reveal)
/// until you release. Releasing while merged commits.
///
/// A single drag gesture lives on the board (coordinates in board space) so the
/// collision point always matches where the bubbles render. Pure SwiftUI +
/// TriAddCore (no session/audio/GameKit), so it embeds in the iMessage extension
/// + tutorial.
struct MixBoardView: View {
    let round: Round
    var interactive: Bool = true
    var previewBudget: Int = 99
    var hint: BubblePair?
    var onMix: (Int, Int) -> Void

    /// Largest bubble diameter; smaller boards (tutorial card, folded Duo,
    /// split windows) shrink the bubbles so they never merge at rest.
    static let defaultDiameter: CGFloat = 104

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNS
    @State private var draggingIndex: Int?
    @State private var dragPoint: CGPoint = .zero
    @State private var connectIndex: Int?
    @State private var previewsUsed = 0
    @State private var paidPairs: Set<String> = []
    @State private var meterVisible = true

    private var previewsLeft: Int { max(0, previewBudget - previewsUsed) }
    private func pairKey(_ a: Int, _ b: Int) -> String { "\(min(a, b))-\(max(a, b))" }

    var body: some View {
        VStack(spacing: 18) {
            TargetSwatchView(target: round.target, preview: nil, mode: round.mode)
                .uiTestElement("board.target")
            GeometryReader { geo in
                let d = Self.fittedDiameter(in: geo.size)
                let positions = Self.bubblePositions(in: geo.size, diameter: d)
                GlassEffectContainer(spacing: d * 0.27) {
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate
                        ZStack {
                            Color.clear   // anchors the center so .offset is well-defined
                            ForEach(round.bubbles.indices, id: \.self) { i in
                                let c = center(i, positions)
                                let f = (draggingIndex == i) ? .zero : floatDrift(i, t)
                                BubbleView(tint: tint(i),
                                           diameter: d,
                                           glassNamespace: glassNS,
                                           glassID: i,
                                           isHinted: hint.map { i == $0.a || i == $0.b } ?? false,
                                           isDragging: draggingIndex == i)
                                    .offset(x: c.x - geo.size.width / 2 + f.width,
                                            y: c.y - geo.size.height / 2 + f.height)
                                    .uiTestElement("board.bubble.\(i)")
                                    .zIndex(draggingIndex == i ? 1 : 0)
                            }
                        }
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
                .contentShape(Rectangle())
                .gesture(interactive ? drag(positions: positions, diameter: d) : nil)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if previewBudget <= 5 && meterVisible {
                previewMeter.transition(.opacity)
                    .uiTestElement("board.previewMeter", value: "\(previewsLeft)/\(previewBudget)")
            }
        }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // UI tests only: the answer, present only while the board accepts
            // input, as "a,b|roundIndex".
            if UITestMode.isActive && interactive {
                Color.clear.frame(width: 1, height: 1)
                    .uiTestElement("board.solution",
                                   value: "\(round.solutionPair.a),\(round.solutionPair.b)|\(round.index)")
            }
        }
        #endif
        .onChange(of: round.id) { _, _ in
            previewsUsed = 0; paidPairs = []
            draggingIndex = nil; connectIndex = nil
            meterVisible = previewBudget > 0
        }
        .onChange(of: previewsUsed) { _, used in
            // Once all previews for this round are spent, fade the indicator away
            // shortly after — like the dots disappearing once they're gone.
            guard previewBudget > 0, used >= previewBudget else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if previewsUsed >= previewBudget {
                    withAnimation(.easeInOut(duration: 0.4)) { meterVisible = false }
                }
            }
        }
    }

    // MARK: - State helpers

    private func center(_ i: Int, _ positions: [CGPoint]) -> CGPoint {
        i == draggingIndex ? dragPoint : positions[i]
    }

    /// A gentle, slow idle drift so the orbs look like they're floating. Kept
    /// small (a few points) so it stays well within the connect tolerance and
    /// doesn't throw off collision against the static layout positions.
    private func floatDrift(_ i: Int, _ t: TimeInterval) -> CGSize {
        guard !reduceMotion else { return .zero }
        let phase = Double(i) * 2.3
        return CGSize(width: sin(t * 0.55 + phase) * 5,
                      height: cos(t * 0.7 + phase * 1.3) * 6)
    }

    /// The connected pair (dragged + its target), if any.
    private var connectedPair: (Int, Int)? {
        guard let d = draggingIndex, let c = connectIndex, d != c else { return nil }
        return (d, c)
    }

    /// True when the connected pair reveals the real mixed color (a paid preview).
    private var revealConnected: Bool {
        guard let (d, c) = connectedPair else { return false }
        return paidPairs.contains(pairKey(d, c))
    }

    /// The tint for bubble `i` — fades to the mixed color when its connected pair
    /// has a preview available; otherwise its own color.
    private func tint(_ i: Int) -> Color {
        if revealConnected, let (a, b) = connectedPair, i == a || i == b {
            return (round.preview(a, b) ?? round.bubbles[i].color).swiftUIColor
        }
        return round.bubbles[i].color.swiftUIColor
    }

    private var previewMeter: some View {
        Group {
            if previewBudget == 0 {
                Label("No previews — read & commit", systemImage: "eye.slash")
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "eye").font(.caption2).foregroundStyle(.secondary)
                    ForEach(0..<previewBudget, id: \.self) { i in
                        Circle().fill(i < previewsLeft ? Color.accentColor : Color.secondary.opacity(0.3))
                            .frame(width: 8, height: 8)
                    }
                    Text("previews").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: previewsLeft)
    }

    // MARK: - Geometry

    /// Bubble diameter that fits the board: the resting triangle needs
    /// ~2.7d of width and ~2.2d of height so no two bubbles sit inside the
    /// glass-merge distance until the user drags them together.
    static func fittedDiameter(in size: CGSize) -> CGFloat {
        let byWidth = (size.width - 16) / 2.7
        let byHeight = (size.height - 8) / 2.22
        return max(44, min(defaultDiameter, byWidth, byHeight))
    }

    static func bubblePositions(in size: CGSize, diameter: CGFloat) -> [CGPoint] {
        let r = diameter / 2
        let cx = size.width / 2
        // Cap the triangle span on big boards (iPad): at most half the width,
        // with a 500pt floor so it never collapses below a comfortable reach.
        let span = min(size.width, max(500, size.width * 0.5))
        let wanted = span - diameter - 48
        // Horizontal reach between the bottom bubbles: at least 1.7d so resting
        // pairs stay clear of the glass-merge distance, at most what fits.
        let reach = max(1.7 * diameter,
                        min(wanted, size.width - diameter - 16,
                            (size.height - diameter - 8) / 0.72))
        let leftX = cx - reach / 2
        let rightX = cx + reach / 2
        let triHeight = min(reach * 0.72, size.height - diameter - 8)
        let topY = max(r + 4, (size.height - triHeight) / 2)
        let bottomY = topY + triHeight
        return [CGPoint(x: cx, y: topY),
                CGPoint(x: leftX, y: bottomY),
                CGPoint(x: rightX, y: bottomY)]
    }

    // MARK: - Drag

    private func drag(positions: [CGPoint], diameter: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                if draggingIndex == nil {
                    draggingIndex = Self.grabbed(at: value.startLocation, positions: positions, diameter: diameter)
                }
                guard let from = draggingIndex else { return }
                dragPoint = value.location
                let target = Self.nearestOther(to: dragPoint, from: from, positions: positions, diameter: diameter)
                connectIndex = target
                if let to = target {
                    let key = pairKey(from, to)
                    if !paidPairs.contains(key) && previewsUsed < previewBudget {
                        previewsUsed += 1
                        paidPairs.insert(key)
                    }
                }
            }
            .onEnded { _ in
                if let from = draggingIndex, let to = connectIndex, from != to {
                    onMix(from, to)
                }
                draggingIndex = nil
                connectIndex = nil
            }
    }

    /// The bubble under a touch-down point (within 0.7 diameters of its center).
    static func grabbed(at point: CGPoint, positions: [CGPoint], diameter bubbleDiameter: CGFloat) -> Int? {
        var best: Int?; var bestDist = bubbleDiameter * 0.7
        for i in positions.indices {
            let d = hypot(positions[i].x - point.x, positions[i].y - point.y)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }

    /// The nearest bubble other than the dragged one, if the drag point is
    /// within 0.95 diameters of it (i.e. the globs have connected).
    static func nearestOther(to point: CGPoint, from index: Int, positions: [CGPoint],
                             diameter bubbleDiameter: CGFloat) -> Int? {
        var best: Int?; var bestDist = bubbleDiameter * 0.95
        for i in positions.indices where i != index {
            let d = hypot(positions[i].x - point.x, positions[i].y - point.y)
            if d < bestDist { bestDist = d; best = i }
        }
        return best
    }
}
