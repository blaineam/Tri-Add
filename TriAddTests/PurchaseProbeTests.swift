import XCTest
import StoreKit
import StoreKitTest
import UIKit
@testable import Tri_Add

@MainActor
final class PurchaseProbeTests: XCTestCase {
    private var session: SKTestSession!
    override func setUp() async throws {
        let config = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("TriAdd.storekit")
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState(); session.clearTransactions(); session.disableDialogs = true
    }
    override func tearDown() async throws { session.clearTransactions() }

    private func look(_ name: String) {
        for s in UIApplication.shared.connectedScenes {
            let w = (s as? UIWindowScene)?.windows ?? []
            let tops = w.map { win -> String in
                guard let r = win.rootViewController else { return "none" }
                return String(describing: type(of: r.presentedViewController ?? r))
            }
            print("PROBE \(name) scene \(s.activationState.rawValue) windows \(w.count) top \(tops)")
        }
        print("PROBE \(name) app state \(UIApplication.shared.applicationState.rawValue)")
    }
    private func timed(_ name: String, _ work: @escaping @MainActor () async -> String) async {
        look(name)
        let start = Date()
        let done = expectation(description: name)
        let task = Task { @MainActor in
            let r = await work()
            print("PROBE \(name) answered \(r) in \(Date().timeIntervalSince(start)) s")
            done.fulfill()
        }
        if await XCTWaiter.fulfillment(of: [done], timeout: 25) != .completed {
            task.cancel(); look(name + " stuck")
            print("PROBE \(name) STUCK, transactions \(session.allTransactions().count)")
        }
    }
    private func product() async -> Product? { try? await Product.products(for: [GamePack.neon.productID]).first }
    private func buy(in scene: UIScene?) async -> String {
        guard let p = await product() else { return "no product" }
        do {
            if let scene { _ = try await p.purchase(confirmIn: scene) } else { _ = try await p.purchase() }
            return "result, transactions \(session.allTransactions().count)"
        } catch { return "\(error)" }
    }

    func test1Purchase() async { await timed("purchase") { await self.buy(in: nil) } }
    func test2ConfirmIn() async { await timed("confirmIn") { await self.buy(in: UIApplication.shared.connectedScenes.first) } }
    func test3SessionBuys() async {
        await timed("session") {
            do { return "\(try await self.session.buyProduct(identifier: GamePack.neon.productID).productID)" } catch { return "\(error)" }
        }
    }
    func test4DialogsOn() async { session.disableDialogs = false; await timed("dialogs on") { await self.buy(in: nil) } }
}
