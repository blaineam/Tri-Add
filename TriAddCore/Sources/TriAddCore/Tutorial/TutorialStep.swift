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

        return [
            TutorialStep(id: 0, phase: .welcome,
                title: "Welcome to Tri-Add",
                body: "Mix two of the three colors to match the target. Let's learn how.",
                demoRound: nil, highlight: .none, action: .tapToContinue),
            TutorialStep(id: 1, phase: .additiveBasics,
                title: "Light Mixing",
                body: "In LIGHT mode, colors add together toward white. Red light + green light makes yellow.",
                demoRound: additiveDemo, highlight: .target, action: .tapToContinue),
            TutorialStep(id: 2, phase: .additivePractice,
                title: "Your Turn",
                body: "Drag two bubbles together to match the target swatch.",
                demoRound: additiveDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 3, phase: .subtractiveIntro,
                title: "Paint Mixing",
                body: "In PAINT mode, colors subtract toward black. Cyan paint + yellow paint makes green.",
                demoRound: subtractiveDemo, highlight: .modeIndicator, action: .tapToContinue),
            TutorialStep(id: 4, phase: .subtractivePractice,
                title: "Mix the Paint",
                body: "Same idea — but now the mixing is reversed. Match the target.",
                demoRound: subtractiveDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 5, phase: .inversionWarning,
                title: "Watch for Inversions",
                body: "Every so often the game flips between LIGHT and PAINT. The screen will switch theme and show a flip indicator.",
                demoRound: nil, highlight: .modeIndicator, action: .tapToContinue),
            TutorialStep(id: 6, phase: .inversionPractice,
                title: "It Just Flipped!",
                body: "Notice the indicator and theme change. Solve the first round after a flip to earn a life.",
                demoRound: inversionDemo, highlight: .bubbles, action: .solveRound),
            TutorialStep(id: 7, phase: .livesAndScore,
                title: "Lives & Streaks",
                body: "Start with 3 lives, up to 5. Earn more with streaks, perfect mixes, surviving flips, and milestones. Difficulty rises the longer you play.",
                demoRound: nil, highlight: .livesHUD, action: .tapToContinue),
            TutorialStep(id: 8, phase: .done,
                title: "You're Ready",
                body: "Mix fast, mix clean, and chase the spectrum. Good luck!",
                demoRound: nil, highlight: .none, action: .tapToContinue),
        ]
    }
}
