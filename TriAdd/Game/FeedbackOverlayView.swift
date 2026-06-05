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

/// Animated celebration/awareness banner — a glowing symbol with a gradient
/// headline on a soft material card. Springs in, bounces, and floats up slightly.
struct CelebrationBanner: View {
    let banner: FeedbackBanner?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pop = false

    var body: some View {
        ZStack {
            if let banner {
                VStack(spacing: 10) {
                    Image(systemName: banner.systemImage)
                        .font(.system(size: 84, weight: .bold))
                        .foregroundStyle(
                            LinearGradient(colors: banner.gradient, startPoint: .topLeading, endPoint: .bottomTrailing))
                        .shadow(color: banner.tint.opacity(0.6), radius: 18)
                        .symbolEffect(.bounce, value: banner.id)
                        .scaleEffect(pop ? 1.0 : 0.4)
                    Text(banner.headline)
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(colors: banner.gradient, startPoint: .leading, endPoint: .trailing))
                    if let sub = banner.subline {
                        Text(sub).font(.headline.weight(.semibold)).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 30).padding(.horizontal, 40)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: banner.gradient, startPoint: .topLeading, endPoint: .bottomTrailing)
                                .opacity(0.7), lineWidth: 2))
                .shadow(color: banner.tint.opacity(0.35), radius: 30, y: 12)
                .scaleEffect(pop ? 1 : 0.85)
                .opacity(pop ? 1 : 0)
                .offset(y: pop ? 0 : 20)
                .transition(.scale(scale: 0.7).combined(with: .opacity))
                .id(banner.id)
                .onAppear {
                    pop = false
                    withAnimation(reduceMotion ? .easeOut(duration: 0.2)
                                  : .spring(response: 0.45, dampingFraction: 0.55)) { pop = true }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
