import SwiftUI

/// The Tri-Add mark: three circles arranged symmetrically at 120°, but only the
/// *mixed* (overlapping) regions are drawn — the pairwise lenses (yellow, cyan,
/// magenta) plus the triple-overlap center, which additively becomes white. The
/// single-circle-only areas are transparent, exactly like the original icon's
/// "inner mixed colors only" look.
struct TriAddMark: View {
    var size: CGFloat = 120
    var showBackdrop: Bool = true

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
                // Soft pool of light behind the mark.
                RadialGradient(colors: [.white.opacity(0.18), .clear],
                               center: .center, startRadius: 0, endRadius: size * 0.42)
                    .blendMode(.plusLighter)
            }
            // Bloom: a blurred copy of the petals glows behind the crisp ones.
            petals
                .blur(radius: size * 0.06)
                .opacity(0.85)
            petals
        }
        .frame(width: size, height: size)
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

    /// The intersection of circle i and circle j, filled with `color`.
    private func lens(_ i: Int, _ j: Int, color: Color) -> some View {
        CircleAt(center: centers[i], radius: r)
            .fill(color)
            .clipShape(CircleAt(center: centers[j], radius: r))
            .blendMode(.plusLighter)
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

#Preview {
    TriAddMark(size: 200)
        .padding()
        .background(.black)
}
