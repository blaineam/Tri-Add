import XCTest
import StoreKit
import StoreKitTest
@testable import Tri_Add

/// The real StoreKit path for every pack, against TriAdd.storekit: buy, unlock,
/// restore onto a fresh install, refund. The Suite plans are not here: their
/// receipts are checked against Apple's root, which a test store cannot sign for.
@MainActor
final class PackPurchaseStoreKitTests: XCTestCase {
    /// The app's own source, without `AppStore.sync()`, which asks for a sign-in.
    private struct TestStoreSource: PackStoreSource {
        let real = StoreKitPackSource()
        func originalAppVersion() async -> String? { "9999" }
        func purchasedProductIDs() async -> Set<String> { await real.purchasedProductIDs() }
        func listings() async -> [PackListing] { await real.listings() }
        func purchase(productID: String) async throws -> Bool { try await real.purchase(productID: productID) }
        func sync() async {}
    }

    private var session: SKTestSession!
    private var suites: [String] = []

    override func setUp() async throws {
        let config = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("TriAdd.storekit")
        session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
    }

    override func tearDown() async throws {
        session.clearTransactions()
        for suite in suites { UserDefaults.standard.removePersistentDomain(forName: suite) }
    }

    /// A store as a new install would have it: nothing cached.
    private func freshStore() -> PackStore {
        let suite = "PackPurchase-\(UUID().uuidString)"
        suites.append(suite)
        return PackStore(source: TestStoreSource(), defaults: UserDefaults(suiteName: suite)!,
                         vault: PackClaimVault(stores: [MemoryClaimStore()]))
    }

    private struct Stuck: Error { let step: String }

    /// StoreKit can leave a request unanswered. Name the step and fail in a minute
    /// instead of running into the suite's ten.
    private func step(_ name: String, _ work: @escaping @MainActor () async -> Void) async throws {
        print("StoreKit step: \(name) \(Date())")
        let done = expectation(description: name)
        let task = Task { @MainActor in await work(); done.fulfill() }
        let result = await XCTWaiter.fulfillment(of: [done], timeout: 60)
        if result != .completed { task.cancel(); XCTFail("StoreKit never answered: \(name)"); throw Stuck(step: name) }
    }

    func testEveryPackBuysUnlocksRestoresAndRefunds() async throws {
        let store = freshStore()
        try await step("first refresh") { await store.refresh() }
        XCTAssertEqual(store.prices.count, GamePack.allCases.count, "every pack must be on sale")
        var bought: Set<GamePack> = []
        for pack in GamePack.allCases {
            XCTAssertFalse(store.isUnlocked(pack), "\(pack) starts locked")
            try await step("buy \(pack.rawValue)") { await store.buy(pack) }
            bought.insert(pack)
            XCTAssertNil(store.message)
            XCTAssertEqual(Set(GamePack.allCases.filter(store.isUnlocked)), bought, "buying \(pack) unlocks only what was bought")
        }
        XCTAssertTrue(store.hasPaid)

        let reinstalled = freshStore()
        try await step("restore") { await reinstalled.restore() }
        XCTAssertEqual(reinstalled.purchased, Set(GamePack.allCases), "restore brings every pack back")

        let refunded = try XCTUnwrap(session.allTransactions().first { $0.productIdentifier == GamePack.neon.productID })
        try session.refundTransaction(identifier: refunded.identifier)
        for _ in 0..<50 where reinstalled.purchased.contains(.neon) {
            try await Task.sleep(for: .milliseconds(200))
            await reinstalled.refresh()
        }
        XCTAssertFalse(reinstalled.isUnlocked(.neon), "a refunded pack locks again")
        XCTAssertTrue(reinstalled.isUnlocked(.retro))
    }
}
