import Foundation

public enum TutorialPhase: String, Codable, Sendable, CaseIterable {
    case welcome
    case additiveBasics
    case additivePractice
    case subtractiveIntro
    case subtractivePractice
    case inversionWarning
    case inversionPractice
    case livesAndScore
    case done
}

public enum TutorialHighlight: String, Codable, Sendable {
    case none, bubbles, target, modeIndicator, livesHUD, scoreHUD
}

public enum TutorialAction: Codable, Sendable, Equatable {
    case tapToContinue
    case solveRound        // must select the correct pair on the demo round
    case observeInversion  // watch the flip play out
}

public struct TutorialStep: Codable, Sendable, Identifiable, Equatable {
    public let id: Int
    public let phase: TutorialPhase
    public let title: String
    public let body: String
    public let demoRound: Round?
    public let highlight: TutorialHighlight
    public let action: TutorialAction

    public init(id: Int, phase: TutorialPhase, title: String, body: String,
                demoRound: Round?, highlight: TutorialHighlight, action: TutorialAction) {
        self.id = id
        self.phase = phase
        self.title = title
        self.body = body
        self.demoRound = demoRound
        self.highlight = highlight
        self.action = action
    }
}

/// The ordered, deterministic interactive walkthrough that replaces the old
/// guide video. Demo rounds are built from a fixed seed so the tutorial plays
/// identically every time and the teaching examples are clean (red+green=yellow
/// for additive, cyan×yellow=green for subtractive).
public enum TutorialScript {

    public static func steps() -> [TutorialStep] {
        let gen = RoundGenerator()
        // Low difficulty so demo colors are primaries — easy to reason about.
        var rngA = SeededRNG(seed: 0xADD17)
        let additiveDemo = gen.makeRound(index: 0, d: 0.0, mode: .additive,
                                         isInversionRound: false, rng: &rngA)
        var rngS = SeededRNG(seed: 0x5BADD)
        let subtractiveDemo = gen.makeRound(index: 0, d: 0.0, mode: .subtractive,
                                            isInversionRound: false, rng: &rngS)
        var rngI = SeededRNG(seed: 0x1273A)
        let inversionDemo = gen.makeRound(index: 0, d: 0.3, mode: .subtractive,
                                          isInversionRound: true, rng: &rngI)

        // One step per concept: the instruction sits above the *interactive*
        // board, so the player reads and does it on the same colors — no
        // separate "Continue" on a duplicate set.
        return [
            TutorialStep(id: 0, phase: .welcome,
                title: String(localized: "Welcome to Tri-Add", bundle: .module),
                body: String(localized: "Mix two of the three colors to match the target. Let's learn how.", bundle: .module),
                demoRound: nil, highlight: .none, action: .tapToContinue),
            TutorialStep(id: 1, phase: .additivePractice,
                title: String(localized: "Light Mixing", bundle: .module),
                body: String(localized: "In LIGHT mode colors add toward white — red + green makes yellow. Drag two bubbles together to match the target.", bundle: .module),
                demoRound: additiveDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 2, phase: .subtractivePractice,
                title: String(localized: "Paint Mixing", bundle: .module),
                body: String(localized: "In PAINT mode colors subtract toward black — cyan + yellow makes green. Mix to match.", bundle: .module),
                demoRound: subtractiveDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 3, phase: .inversionPractice,
                title: String(localized: "Inversions", bundle: .module),
                body: String(localized: "Every so often the game flips LIGHT ↔ PAINT — the badge and theme change. Solve the first round after a flip to earn a life. Try this one.", bundle: .module),
                demoRound: inversionDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 4, phase: .livesAndScore,
                title: String(localized: "Lives, Levels & Time", bundle: .module),
                body: String(localized: "Start with 3 lives (up to 5). Each round is timed — beat the clock. Earn lives with streaks, perfect mixes, surviving flips, and milestones. Every correct mix is a level.", bundle: .module),
                demoRound: nil, highlight: .livesHUD, action: .tapToContinue),
            TutorialStep(id: 5, phase: .done,
                title: String(localized: "You're Ready", bundle: .module),
                body: String(localized: "Mix fast, mix clean, and chase the spectrum. Good luck!", bundle: .module),
                demoRound: nil, highlight: .none, action: .tapToContinue),
        ]
    }
}
