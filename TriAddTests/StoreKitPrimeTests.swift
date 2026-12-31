import XCTest
import StoreKit
import StoreKitTest
@testable import Tri_Add

/// Run on its own, before the other unit suites (`storekit-prime` in
/// soren.config.mjs). On a simulator that has never run a StoreKit test, the first
/// test process gets its products but `Product.purchase()` never returns; the next
/// process buys normally. This one opens the local store and buys nothing.
final class StoreKitPrimeTests: XCTestCase {
    func testLocalStoreLists() async throws {
        let config = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TriAdd.storekit")
        let session = try SKTestSession(contentsOf: config)
        session.disableDialogs = true
        let products = try await Product.products(for: GamePack.allCases.map(\.productID))
        XCTAssertEqual(products.count, GamePack.allCases.count, "every pack must be on sale")
    }
}
