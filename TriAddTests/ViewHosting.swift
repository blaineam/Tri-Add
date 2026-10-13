import XCTest
import SwiftUI
import UIKit
import MillerKit
import TriAddCore
@testable import Tri_Add

/// Shared plumbing for the hosted-view tests: isolated environment objects and a
/// UIWindow host that runs the SwiftUI body, `onAppear`s and tasks for real.
@MainActor
enum ViewHost {
    /// One engine for the whole test process — each `AudioManager` builds an
    /// `AVAudioEngine`, which is far too heavy to create per test.
    static let audio = AudioManager()
    static let gameCenter = GameCenterManager()

    static func store(_ defaults: UserDefaults, standard: UserDefaults) -> GameStore {
        GameStore(defaults: defaults, standard: standard)
    }

    static func rating(_ defaults: UserDefaults) -> RatingManager {
        RatingManager(gates: .game, defaults: defaults)
    }

    /// Hosts `view` in a key window, lays it out and pumps the main run loop
    /// until `settle` returns true (or `limit` seconds pass).
    @discardableResult
    static func host<V: View>(_ view: V, size: CGSize = CGSize(width: 390, height: 844),
                              dark: Bool = false, limit: TimeInterval = 0.25,
                              settle: () -> Bool = { false }) -> Hosted {
        let vc = UIHostingController(rootView: AnyView(view))
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            fatalError("the hosted test bundle needs the app's window scene")
        }
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.overrideUserInterfaceStyle = dark ? .dark : .light
        window.rootViewController = vc
        window.makeKeyAndVisible()
        vc.view.setNeedsLayout()
        vc.view.layoutIfNeeded()
        pump(limit: limit, until: settle)
        return Hosted(window: window, controller: vc)
    }

    /// Runs the main run loop in short slices until `until` is true or the
    /// time limit passes — drives `onAppear`/`task` work without `sleep`.
    static func pump(limit: TimeInterval, until: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: limit)
        repeat {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
            if until() { return }
        } while Date() < deadline
    }

    struct Hosted {
        let window: UIWindow
        let controller: UIHostingController<AnyView>
        /// The size SwiftUI wants for the content — non-zero proves the body
        /// evaluated and produced real layout.
        var fitting: CGSize {
            controller.sizeThatFits(in: window.bounds.size)
        }
        func tearDown() { window.isHidden = true; window.rootViewController = nil }
    }
}

extension XCTestCase {
    @MainActor
    func assertRenders<V: View>(_ view: V, size: CGSize = CGSize(width: 390, height: 844),
                                dark: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        let h = ViewHost.host(view, size: size, dark: dark)
        XCTAssertGreaterThan(h.fitting.width, 0, file: file, line: line)
        XCTAssertGreaterThan(h.fitting.height, 0, file: file, line: line)
        h.tearDown()
    }
}

/// Records what `GameStore` reports out to Game Center.
@MainActor
final class SpyReporter: GameCenterReporting {
    var achievements: [String] = []
    var scores: [(Int, String)] = []
    func report(achievements ids: [String]) { achievements += ids }
    func report(score: Int, leaderboard: String) { scores.append((score, leaderboard)) }
}
