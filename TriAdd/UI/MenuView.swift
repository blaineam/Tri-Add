import MillerSuite
import SwiftUI
import TriAddCore

struct MenuView: View {
    var onPlay: () -> Void
    var onPlayPaint: () -> Void
    var onTutorial: () -> Void

    @EnvironmentObject private var audio: AudioManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var gameCenter: GameCenterManager
    @State private var showSettings = false
    @State private var showMultiplayer = false
    @State private var showCrossPlay = false
    @State private var showChallenges = false
    @State private var packsRequest: PacksRequest?

    /// Any pack or plan, or the app bought when it was paid: the plans button turns quiet.
    private var ownsSomething: Bool {
        let packs = PackStore.shared
        return !packs.purchased.isEmpty || packs.freePick != nil || packs.isExistingBuyer
            || packs.bundleActive || PlayerWon.shared.isActive
    }

    var body: some View {
        ZStack {
            AnimatedSpectrumBackground(opacity: 0.32)
            // Small resizable windows (iPadOS) can be shorter than the menu's
            // fixed content — fall back to scrolling instead of clipping.
            ViewThatFits(in: .vertical) {
                menuContent(spaced: true)
                ScrollView(showsIndicators: false) { menuContent(spaced: false) }
            }
            // Its own strip above the menu, so it never covers any of it.
            .safeAreaInset(edge: .top, alignment: .trailing, spacing: 0) {
                SuitePlansButton(owned: ownsSomething,
                                 colors: [Color(red: 0.25, green: 0.42, blue: 1), Color(red: 0.63, green: 0.17, blue: 0.88)]) {
                    tap()
                    PlansOffer.center.plansOpened()
                    packsRequest = PacksRequest()
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .packSheet($packsRequest)
        .suiteOffer(PlansOffer.center) { PackSheet(isPresented: PlansOffer.center.presentation) }
        .onAppear { PlansOffer.center.calmMoment() }
        .onDisappear { PlansOffer.center.startedSomething() }
        .fullScreenCover(isPresented: $showCrossPlay) {
            CrossPlayView(displayName: gameCenter.isAuthenticated ? gameCenter.localDisplayName : "")
                .environmentObject(audio)
        }
        .sheet(isPresented: $showChallenges) {
            ChallengesView().environmentObject(audio)
        }
        .sheet(isPresented: $showMultiplayer) {
            TurnBasedLobbyView()
                .environmentObject(gameCenter)
                .environmentObject(store)
                .environmentObject(audio)
        }
    }

    /// `spaced: true` centers with Spacers (normal full-size layout);
    /// `spaced: false` is the compact scrolling variant where Spacers would
    /// collapse anyway — fixed padding keeps it tidy.
    private func menuContent(spaced: Bool) -> some View {
        VStack(spacing: 28) {
            if spaced { Spacer() }

            // Wordmark: the Tri-Add mark — tap it for a fun break-apart/reform!
            TappableTriAddMark(size: 120) { audio.playLogo() }

            Text("Tri-Add")
                .font(.system(size: 52, weight: .heavy, design: .rounded))
                .accessibilityIdentifier("menu.title")
            Text("The color mixing game")
                .font(.headline)
                .foregroundStyle(.secondary)

            if store.bestLevel > 0 {
                Text("Best: Level \(store.bestLevel)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("menu.bestLevel")
            }

            if spaced { Spacer() }

            VStack(spacing: 14) {
                bigButton(String(localized: "Play"), icon: "play.fill", tint: .accentColor) { tap(); onPlay() }
                    .accessibilityIdentifier("menu.play")
                bigButton(String(localized: "Paint Mode"), icon: "paintpalette.fill", tint: .indigo) { tap(); onPlayPaint() }
                    .accessibilityIdentifier("menu.paint")
                bigButton(String(localized: "Versus & Co-op"), icon: "person.2.fill", tint: .purple) { tap(); showMultiplayer = true }
                    .accessibilityIdentifier("menu.multiplayer")
                bigButton(String(localized: "Play with Friends"), icon: "link", tint: .blue) { tap(); showCrossPlay = true }
                    .accessibilityIdentifier("menu.crossplay")
                bigButton(String(localized: "How to Play"), icon: "graduationcap.fill", tint: .teal) { tap(); onTutorial() }
                    .accessibilityIdentifier("menu.tutorial")
                HStack(spacing: 10) {
                    smallButton(String(localized: "Challenges"), icon: "flag.checkered") { tap(); showChallenges = true }
                        .accessibilityIdentifier("menu.challenges")
                    smallButton(String(localized: "Game Center"), icon: "gamecontroller.fill") { tap(); gameCenter.showDashboard() }
                        .accessibilityIdentifier("menu.gameCenter")
                    smallButton(String(localized: "Settings"), icon: "gearshape.fill") { tap(); showSettings = true }
                        .accessibilityIdentifier("menu.settings")
                }
            }
            .padding(.horizontal, 28)

            if spaced { Spacer() }
        }
        .padding(.vertical, spaced ? 0 : 24)
    }

    private func tap() { audio.playMenuTap() }

    private func bigButton(_ title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.title3.weight(.bold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                .contentShape(Rectangle())   // whole pill is tappable, not just the glyphs
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(tint).interactive(), in: .rect(cornerRadius: 18))
    }

    private func smallButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .contentShape(Rectangle())   // whole pill is tappable, not just the glyphs
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 14))
    }
}
