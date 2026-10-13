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

    init(initialError: String? = nil) {
        _error = State(initialValue: initialError)
    }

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
            TurnGameView(active: active, onRematch: { newMatch in activeMatch = newMatch })
                .environmentObject(gameCenter)
                .environmentObject(store)
                .environmentObject(audio)
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                TriAddMark(size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Play a Friend").font(.caption.weight(.bold)).tracking(2)
                        .foregroundStyle(.secondary)
                    Text("Versus & Co-op").font(.system(size: 26, weight: .heavy, design: .rounded))
                }
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .accessibilityIdentifier("lobby.close")
            }

            MatchSetupView(
                mode: $mode, rounds: $rounds,
                ctaTitle: gameCenter.isAuthenticated ? String(localized: "Find Match") : String(localized: "Sign In to Play"),
                ctaIcon: "person.2.fill"
            ) {
                audio.playMenuTap()
                if gameCenter.isAuthenticated { showMatchmaker = true }
                else { gameCenter.authenticate() }
            }

            if !gameCenter.isAuthenticated {
                Label("Sign into Game Center to play online.", systemImage: "person.crop.circle.badge.exclamationmark")
                    .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("lobby.signedOutNote")
            }
            if let error {
                Text(error).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity)
                    .accessibilityIdentifier("lobby.error")
            }
            Spacer()
        }
        .padding(24)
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
