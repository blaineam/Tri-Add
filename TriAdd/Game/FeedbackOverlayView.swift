import SwiftUI
import TriAddCore

/// A brief, gameplay-interrupting banner: a celebration on success, an
/// awareness flash on failure, a flip announcement on inversion. Pure
/// presentation driven by a `FeedbackBanner` value the app layer derives from
/// `FeedbackEvent`s.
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
        case .success, .perfect, .lifeGained: return .green
        case .failure:    return .red
        case .inversion:  return .purple
        case .gameOver:   return .orange
        }
    }

    static func == (lhs: FeedbackBanner, rhs: FeedbackBanner) -> Bool { lhs.id == rhs.id }
}

struct FeedbackOverlayView: View {
    let banner: FeedbackBanner?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let banner {
                VStack(spacing: 12) {
                    Image(systemName: banner.systemImage)
                        .font(.system(size: 76, weight: .bold))
                        .foregroundStyle(banner.tint)
                        .symbolEffect(.bounce, value: banner.id)
                    Text(banner.headline)
                        .font(.largeTitle.weight(.heavy))
                        .multilineTextAlignment(.center)
                    if let sub = banner.subline {
                        Text(sub).font(.headline).foregroundStyle(.secondary)
                    }
                }
                .padding(28)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .strokeBorder(banner.tint.opacity(0.6), lineWidth: 2)
                )
                .shadow(color: .black.opacity(0.3), radius: 20, y: 10)
                .transition(reduceMotion
                            ? .opacity
                            : .scale(scale: 0.6).combined(with: .opacity))
                .id(banner.id)
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.4, dampingFraction: 0.6),
                   value: banner?.id)
        .allowsHitTesting(false)
    }
}
