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
