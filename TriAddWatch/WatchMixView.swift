import SwiftUI
import WatchKit
import TriAddCore

/// Simplified mix mode for Apple Watch. Drag one bubble onto another to
/// combine them — or tap two bubbles, exactly as before — and match the
/// target. Reuses the same `GameSession` engine as the phone, with haptic
/// feedback instead of procedural music.
struct WatchMixView: View {
    @State private var session = GameSession(seed: Self.newSeed())
    @State private var started = false
    @State private var tapSelection = TapPairSelection()
    private var firstPick: Int? { tapSelection.firstPick }
    @State private var drag = PairDragModel()
    @State private var dragTranslation: CGSize = .zero
    @State private var settling = false
    @State private var flash: FlashKind?
    @State private var gameOver = false

    enum FlashKind { case correct, wrong }

    /// Shared coordinate space for bubble frames + drag locations.
    private nonisolated static let boardSpace = "mixBoard"

    private var defaults: UserDefaults { SharedDefaults.resolved }

    /// A fresh random seed per game — fixed under the DEBUG-only UI-test mode.
    private static func newSeed() -> UInt64 {
        UITestMode.isActive ? UITestMode.seed : UInt64.random(in: .min ... .max)
    }

    var body: some View {
        Group {
            if gameOver {
                gameOverView
            } else if let round = session.current {
                playing(round)
            } else {
                ProgressView()
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            if let scene = WatchScreenshotMode.scene {
                stageScreenshotScene(scene)
            } else {
                session.start()
            }
        }
    }

    /// Deterministic App Store screenshot states (see `WatchScreenshotMode`):
    /// a fixed-seed mid-game board at a flattering level, optionally with the
    /// drag-to-pair gesture staged, or the game-over card. Never touches the
    /// real best-score defaults (the capture flow never submits a pair).
    private func stageScreenshotScene(_ scene: String) {
        let demo = GameState(d: 0.42,
                             level: 7,
                             maxDReached: 0.42,
                             score: ScoreModel(score: 1240, bestScore: 1480),
                             rng: SeededRNG(seed: 7),
                             seed: 7,
                             currentDay: 0)
        session = GameSession(restoring: demo)
        session.start()
        switch scene {
        case "gameover":
            gameOver = true
        case "drag":
            // Stage the mid-drag visual once the bubbles have reported their
            // resting frames: lift dot 0 and hover it over dot 1 through the
            // real PairDragModel state machine.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
                guard let source = drag.bubbleFrames[0],
                      let target = drag.bubbleFrames[1] else { return }
                let location = CGPoint(x: source.midX + (target.midX - source.midX) * 0.8,
                                       y: source.midY + (target.midY - source.midY) * 0.8 - 4)
                drag.dragChanged(source: 0, location: location)
                dragTranslation = CGSize(width: location.x - source.midX,
                                         height: location.y - source.midY)
            }
        default:
            break   // "board": the ready-to-pair puzzle is already showing
        }
    }

    private func playing(_ round: Round) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 3) {
                ForEach(0..<session.state.lives.current, id: \.self) { _ in
                    Image(systemName: "heart.fill").foregroundStyle(.red).font(.system(size: 10))
                        .accessibilityIdentifier("watch.heart")
                }
                Spacer(minLength: 4)
                modePill(round.mode)
                    .uiTestElement("watch.mode", value: round.mode.shortLabel)
                Spacer(minLength: 4)
                Text("Lv \(session.state.level)")
                    .font(.caption2.monospacedDigit().weight(.bold))
                    .fixedSize()
                    .accessibilityIdentifier("watch.level")
            }
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(round.target.swiftUIColor)
                .frame(height: 34)
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(.white.opacity(0.5), lineWidth: 1))
                .shadow(color: round.target.swiftUIColor.opacity(0.5), radius: 6)
                .uiTestElement("watch.target")
            HStack(spacing: 12) {
                ForEach(Array(round.bubbles.enumerated()), id: \.element.id) { idx, bubble in
                    bubbleCell(bubble.color, at: idx)
                }
            }
        }
        .padding(.horizontal, 6)
        .coordinateSpace(name: Self.boardSpace)
        .overlay { flashOverlay }
        #if DEBUG
        .overlay(alignment: .topLeading) {
            // UI tests only: the answer for the current round, as "a,b".
            if UITestMode.isActive {
                Color.clear.frame(width: 1, height: 1)
                    .uiTestElement("watch.solution",
                                   value: "\(round.solutionPair.a),\(round.solutionPair.b)")
            }
        }
        #endif
    }

    /// One draggable bubble: drag it onto a neighbor to pair, or tap two
    /// bubbles (the tap fallback is unchanged — `DragGesture` needs 8 pt of
    /// movement before it claims the touch, so taps pass straight through).
    private func bubbleCell(_ color: ColorValue, at idx: Int) -> some View {
        let isSource = drag.sourceIndex == idx
        let isTarget = drag.hoverTarget == idx
        return glossyCircle(color,
                            selected: firstPick == idx,
                            hovered: isTarget,
                            lifted: isSource)
            .onGeometryChange(for: CGRect.self) { proxy in
                proxy.frame(in: .named(Self.boardSpace))
            } action: { frame in
                // Only record resting frames — the source bubble's frame moves
                // with the drag offset, and hit-testing wants fixed targets.
                if drag.sourceIndex != idx { drag.bubbleFrames[idx] = frame }
            }
            .scaleEffect(isSource ? 1.18 : (isTarget ? 1.1 : 1))
            .animation(.snappy(duration: 0.18), value: drag.phase)
            .offset(isSource ? dragTranslation : .zero)
            .zIndex(isSource ? 1 : 0)
            .onTapGesture { pick(idx) }
            .gesture(pairDragGesture(for: idx))
            .uiTestElement("watch.bubble.\(idx)", value: firstPick == idx ? "selected" : "idle")
    }

    private func pairDragGesture(for idx: Int) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named(Self.boardSpace))
            .onChanged { value in
                guard !settling else { return }
                if !drag.isDragging {
                    tapSelection.reset() // a drag supersedes any pending tap pick
                }
                dragTranslation = value.translation
                let transition = drag.dragChanged(source: idx, location: value.location)
                if transition == .entered || transition == .switched {
                    WKInterfaceDevice.current().play(.click)
                }
            }
            .onEnded { _ in
                guard !settling else { return }
                guard let pair = drag.dragEnded() else {
                    // No target under the finger — spring the dot back home.
                    withAnimation(.spring(duration: 0.35, bounce: 0.45)) {
                        dragTranslation = .zero
                    }
                    return
                }
                // Snap the dot onto its target, let the settle land, submit.
                settling = true
                if let s = drag.bubbleFrames[pair.source], let t = drag.bubbleFrames[pair.target] {
                    withAnimation(.snappy(duration: 0.12)) {
                        dragTranslation = CGSize(width: t.midX - s.midX, height: t.midY - s.midY)
                    }
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
                    dragTranslation = .zero
                    settling = false
                    submitPair(pair.source, pair.target)
                }
            }
    }

    private func modePill(_ mode: MixMode) -> some View {
        let tint: Color = mode == .additive ? .yellow : .purple
        return HStack(spacing: 3) {
            Image(systemName: mode == .additive ? "sun.max.fill" : "paintpalette.fill")
            Text(mode.shortLabel)
        }
        .font(.system(size: 9, weight: .heavy))
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(tint.opacity(0.25)))
        .overlay(Capsule().strokeBorder(tint, lineWidth: 1))
        .foregroundStyle(tint)
    }

    private func glossyCircle(_ color: ColorValue, selected: Bool,
                              hovered: Bool = false, lifted: Bool = false) -> some View {
        let ring: Color = hovered ? .green : (selected ? Color.accentColor : .white.opacity(0.5))
        let ringWidth: CGFloat = (hovered || selected) ? 3 : 1
        return Circle()
            .fill(color.swiftUIColor)
            .overlay(
                Circle().fill(RadialGradient(colors: [.white.opacity(0.6), .clear],
                                             center: UnitPoint(x: 0.35, y: 0.28),
                                             startRadius: 1, endRadius: 28)))
            .overlay(Circle().strokeBorder(ring, lineWidth: ringWidth))
            .frame(height: 46)
            .shadow(color: color.swiftUIColor.opacity(lifted ? 0.8 : 0.5),
                    radius: lifted ? 10 : (selected || hovered ? 8 : 4))
    }

    private var gameOverView: some View {
        VStack(spacing: 6) {
            Text("Game Over").font(.headline)
                .accessibilityIdentifier("watch.gameOver.title")
            Text("Level \(session.state.level)")
                .font(.title3.weight(.heavy))
                .foregroundStyle(LinearGradient(colors: [.cyan, .blue],
                                                startPoint: .leading, endPoint: .trailing))
                .accessibilityIdentifier("watch.gameOver.level")
            Button("Play Again") { restart() }.buttonStyle(.borderedProminent)
                .accessibilityIdentifier("watch.playAgain")
        }
    }

    @ViewBuilder private var flashOverlay: some View {
        if let flash {
            Image(systemName: flash == .correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 50))
                .foregroundStyle(flash == .correct ? .green : .red)
                .transition(.scale.combined(with: .opacity))
                .uiTestElement("watch.flash", value: flash == .correct ? "correct" : "wrong")
        }
    }

    /// Tap-to-pair fallback: tap one bubble, then another (unchanged behavior).
    private func pick(_ idx: Int) {
        guard session.current != nil, !settling, !drag.isDragging else { return }
        switch tapSelection.pick(idx) {
        case .selectedFirst:
            WKInterfaceDevice.current().play(.click)
        case .deselected:
            break
        case .pair(let first, let second):
            submitPair(first, second)
        }
    }

    /// Shared submission path for both tap pairs and drag-drop pairs.
    private func submitPair(_ first: Int, _ second: Int) {
        guard let round = session.current else { return }
        let correct = round.isSolvedBy(first, second)
        _ = session.submit(pair: BubblePair(first, second))
        showFlash(correct ? .correct : .wrong)
        WKInterfaceDevice.current().play(correct ? .success : .failure)

        if session.current == nil {
            commitScore()
            gameOver = true
        }
    }

    private func showFlash(_ kind: FlashKind) {
        withAnimation { flash = kind }
        // UI-test mode holds the flash longer so tests can read it reliably.
        DispatchQueue.main.asyncAfter(deadline: .now() + (UITestMode.isActive ? 1.5 : 0.5)) {
            withAnimation { flash = nil }
        }
    }

    private func commitScore() {
        WatchBestScore.commit(score: session.state.score.score, level: session.state.level, to: defaults)
    }

    private func restart() {
        session = GameSession(seed: Self.newSeed())
        session.start()
        gameOver = false
        tapSelection.reset()
        drag.cancel()
        dragTranslation = .zero
        settling = false
    }
}
