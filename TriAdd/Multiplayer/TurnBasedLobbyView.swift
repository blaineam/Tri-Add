import SwiftUI
import GameKit
import TriAddCore

/// Lobby for turn-based co-op + competitive matches. Pick a mode and length,
/// then matchmake through Game Center. When a match is ready, the player takes
/// one round per turn (rounds are recomputed from the match seed via
/// `MatchEngine`, so both devices solve identical puzzles).
struct TurnBasedLobbyView: View {
    @EnvironmentObject private var gameCenter: GameCenterManager
    @EnvironmentObject private var store: GameStore
    @EnvironmentObject private var audio: AudioManager
    @Environment(\.dismiss) private var dismiss

    @State private var mode: MatchMode = .competitive
    @State private var rounds = 10
    @State private var showMatchmaker = false
    @State private var activeMatch: ActiveMatch?
    @State private var error: String?

    private let roundOptions = [5, 8, 10, 15, 20]

    var body: some View {
        ZStack {
            AnimatedSpectrumBackground(opacity: 0.32).ignoresSafeArea()
            content
        }
        .sheet(isPresented: $showMatchmaker) {
            MatchmakerView(mode: mode, rounds: rounds) { result in
                showMatchmaker = false
                switch result {
                case .success(let active): activeMatch = active
                case .failure(let err): error = err.localizedDescription
                case .cancelled: break
                }
            }
            .environmentObject(gameCenter)
        }
        .sheet(item: $activeMatch) { active in
            TurnGameView(active: active)
                .environmentObject(gameCenter)
                .environmentObject(store)
                .environmentObject(audio)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Play a Friend").font(.caption.weight(.bold)).tracking(2)
                        .foregroundStyle(.secondary)
                    Text("Versus & Co-op").font(.system(size: 30, weight: .heavy, design: .rounded))
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
            }

            section("MODE") {
                HStack(spacing: 12) {
                    modeCard(.competitive, "Versus", "flag.checkered", .pink,
                             "Same puzzles —\nhigh score wins")
                    modeCard(.coop, "Co-op", "person.2.fill", .green,
                             "Build one\nshared streak")
                }
            }

            section("ROUNDS") {
                HStack(spacing: 10) {
                    ForEach(roundOptions, id: \.self) { roundChip($0) }
                }
            }

            Spacer()

            if !gameCenter.isAuthenticated {
                Label("Sign into Game Center to play online.", systemImage: "person.crop.circle.badge.exclamationmark")
                    .font(.footnote).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity)
            }

            Button {
                audio.playMenuTap()
                if gameCenter.isAuthenticated { showMatchmaker = true }
                else { gameCenter.authenticate() }
            } label: {
                Label(gameCenter.isAuthenticated ? "Find Match" : "Sign In to Play",
                      systemImage: "person.2.fill")
                    .font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 16)
                    .foregroundStyle(.white)
            }
            .glassEffect(.regular.tint(.accentColor).interactive(), in: .rect(cornerRadius: 18))
            .buttonStyle(.plain)
        }
        .padding(24)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ body: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.caption.weight(.bold)).tracking(2).foregroundStyle(.secondary)
            body()
        }
    }

    private func modeCard(_ m: MatchMode, _ title: String, _ icon: String, _ tint: Color, _ blurb: String) -> some View {
        let selected = mode == m
        return Button {
            audio.playMenuTap()
            withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { mode = m }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: icon).font(.title).foregroundStyle(tint)
                Text(title).font(.headline.weight(.heavy))
                Text(blurb).font(.caption2).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 18)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(tint.opacity(selected ? 0.18 : 0.06)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(tint.opacity(selected ? 1 : 0.2), lineWidth: selected ? 2.5 : 1))
        }
        .buttonStyle(.plain)
        .scaleEffect(selected ? 1 : 0.97)
    }

    private func roundChip(_ n: Int) -> some View {
        let selected = rounds == n
        return Button {
            audio.playMenuTap()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { rounds = n }
        } label: {
            Text("\(n)").font(.headline.weight(.bold)).monospacedDigit()
                .frame(maxWidth: .infinity).padding(.vertical, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(selected ? 0.22 : 0.06)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor.opacity(selected ? 1 : 0.2), lineWidth: selected ? 2 : 1))
                .foregroundStyle(selected ? Color.accentColor : .primary)
        }
        .buttonStyle(.plain)
    }
}

/// Wraps a non-Sendable GameKit object so it can be carried across a single
/// main-actor `Task` hop. Safe here because every access stays on the main actor.
struct UncheckedBox<T>: @unchecked Sendable {
    let value: T
    init(_ value: T) { self.value = value }
}

/// A resolved match ready to play a turn on.
struct ActiveMatch: Identifiable {
    let id: String
    let gkMatch: GKTurnBasedMatch
    var state: MatchState
}

/// Bridges GKTurnBasedMatchmakerViewController into SwiftUI.
struct MatchmakerView: UIViewControllerRepresentable {
    enum Outcome { case success(ActiveMatch), failure(Error), cancelled }
    let mode: MatchMode
    let rounds: Int
    let completion: (Outcome) -> Void
    @EnvironmentObject private var gameCenter: GameCenterManager

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> GKTurnBasedMatchmakerViewController {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.defaultNumberOfPlayers = 2
        let vc = GKTurnBasedMatchmakerViewController(matchRequest: request)
        vc.turnBasedMatchmakerDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: GKTurnBasedMatchmakerViewController, context: Context) {}

    final class Coordinator: NSObject, GKTurnBasedMatchmakerViewControllerDelegate, @unchecked Sendable {
        let parent: MatchmakerView
        init(_ parent: MatchmakerView) { self.parent = parent }

        // These delegate callbacks are nonisolated; hop to the main actor to
        // touch main-isolated state, boxing the non-Sendable GameKit objects
        // for the single hop (they're only ever used on the main actor).
        func turnBasedMatchmakerViewControllerWasCancelled(_ vc: GKTurnBasedMatchmakerViewController) {
            let vcBox = UncheckedBox(vc)
            Task { @MainActor in
                vcBox.value.dismiss(animated: true)
                parent.completion(.cancelled)
            }
        }
        func turnBasedMatchmakerViewController(_ vc: GKTurnBasedMatchmakerViewController, didFailWithError error: Error) {
            let vcBox = UncheckedBox(vc)
            Task { @MainActor in
                vcBox.value.dismiss(animated: true)
                parent.completion(.failure(error))
            }
        }
        func turnBasedMatchmakerViewController(_ vc: GKTurnBasedMatchmakerViewController, didFind match: GKTurnBasedMatch) {
            let vcBox = UncheckedBox(vc)
            let box = UncheckedBox(match)
            Task { @MainActor in
                vcBox.value.dismiss(animated: true)
                do {
                    let state = try await parent.gameCenter.resolveMatch(
                        box.value, mode: parent.mode, totalRounds: parent.rounds)
                    parent.completion(.success(ActiveMatch(id: box.value.matchID,
                                                           gkMatch: box.value, state: state)))
                } catch {
                    parent.completion(.failure(error))
                }
            }
        }
    }
}
