import SwiftUI
import TriAddCore

struct MenuView: View {
    var onPlay: () -> Void
    var onTutorial: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager
    @State private var showSettings = false
    @State private var showMultiplayer = false

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            // Wordmark: three overlapping primary circles → the "tri-add" idea.
            ZStack {
                Circle().fill(.red).frame(width: 64).offset(x: -22, y: 0).blendMode(.screen)
                Circle().fill(.green).frame(width: 64).offset(x: 22, y: 0).blendMode(.screen)
                Circle().fill(.blue).frame(width: 64).offset(x: 0, y: 28).blendMode(.screen)
            }
            .frame(height: 110)

            Text("Tri-Add")
                .font(.system(size: 52, weight: .heavy, design: .rounded))
            Text("The color mixing game")
                .font(.headline)
                .foregroundStyle(.secondary)

            if store.bestScore > 0 {
                Text("Best: \(store.bestScore)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            VStack(spacing: 14) {
                bigButton("Play", icon: "play.fill", tint: .accentColor) { tap(); onPlay() }
                bigButton("Versus & Co-op", icon: "person.2.fill", tint: .purple) { tap(); showMultiplayer = true }
                bigButton("How to Play", icon: "graduationcap.fill", tint: .teal) { tap(); onTutorial() }
                HStack(spacing: 14) {
                    smallButton("Game Center", icon: "gamecontroller.fill") { tap(); gameCenter.showDashboard() }
                    smallButton("Settings", icon: "gearshape.fill") { tap(); showSettings = true }
                }
            }
            .padding(.horizontal, 28)

            Spacer()
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showMultiplayer) {
            TurnBasedLobbyView()
                .environmentObject(gameCenter)
                .environmentObject(store)
                .environmentObject(audio)
        }
    }

    private func tap() { audio.playMenuTap() }

    private func bigButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .background(tint.gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
    }

    private func smallButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
