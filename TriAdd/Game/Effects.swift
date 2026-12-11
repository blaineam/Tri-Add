import SwiftUI

// MARK: - Particle burst

/// A one-shot burst of particles flying outward from the center and fading.
/// Drive it by changing `.id(token)` so a fresh burst spawns each event.
struct ParticleBurst: View {
    var colors: [Color]
    var count: Int = 26
    var spread: CGFloat = 170
    var shapeKind: Shape = .circle
    enum Shape { case circle, confetti, spark }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fire = false

    private struct P: Identifiable {
        let id = UUID()
        let angle: Double, dist: CGFloat, size: CGFloat, delay: Double, spin: Double
        let color: Color
        let aspect: CGFloat
    }
    private let particles: [P]

    init(colors: [Color], count: Int = 26, spread: CGFloat = 170, shapeKind: Shape = .circle) {
        self.colors = colors
        self.count = count
        self.spread = spread
        self.shapeKind = shapeKind
        var ps: [P] = []
        for i in 0..<count {
            let baseAngle = Double(i) / Double(count) * 2 * .pi
            ps.append(P(
                angle: baseAngle + Double.random(in: -0.3...0.3),
                dist: spread * CGFloat.random(in: 0.45...1.0),
                size: CGFloat.random(in: 7...16),
                delay: Double.random(in: 0...0.06),
                spin: Double.random(in: -220...220),
                color: colors.randomElement() ?? .white,
                aspect: shapeKind == .confetti ? CGFloat.random(in: 0.4...0.7) : 1
            ))
        }
        particles = ps
    }

    var body: some View {
        ZStack {
            ForEach(particles) { p in
                shapeView(p)
                    .frame(width: p.size, height: p.size * p.aspect)
                    .foregroundStyle(p.color)
                    .rotationEffect(.degrees(fire ? p.spin : 0))
                    .offset(x: fire ? cos(p.angle) * p.dist : 0,
                            y: fire ? sin(p.angle) * p.dist : 0)
                    .opacity(fire ? 0 : 1)
                    .scaleEffect(fire ? 0.4 : 1)
                    .animation(.easeOut(duration: 0.85).delay(p.delay), value: fire)
            }
        }
        .allowsHitTesting(false)
        .onAppear { if !reduceMotion { fire = true } }
    }

    @ViewBuilder private func shapeView(_ p: P) -> some View {
        switch shapeKind {
        case .circle:   Circle()
        case .confetti: RoundedRectangle(cornerRadius: 2)
        case .spark:    Capsule()
        }
    }
}

// MARK: - Merge flash

/// A satisfying "the colors combined" pulse — an expanding ring + filled blob in
/// the mixed color, fading out. Shown where two bubbles are dropped together.
struct MergeFlash: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var go = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color)
                .frame(width: 70, height: 70)
                .scaleEffect(go ? 1.9 : 0.5)
                .opacity(go ? 0 : 0.95)
                .blur(radius: go ? 8 : 0)
            Circle()
                .stroke(color, lineWidth: 4)
                .frame(width: 70, height: 70)
                .scaleEffect(go ? 2.6 : 0.6)
                .opacity(go ? 0 : 0.9)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.25) : .easeOut(duration: 0.55)) { go = true }
        }
    }
}

// MARK: - Countdown ring

/// A circular countdown that drains and shifts green → orange → red.
struct CountdownRing: View {
    /// 1 = full time, 0 = out of time.
    var fraction: Double
    var lineWidth: CGFloat = 6

    private var tint: Color {
        if fraction > 0.5 { return .green }
        if fraction > 0.25 { return .orange }
        return .red
    }

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 0.1), value: fraction)
            Image(systemName: "timer")
                .font(.system(size: lineWidth * 1.6, weight: .bold))
                .foregroundStyle(tint)
        }
    }
}

// MARK: - Screen flash

/// A brief full-bleed color flash that fades out — used for hits/misses.
struct ScreenFlash: View {
    var color: Color
    @State private var on = false
    var body: some View {
        color
            .opacity(on ? 0 : 0.42)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .onAppear { withAnimation(.easeOut(duration: 0.45)) { on = true } }
    }
}

// MARK: - Animated spectrum background

/// Slow-drifting blurred R/G/B blobs — a living additive backdrop for the menu
/// and results. Honors Reduce Motion (renders static).
struct AnimatedSpectrumBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @Environment(\.spectrumPalette) private var palette
    var opacity: Double = 0.40

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if reduceMotion {
                    blobs(geo.size, t: 0)
                } else {
                    TimelineView(.animation) { ctx in
                        blobs(geo.size, t: ctx.date.timeIntervalSinceReferenceDate)
                    }
                }
                // Light mode: a translucent WHITE scrim over the color dots for a
                // soft frosted-pastel look (instead of the dark "black overlay").
                if scheme == .light {
                    Color.white.opacity(0.55)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func blobs(_ size: CGSize, t: Double) -> some View {
        let w = size.width, h = size.height
        let r = max(w, h) * 0.5
        func pos(_ baseX: Double, _ baseY: Double, _ phase: Double, _ speed: Double) -> CGPoint {
            CGPoint(x: w * baseX + cos(t * speed + phase) * w * 0.16,
                    y: h * baseY + sin(t * speed * 0.8 + phase) * h * 0.10)
        }
        // Light mode: blobs sit on white, so use normal blending at higher opacity
        // (plusLighter washes out on white); dark mode keeps the additive glow.
        let light = scheme == .light
        return ZStack {
            blob(palette.first,  r, pos(0.30, 0.28, 0.0, 0.16))
            blob(palette.second, r, pos(0.72, 0.30, 2.0, 0.13))
            blob(palette.third,  r, pos(0.50, 0.74, 4.0, 0.18))
        }
        .blur(radius: 80)
        .opacity(light ? min(1, opacity * 2.0) : opacity)
        .blendMode(light ? .normal : .plusLighter)
    }

    private func blob(_ color: Color, _ r: CGFloat, _ p: CGPoint) -> some View {
        Circle().fill(color).frame(width: r, height: r).position(p)
    }
}

// MARK: - Shake

/// Horizontal shake — bind `animatableData` to a toggling value to trigger.
struct ShakeEffect: GeometryEffect {
    var travel: CGFloat = 9
    var shakes: CGFloat = 4
    var animatableData: CGFloat
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(
            translationX: travel * sin(animatableData * .pi * shakes), y: 0))
    }
}
