import SwiftUI
import TriAddCore

struct ResultsView: View {
    let finalScore: Int
    let maxD: Double
    var onPlayAgain: () -> Void
    var onMenu: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager

    private var isNewBest: Bool { finalScore >= store.bestScore && finalScore > 0 }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            Image(systemName: "flag.checkered.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.orange)
            Text("Game Over").font(.largeTitle.weight(.heavy))

            VStack(spacing: 6) {
                Text("\(finalScore)").font(.system(size: 56, weight: .heavy, design: .rounded).monospacedDigit())
                Text("points").font(.headline).foregroundStyle(.secondary)
                if isNewBest {
                    Label("New Best!", systemImage: "crown.fill")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.yellow)
                }
                Text("Reached \(Int(maxD * 100))% difficulty")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            Spacer()

            VStack(spacing: 14) {
                Button {
                    audio.playMenuTap(); onPlayAgain()
                } label: {
                    Label("Play Again", systemImage: "arrow.clockwise")
                        .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Color.accentColor.gradient, in: RoundedRectangle(cornerRadius: 18))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)

                HStack(spacing: 14) {
                    Button { audio.playMenuTap(); shareScore() } label: {
                        Label("Share", systemImage: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                    Button { audio.playMenuTap(); onMenu() } label: {
                        Label("Menu", systemImage: "house.fill")
                            .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 28)
            Spacer()
        }
    }

    private func shareScore() {
        store.recordShare()
        #if canImport(UIKit)
        let text = "I scored \(finalScore) in Tri-Add! 🎨"
        let av = UIActivityViewController(activityItems: [text], applicationActivities: nil)
        UIApplication.shared.topViewController?.present(av, animated: true)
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
