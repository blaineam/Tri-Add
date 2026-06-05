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

    @State private var breathe = false

    var body: some View {
        ZStack {
            AnimatedSpectrumBackground(opacity: 0.32)
            menuContent
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showMultiplayer) {
            TurnBasedLobbyView()
                .environmentObject(gameCenter)
                .environmentObject(store)
                .environmentObject(audio)
        }
    }

    private var menuContent: some View {
        VStack(spacing: 28) {
            Spacer()

            // Wordmark: the Tri-Add intersection mark, gently breathing.
            TriAddMark(size: 120)
                .shadow(color: .cyan.opacity(0.35), radius: 28, y: 0)
                .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                .scaleEffect(breathe ? 1.04 : 0.98)
                .animation(.easeInOut(duration: 3).repeatForever(autoreverses: true), value: breathe)
                .onAppear { breathe = true }

            Text("Tri-Add")
                .font(.system(size: 52, weight: .heavy, design: .rounded))
            Text("The color mixing game")
                .font(.headline)
                .foregroundStyle(.secondary)

            if store.bestLevel > 0 {
                Text("Best: Level \(store.bestLevel)")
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
