import Foundation

public struct Achievement: Sendable, Identifiable, Equatable {
    public let id: String
    public let title: String
    public let detail: String
    public let isLegacy: Bool
    public init(id: String, title: String, detail: String, isLegacy: Bool) {
        self.id = id
        self.title = title
        self.detail = detail
        self.isLegacy = isLegacy
    }

    /// `title` / `detail` stay English — they double as stable copy for Game
    /// Center parity and tests. The UI shows these, looked up in the package's
    /// string catalog (keyed by the English text).
    public var localizedTitle: String {
        Bundle.module.localizedString(forKey: title, value: title, table: nil)
    }
    public var localizedDetail: String {
        Bundle.module.localizedString(forKey: detail, value: detail, table: nil)
    }

    /// The package's resource bundle (tests check catalog coverage through it).
    static var resourceBundle: Bundle { .module }
}

/// Stable Game Center achievement identifiers + the full registry. Legacy ids
/// (the `grp.` ones, note `grp.FirstMovie` keeps its original misspelling and
/// `grp.perfect102` its trailing 2) are reused verbatim so achievements earned
/// on the original release stay earned. New ones use a `triadd.` namespace.
public enum Achievements {
    // Legacy — these are the EXACT vendor identifiers on the live app record
    // (App ID 860253889), verified via the ASC API. The app is not in a Game
    // Center group, so they are reported bare (no `grp.` prefix). Reusing them
    // verbatim keeps achievements earned on the 2014 release earned.
    public static let firstMove          = "FirstMovie"
    public static let constantColor      = "ConstantColor"
    public static let perfect10          = "perfect10"
    public static let colorBlind         = "ColorBlind"
    public static let designer           = "Designer"
    public static let spectrumSpecialist = "SpectrumSpecialist"
    public static let extraLife          = "ExtraLife"
    public static let colorTheWorld      = "ColortheWorld"
    // New
    public static let firstSubtractive   = "triadd.subtractive.first"
    public static let subtractiveMaster  = "triadd.subtractive.master"
    public static let firstInversion     = "triadd.inversion.first"
    public static let inversionSurvivor  = "triadd.inversion.survivor"
    public static let highDifficulty     = "triadd.difficulty.high"
    public static let maxDifficulty      = "triadd.difficulty.max"
    public static let coopComplete       = "triadd.coop.complete"
    public static let multiplayerWin     = "triadd.multiplayer.win"
    public static let multiplayer10Wins  = "triadd.multiplayer.tenwins"
    public static let perfectStreak10    = "triadd.streak.perfect10"

    public static let registry: [Achievement] = [
        .init(id: firstMove, title: "First Move", detail: "Make your first mix.", isLegacy: true),
        .init(id: constantColor, title: "Constant Color", detail: "Play 7 days in a row.", isLegacy: true),
        .init(id: perfect10, title: "Perfect 10", detail: "Get 10 correct in a row.", isLegacy: true),
        .init(id: colorBlind, title: "Color Blind", detail: "Miss 3 in a row.", isLegacy: true),
        .init(id: designer, title: "Designer", detail: "Reach mid difficulty.", isLegacy: true),
        .init(id: spectrumSpecialist, title: "Spectrum Specialist", detail: "Reach high difficulty.", isLegacy: true),
        .init(id: extraLife, title: "Extra Life", detail: "Earn a bonus life.", isLegacy: true),
        .init(id: colorTheWorld, title: "Color the World", detail: "Share Tri-Add.", isLegacy: true),
        .init(id: firstSubtractive, title: "Mixing Paint", detail: "Solve a subtractive round.", isLegacy: false),
        .init(id: subtractiveMaster, title: "Pigment Master", detail: "Solve 50 subtractive rounds.", isLegacy: false),
        .init(id: firstInversion, title: "Flipped", detail: "Experience your first inversion.", isLegacy: false),
        .init(id: inversionSurvivor, title: "Inversion Survivor", detail: "Survive 10 inversion stages.", isLegacy: false),
        .init(id: highDifficulty, title: "Into the Deep", detail: "Reach 90% difficulty.", isLegacy: false),
        .init(id: maxDifficulty, title: "Maxed Out", detail: "Reach full difficulty.", isLegacy: false),
        .init(id: coopComplete, title: "Better Together", detail: "Complete a co-op match.", isLegacy: false),
        .init(id: multiplayerWin, title: "Victory", detail: "Win a competitive match.", isLegacy: false),
        .init(id: multiplayer10Wins, title: "Champion", detail: "Win 10 competitive matches.", isLegacy: false),
        .init(id: perfectStreak10, title: "Flawless", detail: "Get 10 perfect mixes in a row.", isLegacy: false),
    ]
}

/// Persisted cumulative achievement state. The app stores this in the App Group
/// and feeds rounds into it; `recordRound` etc. return the newly-unlocked ids to
/// report to Game Center. Pure value type — no GameKit import in Core.
public struct AchievementProgress: Codable, Sendable {
    public var unlocked: Set<String>
    public var wrongStreak: Int
    public var exactStreak: Int
    public var subtractiveCorrect: Int
    public var inversionsSurvived: Int
    public var competitiveWins: Int
    public var consecutiveDays: Int
    public var lastPlayDay: Int

    public init(unlocked: Set<String> = [], wrongStreak: Int = 0, exactStreak: Int = 0,
                subtractiveCorrect: Int = 0, inversionsSurvived: Int = 0,
                competitiveWins: Int = 0, consecutiveDays: Int = 0, lastPlayDay: Int = 0) {
        self.unlocked = unlocked
        self.wrongStreak = wrongStreak
        self.exactStreak = exactStreak
        self.subtractiveCorrect = subtractiveCorrect
        self.inversionsSurvived = inversionsSurvived
        self.competitiveWins = competitiveWins
        self.consecutiveDays = consecutiveDays
        self.lastPlayDay = lastPlayDay
    }

    private mutating func unlock(_ id: String, into out: inout [String]) {
        if unlocked.insert(id).inserted { out.append(id) }
    }

    /// Record one resolved round; returns ids newly unlocked.
    public mutating func recordRound(correct: Bool, exact: Bool, mode: MixMode,
                                     dReached: Double, currentStreak: Int,
                                     survivedInversion: Bool, sawInversion: Bool,
                                     gainedLife: Bool) -> [String] {
        var out: [String] = []
        unlock(Achievements.firstMove, into: &out)

        if correct {
            wrongStreak = 0
            if currentStreak >= 10 { unlock(Achievements.perfect10, into: &out) }
            if mode == .subtractive {
                subtractiveCorrect += 1
                unlock(Achievements.firstSubtractive, into: &out)
                if subtractiveCorrect >= 50 { unlock(Achievements.subtractiveMaster, into: &out) }
            }
            if exact {
                exactStreak += 1
                if exactStreak >= 10 { unlock(Achievements.perfectStreak10, into: &out) }
            } else {
                exactStreak = 0
            }
            if survivedInversion {
                inversionsSurvived += 1
                if inversionsSurvived >= 10 { unlock(Achievements.inversionSurvivor, into: &out) }
            }
        } else {
            wrongStreak += 1
            exactStreak = 0
            if wrongStreak >= 3 { unlock(Achievements.colorBlind, into: &out) }
        }

        if sawInversion { unlock(Achievements.firstInversion, into: &out) }
        if gainedLife { unlock(Achievements.extraLife, into: &out) }
        if dReached >= 0.5 { unlock(Achievements.designer, into: &out) }
        if dReached >= 0.85 { unlock(Achievements.spectrumSpecialist, into: &out) }
        if dReached >= 0.9 { unlock(Achievements.highDifficulty, into: &out) }
        if dReached >= 1.0 { unlock(Achievements.maxDifficulty, into: &out) }
        return out
    }

    /// Record a calendar day of play; unlocks Constant Color at a 7-day run.
    public mutating func recordDailyPlay(today: Int) -> [String] {
        var out: [String] = []
        if today == lastPlayDay {
            // same day, no change
        } else if today == lastPlayDay + 1 {
            consecutiveDays += 1
        } else {
            consecutiveDays = 1
        }
        lastPlayDay = today
        if consecutiveDays >= 7 { unlock(Achievements.constantColor, into: &out) }
        return out
    }

    public mutating func recordShare() -> [String] {
        var out: [String] = []
        unlock(Achievements.colorTheWorld, into: &out)
        return out
    }

    public mutating func recordCoopComplete() -> [String] {
        var out: [String] = []
        unlock(Achievements.coopComplete, into: &out)
        return out
    }

    public mutating func recordCompetitiveWin() -> [String] {
        var out: [String] = []
        competitiveWins += 1
        unlock(Achievements.multiplayerWin, into: &out)
        if competitiveWins >= 10 { unlock(Achievements.multiplayer10Wins, into: &out) }
        return out
    }
}
