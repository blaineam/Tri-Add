import CoreGraphics

/// Pure state machine behind the watch drag-to-pair gesture: drag one bubble
/// onto another to submit the pair. The view feeds it bubble frames (in a
/// shared coordinate space) and raw drag locations; it answers which bubble is
/// the live drop target and what pair to submit on release. Kept free of
/// SwiftUI/WatchKit so it can be unit-tested off-device.
///
/// Phases: `idle` → `dragging(source)` → `hovering(source, target)` → submit
/// (via `dragEnded()`) or spring-back (release with no target).
struct PairDragModel: Equatable, Sendable {

    enum Phase: Equatable, Sendable {
        case idle
        case dragging(source: Int)
        case hovering(source: Int, target: Int)
    }

    /// How the live drop target changed after a drag movement — drives the
    /// hover haptic (`.click` on `entered` / `switched`).
    enum HoverTransition: Equatable, Sendable {
        case none
        case entered
        case exited
        case switched
    }

    private(set) var phase: Phase = .idle

    /// Resting frames of each bubble, keyed by bubble index, in the same
    /// coordinate space as the drag locations.
    var bubbleFrames: [Int: CGRect] = [:]

    /// Extra points of slop beyond each bubble's own radius — keeps the drop
    /// forgiving on a 40–45 mm screen (no precision required).
    var hitSlop: CGFloat = 12

    /// The bubble being dragged, if any.
    var sourceIndex: Int? {
        switch phase {
        case .idle: return nil
        case .dragging(let source), .hovering(let source, _): return source
        }
    }

    /// The bubble the drag is currently over, if any.
    var hoverTarget: Int? {
        if case .hovering(_, let target) = phase { return target }
        return nil
    }

    var isDragging: Bool { phase != .idle }

    /// Begins or continues a drag from `source` at `location`; returns how the
    /// hover target changed so the view can play a haptic.
    @discardableResult
    mutating func dragChanged(source: Int, location: CGPoint) -> HoverTransition {
        let previous = sourceIndex == source ? hoverTarget : nil
        let current = target(at: location, excluding: source)
        if let current {
            phase = .hovering(source: source, target: current)
        } else {
            phase = .dragging(source: source)
        }
        switch (previous, current) {
        case (nil, nil): return .none
        case (nil, .some): return .entered
        case (.some, nil): return .exited
        case let (.some(old), .some(new)): return old == new ? .none : .switched
        }
    }

    /// Ends the drag, returning the pair to submit when released over a
    /// target, or `nil` for a spring-back. Always resets to `idle`.
    mutating func dragEnded() -> (source: Int, target: Int)? {
        defer { phase = .idle }
        if case .hovering(let source, let target) = phase {
            return (source, target)
        }
        return nil
    }

    mutating func cancel() {
        phase = .idle
    }

    /// Generous circular hit test: the nearest bubble (other than `source`)
    /// whose center lies within its own radius plus `hitSlop` of `location`.
    func target(at location: CGPoint, excluding source: Int) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (index, frame) in bubbleFrames where index != source {
            let dx = location.x - frame.midX
            let dy = location.y - frame.midY
            let distance = (dx * dx + dy * dy).squareRoot()
            let radius = max(frame.width, frame.height) / 2 + hitSlop
            if distance <= radius, distance < (best?.distance ?? .infinity) {
                best = (index, distance)
            }
        }
        return best?.index
    }
}
