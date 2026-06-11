import SwiftUI
import TriAddCore

/// In-app rendering of the Game Center achievement badge art — the same
/// symbol-on-brand-gradient design `scripts/achievement-art.swift` uploads to
/// App Store Connect, so the Settings list matches Game Center exactly.
/// Circular like the Game Center dashboard; locked badges render desaturated
/// with a small lock.
struct AchievementBadge: View {
    let achievementID: String
    var unlocked: Bool
    var size: CGFloat = 40

    private struct Spec {
        let symbol: String
        let top: Color
        let bottom: Color
        init(_ symbol: String, _ top: (Double, Double, Double), _ bottom: (Double, Double, Double)) {
            self.symbol = symbol
            self.top = Color(red: top.0, green: top.1, blue: top.2)
            self.bottom = Color(red: bottom.0, green: bottom.1, blue: bottom.2)
        }
    }

    // Keep in sync with scripts/achievement-art.swift (the ASC upload source).
    private static let specs: [String: Spec] = [
        Achievements.firstMove:          Spec("play.fill",                    (0.20, 0.70, 1.0),  (0.10, 0.30, 0.85)),
        Achievements.constantColor:      Spec("calendar",                     (0.30, 0.80, 0.70), (0.10, 0.45, 0.55)),
        Achievements.perfect10:          Spec("checkmark.seal.fill",          (0.40, 0.85, 0.45), (0.10, 0.55, 0.35)),
        Achievements.colorBlind:         Spec("eye.slash.fill",               (0.55, 0.55, 0.60), (0.25, 0.25, 0.32)),
        Achievements.designer:           Spec("pencil.and.outline",           (0.95, 0.55, 0.30), (0.70, 0.25, 0.20)),
        Achievements.spectrumSpecialist: Spec("rainbow",                      (0.85, 0.35, 0.90), (0.30, 0.30, 0.85)),
        Achievements.extraLife:          Spec("heart.fill",                   (1.0, 0.45, 0.55),  (0.80, 0.15, 0.30)),
        Achievements.colorTheWorld:      Spec("globe",                        (0.30, 0.75, 1.0),  (0.15, 0.40, 0.80)),
        Achievements.firstSubtractive:   Spec("paintbrush.fill",              (0.65, 0.45, 0.95), (0.35, 0.20, 0.70)),
        Achievements.subtractiveMaster:  Spec("paintbrush.pointed.fill",      (0.55, 0.30, 0.90), (0.25, 0.12, 0.55)),
        Achievements.firstInversion:     Spec("arrow.triangle.2.circlepath",  (0.55, 0.45, 0.95), (0.30, 0.25, 0.80)),
        Achievements.inversionSurvivor:  Spec("shield.fill",                  (0.40, 0.50, 0.95), (0.20, 0.25, 0.70)),
        Achievements.highDifficulty:     Spec("flame.fill",                   (1.0, 0.55, 0.20),  (0.85, 0.25, 0.10)),
        Achievements.maxDifficulty:      Spec("crown.fill",                   (1.0, 0.80, 0.25),  (0.90, 0.45, 0.10)),
        Achievements.coopComplete:       Spec("person.2.fill",                (0.30, 0.85, 0.70), (0.10, 0.55, 0.50)),
        Achievements.multiplayerWin:     Spec("trophy.fill",                  (1.0, 0.82, 0.30),  (0.85, 0.55, 0.10)),
        Achievements.multiplayer10Wins:  Spec("rosette",                      (1.0, 0.75, 0.30),  (0.80, 0.40, 0.15)),
        Achievements.perfectStreak10:    Spec("star.fill",                    (0.40, 0.90, 1.0),  (0.15, 0.55, 0.90)),
    ]

    var body: some View {
        let spec = Self.specs[achievementID]
        ZStack {
            LinearGradient(colors: [spec?.top ?? .gray, spec?.bottom ?? Color(white: 0.25)],
                           startPoint: .top, endPoint: .bottom)
            // Soft top highlight, matching the rendered PNG art.
            LinearGradient(colors: [.white.opacity(0.18), .clear],
                           startPoint: .top, endPoint: .bottom)
            Image(systemName: spec?.symbol ?? "seal")
                .font(.system(size: size * 0.44, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.35), radius: size * 0.05, y: size * 0.02)
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .saturation(unlocked ? 1 : 0)
        .opacity(unlocked ? 1 : 0.45)
        .overlay(alignment: .bottomTrailing) {
            if !unlocked {
                Image(systemName: "lock.circle.fill")
                    .font(.system(size: size * 0.34))
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(.white, .gray)
                    .offset(x: 2, y: 2)
            }
        }
        .accessibilityHidden(true)
    }
}
