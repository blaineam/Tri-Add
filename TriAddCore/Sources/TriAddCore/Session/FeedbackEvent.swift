import Foundation

/// Why an extra life was granted — surfaced to the UI so the celebration can
/// name the reason ("5 in a row!", "Perfect!", "Survived the flip!").
public enum LifeGainReason: String, Codable, Sendable, CaseIterable {
    case streak5          // every 5-correct streak
    case perfectExact     // an exact (pre-quantization) match
    case survivedInversion// solved the first round of an inversion stage
    case scoreMilestone   // crossed a 1,000-point boundary
    case firstPlayOfDay   // first correct of a new calendar day

    public var headline: String {
        switch self {
        case .streak5:           return "5 in a row!"
        case .perfectExact:      return "Perfect mix!"
        case .survivedInversion: return "Survived the flip!"
        case .scoreMilestone:    return "Milestone!"
        case .firstPlayOfDay:    return "Welcome back!"
        }
    }
}

/// The appearance the app should present. Normally it respects the system
/// Light/Dark setting; during an inversion stage it forces the *opposite* of
/// the player's normal scheme as a second, unmissable signal that mixing has
/// flipped.
public enum AppearanceOverride: String, Codable, Sendable {
    case respectSystem
    case inverted
}

/// The one-way event contract the UI/audio layers observe. Core decides *what*
/// happened; the view layer owns the actual animations and sounds.
public enum FeedbackEvent: Sendable, Equatable {
    case roundPresented(Round)
    case correct(exact: Bool, streak: Int)
    case leveledUp(level: Int)
    case incorrect(livesRemaining: Int)
    case timeout(livesRemaining: Int)
    case lifeGained(reason: LifeGainReason, total: Int)
    case lifeLost(total: Int)
    case inversionBegan(to: MixMode)
    case inversionEnded(to: MixMode)
    case difficultyMilestone(d: Double)
    case gameOver(finalScore: Int, level: Int, maxD: Double)
}
