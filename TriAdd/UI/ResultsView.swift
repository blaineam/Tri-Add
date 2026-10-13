import SwiftUI
import TriAddCore

struct ResultsView: View {
    let finalScore: Int
    let level: Int
    let maxD: Double
    var onPlayAgain: () -> Void
    var onMenu: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pop = false
    @State private var shownLevel = 0
    @State private var burstID: UUID?

    /// A run is a "new best" when it ties or beats the stored best level (the
    /// store has already committed it by the time results show) and is past
    /// level 1.
    static func isNewBest(level: Int, bestLevel: Int) -> Bool { level >= bestLevel && level > 1 }

    static let shareURL = "https://wemiller.com/apps/tri-add/"

    /// A single combined string — passing text + URL as separate activity
    /// items makes some targets (e.g. Copy) serialize a plist blob.
    static func shareText(level: Int) -> String {
        String(localized: "I reached Level \(level) in Tri-Add! 🎨 The color mixing game:") + " " + shareURL
    }

    private var isNewBest: Bool { Self.isNewBest(level: level, bestLevel: store.bestLevel) }
    private var burstColors: [Color] {
        isNewBest ? [.yellow, .orange, .pink, .white] : [.cyan, .green, .blue, .purple]
    }

    var body: some View {
        ZStack {
            AnimatedSpectrumBackground(opacity: 0.3)

            VStack(spacing: 18) {
                Spacer()
                TriAddMark(size: 72)
                Text(isNewBest ? "New Best!" : "Game Over")
                    .font(.system(size: 34, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient(
                        colors: isNewBest ? [.yellow, .orange, .pink] : [.orange, .red],
                        startPoint: .leading, endPoint: .trailing))
                    .accessibilityIdentifier("results.title")

                // Hero level reveal.
                VStack(spacing: 2) {
                    Text("LEVEL REACHED")
                        .font(.caption.weight(.bold)).tracking(3).foregroundStyle(.secondary)
                    Text("\(shownLevel)")
                        .font(.system(size: 86, weight: .black, design: .rounded).monospacedDigit())
                        .foregroundStyle(LinearGradient(colors: [.cyan, .blue, .purple],
                                                        startPoint: .top, endPoint: .bottom))
                        .contentTransition(.numericText(value: Double(shownLevel)))
                        .shadow(color: .cyan.opacity(0.45), radius: 18)
                        .scaleEffect(pop ? 1 : 0.4)
                        .accessibilityIdentifier("results.level")
                    if isNewBest {
                        Label("Crowned!", systemImage: "crown.fill")
                            .font(.headline.weight(.heavy)).foregroundStyle(.yellow)
                            .shadow(color: .yellow.opacity(0.6), radius: 8)
                            .scaleEffect(pop ? 1 : 0.2)
                            .accessibilityIdentifier("results.crown")
                    }
                }

                // Stat pills.
                HStack(spacing: 10) {
                    statPill(String(localized: "Score"), "\(finalScore)", "star.fill", .yellow, id: "results.score")
                    statPill(String(localized: "Max"), "\(Int(maxD * 100))%", "speedometer", .orange, id: "results.max")
                    if store.bestLevel > 0 {
                        statPill(String(localized: "Best"), String(localized: "Lv \(store.bestLevel)"), "crown.fill", .cyan,
                                 id: "results.best")
                    }
                }
                .padding(.top, 4)

                Spacer()

                VStack(spacing: 14) {
                    Button {
                        audio.playMenuTap(); onPlayAgain()
                    } label: {
                        Label("Play Again", systemImage: "arrow.clockwise")
                            .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 18))
                    .accessibilityIdentifier("results.playAgain")

                    HStack(spacing: 14) {
                        Button { audio.playMenuTap(); shareScore() } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
                        .accessibilityIdentifier("results.share")
                        Button { audio.playMenuTap(); onMenu() } label: {
                            Label("Menu", systemImage: "house.fill")
                                .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
                        .accessibilityIdentifier("results.menu")
                    }
                }
                .padding(.horizontal, 28)
                Spacer()
            }

            if let burstID {
                ParticleBurst(colors: burstColors, count: isNewBest ? 52 : 34,
                              spread: 320, shapeKind: .confetti)
                    .id(burstID)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            audio.playLogo()
            burstID = UUID()
            if reduceMotion {
                shownLevel = level; pop = true
            } else {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { pop = true }
                withAnimation(.easeOut(duration: 0.7)) { shownLevel = level }
            }
        }
    }

    private func statPill(_ label: String, _ value: String, _ icon: String, _ tint: Color, id: String) -> some View {
        VStack(spacing: 2) {
            Label(value, systemImage: icon)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(tint)
                .accessibilityIdentifier(id)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.vertical, 8).padding(.horizontal, 14)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func shareScore() {
        store.recordShare()
        #if canImport(UIKit)
        let text = Self.shareText(level: level)
        let av = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        guard let presenter = UIApplication.shared.topViewController else { return }
        // On iPad the activity sheet is a popover, and UIKit throws (crashing
        // the app) when a popover has no anchor. Center it, arrowless.
        if let popover = av.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY,
                                        width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        presenter.present(av, animated: true)
        #endif
    }
}

#if canImport(UIKit)
import UIKit
extension UIApplication {
    var topViewController: UIViewController? {
        let scene = connectedScenes.first { $0.activationState == .foregroundActive } as? UIWindowScene
        var top = scene?.keyWindow?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
extension UIWindowScene {
    var keyWindow: UIWindow? { windows.first { $0.isKeyWindow } }
}
#endif
