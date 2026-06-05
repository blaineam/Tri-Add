import UIKit
import SwiftUI
import Messages
import TriAddCore

/// iMessage extension host. Starts a new Tri-Add match or continues an existing
/// one in-bubble, composing the updated `MatchState` into an MSMessage URL via
/// `MatchPayloadCodec`. Reuses `InMessageGameView` (which embeds the same
/// `MixBoardView`/`MatchEngine` as the app).
final class MessagesViewController: MSMessagesAppViewController {

    private var hosting: UIHostingController<AnyView>?

    override func willBecomeActive(with conversation: MSConversation) {
        super.willBecomeActive(with: conversation)
        present(for: conversation, style: presentationStyle)
    }

    override func didTransition(to presentationStyle: MSMessagesAppPresentationStyle) {
        super.didTransition(to: presentationStyle)
        if let conversation = activeConversation {
            present(for: conversation, style: presentationStyle)
        }
    }

    private func present(for conversation: MSConversation, style: MSMessagesAppPresentationStyle) {
        let localID = conversation.localParticipantIdentifier.uuidString
        let existing = decodeState(from: conversation.selectedMessage)

        let root: AnyView
        if let state = existing {
            root = AnyView(
                InMessageGameView(
                    initialState: state,
                    localParticipantID: localID,
                    isExpanded: style == .expanded,
                    onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                    onTurnTaken: { [weak self] newState in
                        self?.send(newState, in: conversation)
                    }
                )
            )
        } else {
            root = AnyView(
                NewMatchView(
                    isExpanded: style == .expanded,
                    onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                    onStart: { [weak self] mode, rounds in
                        self?.startMatch(mode: mode, rounds: rounds, localID: localID, in: conversation)
                    }
                )
            )
        }
        setRoot(root)
    }

    private func setRoot(_ view: AnyView) {
        hosting?.willMove(toParent: nil)
        hosting?.view.removeFromSuperview()
        hosting?.removeFromParent()
        let host = UIHostingController(rootView: view)
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view0(host)
        host.didMove(toParent: self)
        hosting = host
    }

    private func view0(_ host: UIHostingController<AnyView>) {
        self.view.addSubview(host.view)
        NSLayoutConstraint.activate([
            host.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.topAnchor.constraint(equalTo: view.topAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - State <-> MSMessage

    private func decodeState(from message: MSMessage?) -> MatchState? {
        guard let url = message?.url,
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let payload = comps.queryItems?.first(where: { $0.name == "s" })?.value
        else { return nil }
        return MatchPayloadCodec.decode(payload)
    }

    private func startMatch(mode: MatchMode, rounds: Int, localID: String, in conversation: MSConversation) {
        let seed = UInt64.random(in: .min ... .max)
        let me = PlayerProgress(slot: .one, displayName: "You")
        let them = PlayerProgress(slot: .two, displayName: "Friend")
        let state = MatchState(mode: mode, seed: seed, totalRounds: rounds,
                               p1: me, p2: them, iMessageOriginatorId: localID)
        // Drop straight into the originator's first turn.
        let root = AnyView(
            InMessageGameView(initialState: state, localParticipantID: localID, isExpanded: true,
                              onRequestExpand: { [weak self] in self?.requestPresentationStyle(.expanded) },
                              onTurnTaken: { [weak self] newState in self?.send(newState, in: conversation) })
        )
        requestPresentationStyle(.expanded)
        setRoot(root)
    }

    private func send(_ state: MatchState, in conversation: MSConversation) {
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(state))]

        let layout = MSMessageTemplateLayout()
        layout.caption = caption(for: state)
        layout.image = BubbleArtwork.render()

        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.url = comps.url
        message.layout = layout

        conversation.insert(message) { _ in }
        dismiss()
    }

    private func caption(for state: MatchState) -> String {
        if MatchEngine.isComplete(state) {
            switch state.outcome {
            case .coopSucceeded: return "We did it! Co-op streak \(state.sharedStreak) 🎨"
            case .coopFailed: return "Streak broke at \(state.sharedStreak) — rematch?"
            case .player1Won, .player2Won: return "Match over — see who won!"
            default: return "Tri-Add match complete"
            }
        }
        return state.mode == .coop ? "Your move — keep our streak going!" : "Beat my Tri-Add score!"
    }
}

/// A tiny new-match chooser shown when no match is attached to the bubble.
private struct NewMatchView: View {
    let isExpanded: Bool
    var onRequestExpand: () -> Void
    var onStart: (MatchMode, Int) -> Void
    @State private var mode: MatchMode = .competitive

    var body: some View {
        VStack(spacing: 14) {
            if !isExpanded {
                Button(action: onRequestExpand) {
                    VStack(spacing: 6) {
                        Image(systemName: "paintpalette.fill").font(.title)
                        Text("Start a Tri-Add match").font(.headline)
                    }.frame(maxWidth: .infinity).padding()
                }.buttonStyle(.plain)
            } else {
                Text("New Tri-Add Match").font(.title2.weight(.bold))
                Picker("Mode", selection: $mode) {
                    Text("Versus").tag(MatchMode.competitive)
                    Text("Co-op").tag(MatchMode.coop)
                }.pickerStyle(.segmented).padding(.horizontal)
                Button {
                    onStart(mode, 8)
                } label: {
                    Text("Take the First Turn").font(.headline)
                        .frame(maxWidth: .infinity).padding(.vertical, 14)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }.buttonStyle(.plain).padding(.horizontal)
            }
        }.padding()
    }
}

/// Renders a small RGB-circles thumbnail for the message bubble.
private enum BubbleArtwork {
    static func render() -> UIImage {
        let size = CGSize(width: 300, height: 200)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            UIColor.systemBackground.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            let colors: [(UIColor, CGPoint)] = [
                (.systemRed, CGPoint(x: 120, y: 90)),
                (.systemGreen, CGPoint(x: 180, y: 90)),
                (.systemBlue, CGPoint(x: 150, y: 130)),
            ]
            ctx.cgContext.setBlendMode(.screen)
            for (c, p) in colors {
                c.setFill()
                ctx.cgContext.fillEllipse(in: CGRect(x: p.x - 45, y: p.y - 45, width: 90, height: 90))
            }
        }
    }
}
