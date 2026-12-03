import SwiftUI
import TetherKit
import TriAddCore

/// "Play with Friends": host a lobby (link / QR), race the same seeded rounds as
/// friends on any device, watch the live scoreboard. Game Center and iMessage
/// matches are separate and untouched.
struct CrossPlayView: View {
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: CrossPlayModel

    init(displayName: String) {
        _model = StateObject(wrappedValue: CrossPlayModel(displayName: displayName))
    }

    var body: some View {
        ZStack {
            switch model.phase {
            case .lobby:
                if !model.isOnline && !model.lobby.isConnected { offline } else { lobbyScreen }
            case .racing, .finished:
                CrossPlayRaceView(model: model, onExit: close)
            }
        }
        .background(Color(white: 0.05).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .task { model.begin() }
        .onChange(of: model.lobby.myId) { old, new in model.myIdChanged(from: old, to: new) }
        .onChange(of: model.lobby.peers) { _, _ in model.rosterChanged() }
        .onChange(of: model.lobby.state) { _, _ in model.connectionChanged() }
        .interactiveDismissDisabled(model.phase != .lobby)
    }

    private func close() {
        Task { await model.leave(); dismiss() }
    }

    private var lobbyScreen: some View {
        ZStack(alignment: .topLeading) {
            LobbyView(lobby: model.lobby, minimumPlayers: 2) {
                audio.playMenuTap()
                model.hostStart()
            }
            Button(action: close) {
                Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                    .padding(16)
            }
            .accessibilityLabel(Text("Close"))
            .accessibilityIdentifier("crossplay.close")
        }
    }

    /// The rest of the app is offline-capable; only this mode needs a network.
    private var offline: some View {
        VStack(spacing: 14) {
            Image(systemName: "wifi.slash").font(.system(size: 44, weight: .semibold)).foregroundStyle(.secondary)
            Text("You're offline").font(.title2.weight(.bold))
            Text("Play with Friends needs an internet connection. Everything else in Tri-Add still works offline.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Close", action: close).buttonStyle(.borderedProminent).padding(.top, 8)
                .accessibilityIdentifier("crossplay.offlineClose")
        }
        .padding(32)
        .accessibilityIdentifier("crossplay.offline")
    }
}

/// The race itself: shared board + live standings of every player.
struct CrossPlayRaceView: View {
    @ObservedObject var model: CrossPlayModel
    var onExit: () -> Void
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var inputLocked = false
    @State private var banner: (title: String, subtitle: String?, tint: Color)?
    @State private var burst: UUID?
    @State private var burstColors: [Color] = []

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.06), Color(red: 0.10, green: 0.08, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            AnimatedSpectrumBackground(opacity: 0.16).ignoresSafeArea()
            VStack(spacing: 10) {
                header
                if let round = model.currentRound {
                    MixBoardView(round: round, interactive: !inputLocked, previewBudget: round.previewBudget) { i, j in
                        answer(i, j)
                    }
                    .id(round.id)
                    .transition(reduceMotion ? .opacity : .asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .scale.combined(with: .opacity)))
                } else {
                    finishedCard
                }
                scoreboard
            }
            .padding(.vertical, 8)
            .overlay { if let burst { ParticleBurst(colors: burstColors, count: 26, spread: 200).id(burst) } }
            .overlay { bannerView }
            .animation(.spring(response: 0.4, dampingFraction: 0.8), value: model.index)
            .animation(.snappy, value: model.standings)
        }
    }

    // MARK: header / scoreboard

    private var header: some View {
        HStack {
            Button(action: onExit) {
                Label("Leave", systemImage: "xmark").font(.caption.weight(.bold))
            }
            .buttonStyle(.bordered).tint(.secondary)
            .accessibilityIdentifier("crossplay.leave")
            Spacer()
            if model.lobby.state != .connected {
                Label("Reconnecting…", systemImage: "wifi.exclamationmark")
                    .font(.caption.weight(.semibold)).foregroundStyle(.orange)
            }
            Text("ROUND \(min(model.index + 1, total))/\(total)")
                .font(.caption.weight(.bold)).tracking(1).foregroundStyle(.white.opacity(0.7))
                .accessibilityIdentifier("crossplay.round")
        }
        .padding(.horizontal, 14)
    }

    private var total: Int { model.setup?.rounds ?? RaceSetup.defaultRounds }

    private var scoreboard: some View {
        VStack(spacing: 6) {
            ForEach(Array(model.standings.enumerated()), id: \.element.id) { rank, row in
                HStack(spacing: 10) {
                    Text("\(rank + 1)").font(.caption.weight(.heavy)).foregroundStyle(.white.opacity(0.5)).frame(width: 16)
                    Text(row.name + (row.isMe ? " (\(String(localized: "you")))" : ""))
                        .font(.subheadline.weight(row.isMe ? .bold : .regular)).lineLimit(1)
                    Spacer()
                    if row.finished {
                        Image(systemName: "flag.checkered").font(.caption).foregroundStyle(.cyan)
                    } else {
                        Text("\(row.done)/\(total)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    Text("\(row.score)").font(.system(.headline, design: .rounded).monospacedDigit())
                        .contentTransition(.numericText())
                        .accessibilityIdentifier(row.isMe ? "crossplay.score.me" : "crossplay.score.\(row.id)")
                }
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(row.isMe ? Color.cyan.opacity(0.16) : Color.white.opacity(0.06)))
            }
        }
        .padding(.horizontal, 14)
        .accessibilityIdentifier("crossplay.scoreboard")
    }

    // MARK: finished

    private var finishedCard: some View {
        VStack(spacing: 14) {
            Spacer(minLength: 0)
            if model.phase == .finished {
                Image(systemName: model.iWon ? "trophy.fill" : "flag.checkered")
                    .font(.system(size: 54)).foregroundStyle(model.iWon ? Color.cyan : Color.pink)
                Text(resultTitle).font(.system(size: 28, weight: .black, design: .rounded))
                    .multilineTextAlignment(.center).accessibilityIdentifier("crossplay.outcome")
                if model.lobby.isHost {
                    Button {
                        audio.playMenuTap(); model.hostStart()
                    } label: {
                        Label("Play Again", systemImage: "arrow.counterclockwise").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 14).contentShape(Rectangle())
                    }
                    .glassEffect(.regular.tint(.blue).interactive(), in: .rect(cornerRadius: 16))
                    .buttonStyle(.plain).padding(.horizontal, 30)
                    .accessibilityIdentifier("crossplay.again")
                } else {
                    Text("Waiting for the host to start another round…")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            } else {
                ProgressView().controlSize(.large)
                Text("You're done! Waiting for the others…").font(.title3.weight(.bold))
                    .multilineTextAlignment(.center).accessibilityIdentifier("crossplay.waiting")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20)
    }

    private var resultTitle: String {
        let names = model.winnerNames
        if model.iWon { return names.count > 1 ? String(localized: "It's a tie!") : String(localized: "You win! 🎉") }
        guard let n = names.first else { return String(localized: "Tie game") }
        return String(localized: "\(n) wins")
    }

    // MARK: answering

    private func answer(_ i: Int, _ j: Int) {
        guard !inputLocked, let r = model.submit(i, j) else { return }
        inputLocked = true
        audio.playColorJoin()
        audio.handle(r.correct ? .correct(exact: r.exact, streak: model.streak) : .incorrect(livesRemaining: 0))
        let tint: Color = r.exact ? .cyan : (r.correct ? .green : .red)
        let title = r.exact ? String(localized: "Perfect!") : (r.correct ? String(localized: "Nice!") : String(localized: "Missed"))
        withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
            banner = (title, r.correct ? "+\(r.points)" : nil, tint)
        }
        if r.correct, !reduceMotion {
            burstColors = r.exact ? [.cyan, .white, .pink, .mint] : [.green, .mint, .cyan, .blue]
            burst = UUID()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.5 : 0.8)) {
            inputLocked = false
            withAnimation { banner = nil }
        }
    }

    @ViewBuilder private var bannerView: some View {
        if let banner {
            VStack(spacing: 2) {
                Text(banner.title).font(.title2.weight(.heavy))
                if let s = banner.subtitle { Text(s).font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8)) }
            }
            .padding(.horizontal, 22).padding(.vertical, 12)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(banner.tint, lineWidth: 2))
            .foregroundStyle(banner.tint)
            .transition(.scale(scale: 0.7).combined(with: .opacity))
        }
    }
}
