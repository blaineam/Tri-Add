import SwiftUI

/// The Tri-Add mark: three circles arranged symmetrically at 120°, but only the
/// *mixed* (overlapping) regions are drawn — the pairwise lenses (yellow, cyan,
/// magenta) plus the triple-overlap center, which additively becomes white. The
/// single-circle-only areas are transparent, exactly like the original icon's
/// "inner mixed colors only" look.
struct TriAddMark: View {
    var size: CGFloat = 120
    /// `true` draws the rounded "app-icon" tile (only for icon-style contexts).
    /// In-app we default to `false` so the mark is just the glowing petals — part
    /// of the scene, not an app tile pasted on top.
    var showBackdrop: Bool = false
    /// 0 = assembled, 1 = petals flung fully apart. Drives the tap animation.
    var explode: Double = 0
    /// Degrees of rotation for each petal (tap animation spin).
    var spin: Double = 0

    private var centers: [CGPoint] {
        let cx = size / 2, cy = size / 2
        let ring = size * 0.205
        return [-90.0, 30.0, 150.0].map { deg in
            let a = deg * .pi / 180
            return CGPoint(x: cx + ring * cos(a), y: cy + ring * sin(a))
        }
    }
    private var r: CGFloat { size * 0.305 }

    // Pure additive primaries for each circle; lenses use their additive sum.
    private let yellow = Color(.sRGB, red: 1, green: 1, blue: 0)
    private let cyan = Color(.sRGB, red: 0, green: 1, blue: 1)
    private let magenta = Color(.sRGB, red: 1, green: 0, blue: 1)

    var body: some View {
        ZStack {
            if showBackdrop {
                RoundedRectangle(cornerRadius: size * 0.22, style: .continuous)
                    .fill(Color(.sRGB, red: 0.07, green: 0.07, blue: 0.094))
            } else {
                // Feathered circular halo (NOT a tile) so the additive petals read
                // on any background, without looking like a pasted-on app icon.
                RadialGradient(colors: [.black.opacity(0.4), .black.opacity(0.0)],
                               center: .center, startRadius: 0, endRadius: size * 0.55)
            }
            // Bloom: a blurred copy of the petals glows behind the crisp ones.
            petals
                .blur(radius: size * 0.06)
                .opacity(0.85)
            petals
        }
        .frame(width: size, height: size)
        .compositingGroup()   // contain the additive blends to the mark itself
        .accessibilityLabel(Text("Tri-Add"))
    }

    private var petals: some View {
        ZStack {
            lens(0, 1, color: yellow)   // red ∩ green
            lens(1, 2, color: cyan)     // green ∩ blue
            lens(0, 2, color: magenta)  // red ∩ blue
        }
        .compositingGroup()
        .blendMode(.plusLighter)
    }

    /// The intersection of circle i and circle j, filled with `color`. During the
    /// tap animation each petal flings outward along its own direction, spins, and
    /// shrinks/fades — then springs back to reassemble the mark.
    private func lens(_ i: Int, _ j: Int, color: Color) -> some View {
        let c = centers
        let mid = CGPoint(x: (c[i].x + c[j].x) / 2, y: (c[i].y + c[j].y) / 2)
        let outX = (mid.x - size / 2) * explode * 1.6
        let outY = (mid.y - size / 2) * explode * 1.6
        return CircleAt(center: c[i], radius: r)
            .fill(color)
            .clipShape(CircleAt(center: c[j], radius: r))
            .blendMode(.plusLighter)
            .rotationEffect(.degrees(spin))
            .scaleEffect(1 - explode * 0.35)
            .offset(x: outX, y: outY)
            .opacity(1 - explode * 0.2)
    }
}

/// A circle of a given radius positioned at an absolute center within the rect.
private struct CircleAt: Shape {
    var center: CGPoint
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius,
                               width: radius * 2, height: radius * 2))
    }
}

/// Animatable state for the tap easter-egg.
struct MarkAnim: Equatable {
    var explode: Double = 0
    var spin: Double = 0
    var scale: Double = 1
}

/// A `TriAddMark` that's fun to tap: it pops, the three petals fly apart with a
/// spin, then spring back to reassemble — with a gentle idle breathing. Pass an
/// `onTap` to fire a sound effect.
struct TappableTriAddMark: View {
    var size: CGFloat = 120
    var onTap: () -> Void = {}

    @State private var trigger = 0
    @State private var breathe = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        KeyframeAnimator(initialValue: MarkAnim(), trigger: trigger) { anim in
            TriAddMark(size: size, explode: anim.explode, spin: anim.spin)
                .scaleEffect(anim.scale)
        } keyframes: { _ in
            KeyframeTrack(\.explode) {
                SpringKeyframe(1.0, duration: 0.30, spring: .snappy)
                CubicKeyframe(1.0, duration: 0.12)
                SpringKeyframe(0.0, duration: 0.55, spring: .bouncy)
            }
            KeyframeTrack(\.spin) {
                CubicKeyframe(140, duration: 0.42)
                SpringKeyframe(360, duration: 0.55, spring: .bouncy)
            }
            KeyframeTrack(\.scale) {
                SpringKeyframe(1.18, duration: 0.30, spring: .snappy)
                CubicKeyframe(0.9, duration: 0.12)
                SpringKeyframe(1.0, duration: 0.55, spring: .bouncy)
            }
        }
        .scaleEffect(breathe ? 1.04 : 0.98)
        .animation(.easeInOut(duration: 3).repeatForever(autoreverses: true), value: breathe)
        .shadow(color: .cyan.opacity(0.35), radius: 28)
        .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
            if reduceMotion { return }
            trigger &+= 1
        }
        .onAppear { breathe = true }
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Tri-Add logo")
    }
}

#Preview {
    TappableTriAddMark(size: 200)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
}
