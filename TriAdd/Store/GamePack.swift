//
//  GamePack.swift
//  Tri-Add
//
//  The optional one-time packs. Every pack is a non-consumable, $1.99, and
//  adds variety only: nothing here changes a puzzle's colours, the mixing
//  rules, scoring, lives, Game Center or multiplayer. The free app keeps every
//  mode, the classic backdrop and soundtrack, and all accessibility features.
//
//  Two kinds:
//    * Look & Sound: a backdrop palette and an alternate generated soundtrack.
//    * Challenges: a fixed set of 20 curated puzzles with its own bests.
//
//  Owner rules (2026-12-10): $1.99 each; ONE pack of the player's choice is
//  free (a one-time claim); the Player Won subscription unlocks all of them
//  while subscribed; Tri-Add was $4.99 up front, so existing payers are
//  recognised (see `PackAccess`), but anything NEW costs money for everyone.
//

import SwiftUI
import TriAddCore

enum GamePack: String, CaseIterable, Identifiable, Sendable {
    // Look & Sound
    case neon, pastel, earth, retro
    // Challenges (slugs match `ChallengeCatalog` ids)
    case precision, painter, gauntlet

    var id: String { rawValue }

    enum Kind: Sendable { case lookAndSound, challenge }

    var kind: Kind {
        switch self {
        case .neon, .pastel, .earth, .retro: .lookAndSound
        case .precision, .painter, .gauntlet: .challenge
        }
    }

    static var lookPacks: [GamePack] { allCases.filter { $0.kind == .lookAndSound } }
    static var challengePacks: [GamePack] { allCases.filter { $0.kind == .challenge } }

    // MARK: Store identity

    /// App Store product ids allow letters, digits, underscores and periods, so
    /// the hyphen in `com.cenode.Tri-Add` becomes an underscore (the same rule
    /// as the Suite's `SuiteProductID.safe`).
    static let productPrefix = "com.cenode.Tri_Add.pack."
    var productID: String { Self.productPrefix + rawValue }

    static func pack(forProductID id: String) -> GamePack? {
        guard id.hasPrefix(productPrefix) else { return nil }
        return GamePack(rawValue: String(id.dropFirst(productPrefix.count)))
    }

    // MARK: Content

    var challenge: ChallengeDefinition? {
        kind == .challenge ? ChallengeCatalog.definition(id: rawValue) : nil
    }

    var palette: SpectrumPalette {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }
        switch self {
        case .neon: return SpectrumPalette(first: c(1.00, 0.20, 0.65), second: c(0.10, 0.90, 1.00), third: c(0.55, 0.25, 1.00))
        case .pastel: return SpectrumPalette(first: c(1.00, 0.72, 0.60), second: c(0.60, 0.95, 0.78), third: c(0.75, 0.70, 1.00))
        case .earth: return SpectrumPalette(first: c(0.80, 0.38, 0.25), second: c(0.50, 0.55, 0.25), third: c(0.90, 0.65, 0.20))
        case .retro: return SpectrumPalette(first: c(0.20, 1.00, 0.40), second: c(1.00, 0.70, 0.10), third: c(0.20, 0.85, 0.90))
        case .precision, .painter, .gauntlet: return .classic
        }
    }

    var musicStyle: MusicStyle {
        switch self {
        case .neon: .neon
        case .pastel: .pastel
        case .earth: .earth
        case .retro: .retro
        case .precision, .painter, .gauntlet: .synthwave
        }
    }

    var symbol: String {
        switch self {
        case .neon: "sparkles"
        case .pastel: "cloud.fill"
        case .earth: "leaf.fill"
        case .retro: "tv"
        case .precision: "scope"
        case .painter: "paintbrush.pointed.fill"
        case .gauntlet: "arrow.left.arrow.right"
        }
    }

    // MARK: Copy (English source; translated in the string catalog)

    var displayName: String {
        switch self {
        case .neon: String(localized: "Neon Night")
        case .pastel: String(localized: "Pastel Dream")
        case .earth: String(localized: "Earth Tones")
        case .retro: String(localized: "Retro CRT")
        case .precision: String(localized: "Hairline")
        case .painter: String(localized: "Painter's Trial")
        case .gauntlet: String(localized: "Inversion Gauntlet")
        }
    }

    var summary: String {
        switch self {
        case .neon: String(localized: "A hot pink, cyan and violet backdrop with a faster, brighter soundtrack.")
        case .pastel: String(localized: "A soft peach, mint and lavender backdrop with a slow, gentle soundtrack.")
        case .earth: String(localized: "A terracotta, olive and ochre backdrop with a warm, unhurried soundtrack.")
        case .retro: String(localized: "A phosphor green, amber and cyan backdrop with a chiptune-style soundtrack.")
        case .precision: String(localized: "20 fixed light-mixing puzzles that climb from gentle to razor-thin differences.")
        case .painter: String(localized: "20 fixed paint-mixing puzzles, from a warm-up to the hardest pigments.")
        case .gauntlet: String(localized: "20 fixed puzzles where light and paint trade places every round.")
        }
    }
}

// MARK: - Pure access rules (unit-tested)

enum PackAccess {
    /// The first build that sells packs. Tri-Add was $4.99 up front, so anyone
    /// whose ORIGINAL install is an earlier build paid and is an "existing
    /// buyer". Build numbers are the Xcode Cloud run number, so this is set to
    /// (highest build already in App Store Connect) + 1 AT RELEASE TIME, in the
    /// release commit. 0 means "not yet set": nobody is recognised as an
    /// existing buyer, which fails safe (it can only withhold a thank-you, never
    /// grant or remove access, because every pack is new content).
    static let firstPaidBuild = 20

    /// How many packs a player may claim for free, once.
    static let freePicks = 1

    /// `AppTransaction.originalAppVersion` is the CFBundleVersion of the first
    /// install on iOS. Unknown or unparsable means not an existing buyer.
    static func isExistingBuyer(originalAppVersion: String?, firstPaidBuild: Int = PackAccess.firstPaidBuild) -> Bool {
        guard let raw = originalAppVersion,
              let build = Int(raw.trimmingCharacters(in: .whitespaces)) else { return false }
        return build < firstPaidBuild
    }

    /// Packs an existing buyer keeps without paying: everything that was live
    /// and paid-for when the app was $4.99. The core game, every mode and the
    /// classic look all stay free for everyone, so nothing that existed is
    /// gated, and every pack is new content that costs money for everyone
    /// (owner rule). The hook stays so a future gated-but-legacy feature has
    /// one place to be listed.
    static func isIncludedForExistingBuyers(_ pack: GamePack) -> Bool { false }

    static func isUnlocked(_ pack: GamePack, purchased: Set<GamePack>, freePick: GamePack?,
                           bundleActive: Bool, existingBuyer: Bool) -> Bool {
        purchased.contains(pack)
            || freePick == pack
            || bundleActive
            || (existingBuyer && isIncludedForExistingBuyers(pack))
    }

    /// The look to actually show for a saved choice. A saved look the player no
    /// longer has (refund, lapsed subscription, entitlement not yet confirmed)
    /// shows the free classic one, without overwriting the saved choice.
    static func effectiveLook(saved: GamePack?, unlocked: (GamePack) -> Bool) -> GamePack? {
        guard let saved, saved.kind == .lookAndSound, unlocked(saved) else { return nil }
        return saved
    }
}
