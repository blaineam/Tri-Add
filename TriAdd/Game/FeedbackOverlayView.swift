import SwiftUI
import TriAddCore

/// A brief, gameplay-interrupting banner: a celebration on success, an
/// awareness flash on failure, a flip announcement on inversion. Pure
/// presentation driven by a `FeedbackBanner` value the app layer derives from
/// `FeedbackEvent`s. Paired with `ParticleBurst`/`ScreenFlash` for the fun bits.
struct FeedbackBanner: Equatable, Identifiable {
    enum Kind: Equatable { case success, perfect, failure, inversion, lifeGained, gameOver }
    let id = UUID()
    let kind: Kind
    let headline: String
    let subline: String?

    var systemImage: String {
        switch kind {
        case .success:    return "checkmark.circle.fill"
        case .perfect:    return "star.circle.fill"
        case .failure:    return "xmark.octagon.fill"
        case .inversion:  return "arrow.triangle.2.circlepath.circle.fill"
        case .lifeGained: return "heart.circle.fill"
        case .gameOver:   return "flag.checkered.circle.fill"
        }
    }

    var tint: Color {
        switch kind {
        case .success:    return .green
        case .perfect:    return .yellow
        case .lifeGained: return .pink
        case .failure:    return .red
        case .inversion:  return .purple
        case .gameOver:   return .orange
        }
    }

    var gradient: [Color] {
        switch kind {
        case .success:    return [.green, .mint]
        case .perfect:    return [.yellow, .orange, .pink]
        case .lifeGained: return [.pink, .red]
        case .failure:    return [.red, .orange]
        case .inversion:  return [.purple, .indigo]
        case .gameOver:   return [.orange, .red]
        }
    }

    static func == (lhs: FeedbackBanner, rhs: FeedbackBanner) -> Bool { lhs.id == rhs.id }
}

/// Juicy, card-less celebration/awareness flourish: a soft radial glow, a big
/// glowing gradient symbol that bounces in with a little overshoot + rotation,
/// and an oversized gradient headline. Reads on both Light/Dark without a box.
struct CelebrationBanner: View {
    let banner: FeedbackBanner?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pop = false

    var body: some View {
        ZStack {
            if let banner {
                ZStack {
                    // Soft glow halo behind the flourish.
                    RadialGradient(colors: [banner.tint.opacity(0.45), .clear],
                                   center: .center, startRadius: 4, endRadius: 230)
                        .scaleEffect(pop ? 1 : 0.3)
                        .opacity(pop ? 1 : 0)
                        .blendMode(.plusLighter)

                    VStack(spacing: 6) {
                        Image(systemName: banner.systemImage)
                            .font(.system(size: 96, weight: .bold))
                            .foregroundStyle(
                                LinearGradient(colors: banner.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .shadow(color: banner.tint.opacity(0.8), radius: 24)
                            .symbolEffect(.bounce, value: banner.id)
                            .rotationEffect(.degrees(pop ? 0 : -12))
                            .scaleEffect(pop ? 1.0 : 0.3)
                        Text(banner.headline)
                            .font(.system(size: 48, weight: .black, design: .rounded))
                            .foregroundStyle(
                                LinearGradient(colors: banner.gradient, startPoint: .leading, endPoint: .trailing))
                            .shadow(color: banner.tint.opacity(0.5), radius: 12)
                            .accessibilityIdentifier("feedback.headline")
                        if let sub = banner.subline {
                            Text(sub)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                                .shadow(color: .black.opacity(0.5), radius: 4)
                                .accessibilityIdentifier("feedback.subline")
                        }
                    }
                    .scaleEffect(pop ? 1 : 0.7)
                    .opacity(pop ? 1 : 0)
                    .offset(y: pop ? 0 : 26)
                }
                .id(banner.id)
                .onAppear {
                    pop = false
                    withAnimation(reduceMotion ? .easeOut(duration: 0.2)
                                  : .spring(response: 0.4, dampingFraction: 0.5)) { pop = true }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
