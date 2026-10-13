import XCTest
import SwiftUI
import Messages
import TriAddCore
@testable import Tri_Add

/// Deterministic `MatchState` builders shared by the iMessage / multiplayer
/// view and controller tests.
enum MatchFixtures {
    /// The local iMessage participant id used by the fixtures (a UUID string,
    /// like `MSConversation.localParticipantIdentifier`).
    static let localID = "11111111-1111-1111-1111-111111111111"

    static func match(mode: MatchMode = .competitive, rounds: Int = 5,
                      p1Rounds: Int = 0, p2Rounds: Int = 0,
                      p1Score: Int = 0, p2Score: Int = 0,
                      p1Correct: Int? = nil, p2Correct: Int? = nil,
                      streak: Int = 0, broken: Bool = false,
                      p1Name: String = "You", p2Name: String = "Alex",
                      currentTurn: PlayerSlot = .one,
                      originator: String? = MatchFixtures.localID,
                      invite: Bool = false, declined: Bool = false) -> MatchState {
        var s = MatchState(
            mode: mode, seed: 0xC0FFEE, totalRounds: rounds,
            p1: PlayerProgress(slot: .one, displayName: p1Name, roundsCompleted: p1Rounds,
                               correctCount: p1Correct ?? p1Rounds, score: p1Score),
            p2: PlayerProgress(slot: .two, displayName: p2Name, roundsCompleted: p2Rounds,
                               correctCount: p2Correct ?? p2Rounds, score: p2Score),
            iMessageOriginatorId: originator, rematchInvite: invite, rematchDeclined: declined)
        s.currentTurn = currentTurn
        s.sharedStreak = streak
        s.sharedStreakBroken = broken
        s.outcome = MatchEngine.resolvedOutcome(s)
        return s
    }

    /// A finished versus match; `p1Score` vs `p2Score` decides the winner.
    static func finishedVersus(p1Score: Int, p2Score: Int, rounds: Int = 3,
                               p1Correct: Int = 3, p2Correct: Int = 3,
                               p1Name: String = "You", p2Name: String = "Alex") -> MatchState {
        match(rounds: rounds, p1Rounds: rounds, p2Rounds: rounds, p1Score: p1Score, p2Score: p2Score,
              p1Correct: p1Correct, p2Correct: p2Correct, p1Name: p1Name, p2Name: p2Name)
    }

    static var finishedCoopWin: MatchState {
        match(mode: .coop, rounds: 4, p1Rounds: 2, p2Rounds: 2, streak: 4)
    }
    static var finishedCoopLoss: MatchState {
        match(mode: .coop, rounds: 6, p1Rounds: 2, p2Rounds: 1, streak: 2, broken: true)
    }
}

/// A SwiftUI view mounted in a real (off-screen-sized) window so `body`, the
/// layout pass and `onAppear` genuinely execute.
@MainActor
final class HostedView {
    let controller: UIViewController
    private var window: UIWindow?

    init(_ controller: UIViewController, size: CGSize) {
        self.controller = controller
        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
            let w = UIWindow(windowScene: scene)
            w.frame = CGRect(origin: .zero, size: size)
            w.rootViewController = controller
            w.isHidden = false
            window = w
        }
        controller.view.frame = CGRect(origin: .zero, size: size)
        pump()
    }

    /// Lay out and drain pending main-queue work without waiting on the clock.
    func pump() {
        for _ in 0..<3 {
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            RunLoop.main.run(mode: .default, before: Date())
        }
    }

    /// The size the SwiftUI content wants inside `size` (non-zero ⇒ it rendered).
    func fittingSize(in size: CGSize = CGSize(width: 390, height: 844)) -> CGSize {
        controller.view.sizeThatFits(size)
    }

    func tearDown() {
        window?.isHidden = true
        window?.rootViewController = nil
        window = nil
    }
}

extension XCTestCase {
    @MainActor
    @discardableResult
    func host<V: View>(_ view: V, size: CGSize = CGSize(width: 390, height: 844)) -> HostedView {
        let hosted = HostedView(UIHostingController(rootView: view), size: size)
        addTeardownBlock { @MainActor in hosted.tearDown() }
        return hosted
    }
}

/// An `MSConversation` stand-in: fixed local id / selected bubble, records
/// every message inserted into the chat.
final class FakeConversation: MSConversation {
    let localID: UUID
    var selected: MSMessage?
    private(set) var inserted: [MSMessage] = []

    init(localID: UUID = UUID(uuidString: MatchFixtures.localID)!, selected: MSMessage? = nil) {
        self.localID = localID
        self.selected = selected
        super.init()
    }

    override var localParticipantIdentifier: UUID { localID }
    override var selectedMessage: MSMessage? { selected }

    override func insert(_ message: MSMessage, completionHandler: ((Error?) -> Void)?) {
        inserted.append(message)
        completionHandler?(nil)
    }

    /// A conversation whose selected bubble carries `state`.
    static func with(bubble state: MatchState?, localID: UUID = UUID(uuidString: MatchFixtures.localID)!) -> FakeConversation {
        let conv = FakeConversation(localID: localID)
        if let state { conv.selected = bubble(for: state) }
        return conv
    }

    static func bubble(for state: MatchState) -> MSMessage {
        var comps = URLComponents()
        comps.queryItems = [URLQueryItem(name: "s", value: MatchPayloadCodec.encode(state))]
        let m = MSMessage()
        m.url = comps.url
        return m
    }
}
