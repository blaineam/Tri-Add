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

        // Screenshot mode (set out-of-band by the capture script): render a
        // seeded scene so App Store iMessage screenshots show real in-bubble play.
        if let mode = UserDefaults.standard.string(forKey: "triaddIMessageScreenshotMode") {
            let matchMode: MatchMode = mode.contains("coop") ? .coop : .competitive
            // Mid-turn states so screenshots show live play (HUD + board), not a summary.
            let p1: PlayerProgress
            let p2: PlayerProgress
            if matchMode == .coop {
                p1 = PlayerProgress(slot: .one, displayName: "You", roundsCompleted: 2, correctCount: 2, score: 360)
                p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 1, correctCount: 1, score: 180)
            } else {
                p1 = PlayerProgress(slot: .one, displayName: "You", roundsCompleted: 3, correctCount: 3, score: 480)
                p2 = PlayerProgress(slot: .two, displayName: "Alex", roundsCompleted: 8, correctCount: 6, score: 610)
            }
            var state = MatchState(mode: matchMode, seed: 0xC0FFEE_1234, totalRounds: 8,
                                   p1: p1, p2: p2, iMessageOriginatorId: localID)
            state.sharedStreak = 7
            requestPresentationStyle(.expanded)
            setRoot(AnyView(
                InMessageGameView(initialState: state, localParticipantID: localID,
                                  isExpanded: true, onRequestExpand: {}, onTurnTaken: { _ in })
            ))
            return
        }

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
        let senderSlot: PlayerSlot =
            state.iMessageOriginatorId == conversation.localParticipantIdentifier.uuidString ? .one : .two

        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(state))]

        let layout = MSMessageTemplateLayout()
        layout.image = BubbleArtwork.render(for: state, senderSlot: senderSlot)
        layout.caption = caption(for: state, senderSlot: senderSlot)
        layout.subcaption = subcaption(for: state, senderSlot: senderSlot)
        layout.trailingCaption = state.mode == .coop ? "Co-op" : "Versus"

        let message = MSMessage(session: conversation.selectedMessage?.session ?? MSSession())
        message.url = comps.url
        message.layout = layout
        message.summaryText = caption(for: state, senderSlot: senderSlot)

        conversation.insert(message) { _ in }
        dismiss()
    }

    private func caption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        if MatchEngine.isComplete(state) {
            switch state.outcome {
            case .coopSucceeded: return "We did it! Co-op streak \(state.sharedStreak) 🎨"
            case .coopFailed: return "Streak broke at \(state.sharedStreak) — rematch?"
            case .player1Won: return senderSlot == .one ? "I win! 🏆 Rematch?" : "You win! 🏆"
            case .player2Won: return senderSlot == .two ? "I win! 🏆 Rematch?" : "You win! 🏆"
            case .tied: return "Dead tie — rematch? 🎨"
            default: return "Tri-Add match complete"
            }
        }
        if state.mode == .coop {
            return "Streak \(state.sharedStreak) — your move! 🎨"
        }
        return "Beat my \(state.progress(for: senderSlot).score)! 🎨"
    }

    private func subcaption(for state: MatchState, senderSlot: PlayerSlot) -> String {
        if state.mode == .coop {
            return "Together: \(state.p1.score + state.p2.score) pts"
        }
        let mine = state.progress(for: senderSlot).score
        let theirs = state.progress(for: senderSlot.opponent).score
        let played = state.progress(for: senderSlot.opponent).roundsCompleted > 0
        return played ? "Score to beat: \(mine)  (they had \(theirs))" : "Score to beat: \(mine)"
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

/// Renders a themed score-card thumbnail for the message bubble: Tri-Add
/// spectrum background, the brand RGB-merge mark, and the headline score to beat.
private enum BubbleArtwork {
    static func render(for state: MatchState, senderSlot: PlayerSlot) -> UIImage {
        let size = CGSize(width: 540, height: 360)
        let renderer = UIGraphicsImageRenderer(size: size)
        let coop = state.mode == .coop
        let complete = MatchEngine.isComplete(state)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            // Background gradient.
            let space = CGColorSpaceCreateDeviceRGB()
            let bg = CGGradient(colorsSpace: space,
                                colors: [UIColor(red: 0.07, green: 0.07, blue: 0.10, alpha: 1).cgColor,
                                         UIColor(red: 0.13, green: 0.10, blue: 0.20, alpha: 1).cgColor] as CFArray,
                                locations: [0, 1])!
            cg.drawLinearGradient(bg, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])

            // Brand RGB-merge mark (right side, away from the icon reserve).
            cg.setBlendMode(.screen)
            let mark: [(UIColor, CGPoint)] = [
                (UIColor(red: 1, green: 0.2, blue: 0.85, alpha: 1), CGPoint(x: 380, y: 120)),
                (UIColor(red: 1, green: 0.95, blue: 0.25, alpha: 1), CGPoint(x: 450, y: 120)),
                (UIColor(red: 0.2, green: 0.85, blue: 1, alpha: 1), CGPoint(x: 415, y: 178)),
            ]
            for (c, p) in mark {
                c.setFill(); cg.fillEllipse(in: CGRect(x: p.x - 52, y: p.y - 52, width: 104, height: 104))
            }
            cg.setBlendMode(.normal)

            func draw(_ s: String, _ x: CGFloat, _ y: CGFloat, size fs: CGFloat, weight: UIFont.Weight, color: UIColor) {
                let a: [NSAttributedString.Key: Any] = [
                    .font: UIFont.systemFont(ofSize: fs, weight: weight), .foregroundColor: color]
                (s as NSString).draw(at: CGPoint(x: x, y: y), withAttributes: a)
            }

            // Title (shifted right past the top-left app-icon reserve).
            draw("TRI-ADD", 120, 30, size: 30, weight: .heavy, color: .white)
            draw(coop ? "CO-OP" : "VERSUS", 122, 70, size: 18, weight: .bold,
                 color: coop ? UIColor(red: 0.3, green: 0.9, blue: 0.5, alpha: 1)
                             : UIColor(red: 1, green: 0.4, blue: 0.7, alpha: 1))

            // Headline.
            if complete {
                let txt: String
                switch state.outcome {
                case .coopSucceeded: txt = "STREAK \(state.sharedStreak)!"
                case .coopFailed: txt = "STREAK \(state.sharedStreak)"
                case .player1Won, .player2Won: txt = "MATCH OVER"
                default: txt = "TIE GAME"
                }
                draw(txt, 40, 250, size: 40, weight: .heavy, color: .white)
            } else if coop {
                draw("STREAK", 40, 230, size: 20, weight: .bold, color: .lightGray)
                draw("\(state.sharedStreak)", 40, 252, size: 60, weight: .heavy, color: .white)
            } else {
                draw("SCORE TO BEAT", 40, 228, size: 20, weight: .bold, color: .lightGray)
                draw("\(state.progress(for: senderSlot).score)", 40, 250, size: 64, weight: .heavy, color: .white)
            }
        }
    }
}
