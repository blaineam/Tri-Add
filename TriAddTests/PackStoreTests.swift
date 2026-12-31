import XCTest
import CryptoKit
import MillerSuite
@testable import Tri_Add

private struct FakeSource: PackStoreSource {
    var original: String?
    var purchased: Set<String> = []
    var buyResult = true
    var prices: [PackListing] = []
    func originalAppVersion() async -> String? { original }
    func purchasedProductIDs() async -> Set<String> { purchased }
    func listings() async -> [PackListing] { prices }
    func purchase(productID: String) async throws -> Bool { buyResult }
    func sync() async {}
}

private struct ActiveBundle: PackEntitlementSource { var isActive: Bool { true } }

@MainActor
final class PackStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() async throws {
        suite = "PackStoreTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func make(_ source: FakeSource, vault: PackClaimVault = PackClaimVault(stores: [MemoryClaimStore()])) -> PackStore {
        PackStore(source: source, defaults: defaults, vault: vault)
    }

    func testFreshInstallEverythingLocked() async {
        let store = make(FakeSource(original: "99"))
        await store.refresh()
        for pack in GamePack.allCases { XCTAssertFalse(store.isUnlocked(pack)) }
        XCTAssertNil(store.effectiveLook)
        XCTAssertTrue(store.canClaimFreePick)
    }

    func testPurchaseUnlocksThatPackAndCachesForOffline() async {
        let store = make(FakeSource(original: "99"))
        await store.buy(.neon)
        XCTAssertTrue(store.isUnlocked(.neon))
        XCTAssertFalse(store.isUnlocked(.retro))
        // A new store with no network answer still starts unlocked from the cache.
        XCTAssertTrue(make(FakeSource()).isUnlocked(.neon))
    }

    /// Who is never offered the plans: the game bought while it had a price, or any pack.
    func testBuyersAreNeverOfferedThePlans() async {
        let fresh = make(FakeSource(original: "9999"))
        await fresh.refresh()
        XCTAssertFalse(fresh.hasPaid)
        let earlier = make(FakeSource(original: "1"))
        await earlier.refresh()
        XCTAssertTrue(earlier.hasPaid)
        let owner = make(FakeSource(original: "9999", purchased: [GamePack.neon.productID]))
        await owner.refresh()
        XCTAssertTrue(owner.hasPaid)
    }

    func testFailedBuyStaysLocked() async {
        let store = make(FakeSource(original: "99", buyResult: false))
        await store.buy(.painter)
        XCTAssertFalse(store.isUnlocked(.painter))
    }

    func testVerifiedEntitlementsUnlockAndIgnoreOtherProducts() async {
        let store = make(FakeSource(original: "99", purchased: [GamePack.earth.productID, "com.cenode.Tri_Add.suite.playerwon.yearly"]))
        await store.refresh()
        XCTAssertTrue(store.isUnlocked(.earth))
        XCTAssertEqual(store.purchased, [.earth])
    }

    func testRefundRelocks() async {
        let bought = make(FakeSource(original: "99", purchased: [GamePack.neon.productID]))
        await bought.refresh()
        XCTAssertTrue(bought.isUnlocked(.neon))
        let refunded = make(FakeSource(original: "99"))
        await refunded.refresh()
        XCTAssertFalse(refunded.isUnlocked(.neon))
    }

    func testRestoreWithNothingShowsMessage() async {
        let store = make(FakeSource(original: "99"))
        await store.restore()
        XCTAssertNotNil(store.message)
    }

    func testFreePickIsOnceAndSurvivesReinstall() {
        let shared = MemoryClaimStore()
        let store = make(FakeSource(), vault: PackClaimVault(stores: [shared]))
        XCTAssertTrue(store.claimFreePick(.pastel))
        XCTAssertTrue(store.isUnlocked(.pastel))
        XCTAssertFalse(store.isUnlocked(.neon))
        XCTAssertFalse(store.canClaimFreePick)
        XCTAssertFalse(store.claimFreePick(.neon), "the pick cannot be changed")
        XCTAssertFalse(store.isUnlocked(.neon))
        // Reinstall: fresh defaults, same keychain/iCloud claim.
        let again = PackStore(source: FakeSource(), defaults: UserDefaults(suiteName: "x-\(UUID())")!,
                              vault: PackClaimVault(stores: [shared]))
        XCTAssertTrue(again.isUnlocked(.pastel))
        XCTAssertFalse(again.canClaimFreePick)
    }

    func testPlayerWonUnlocksAllWhileActiveThenKeepsOnlyOwned() async {
        let store = make(FakeSource(original: "99", purchased: [GamePack.neon.productID]))
        await store.refresh()
        store.bundles = [NoBundleEntitlement(), ActiveBundle()]
        for pack in GamePack.allCases { XCTAssertTrue(store.isUnlocked(pack)) }
        store.bundles = [NoBundleEntitlement()]
        XCTAssertTrue(store.isUnlocked(.neon), "bought packs stay after the subscription ends")
        XCTAssertFalse(store.isUnlocked(.painter))
    }

    func testLookChoiceIsKeptButOnlyShownWhileUnlocked() async {
        let store = make(FakeSource(original: "99", purchased: [GamePack.retro.productID]))
        await store.refresh()
        store.selectLook(.retro)
        XCTAssertEqual(store.effectiveLook, .retro)
        store.selectLook(.neon)            // locked: ignored
        XCTAssertEqual(store.savedLook, .retro)
        store.selectLook(.painter)         // a challenge is not a look
        XCTAssertEqual(store.savedLook, .retro)
        // Refunded: shows classic but the saved choice is preserved.
        let refunded = make(FakeSource(original: "99"))
        await refunded.refresh()
        XCTAssertEqual(refunded.savedLook, .retro)
        XCTAssertNil(refunded.effectiveLook)
        store.selectLook(nil)
        XCTAssertNil(store.effectiveLook)
    }

    func testExistingBuyerFlagFollowsFirstInstallBuild() async {
        let store = make(FakeSource(original: "0"))
        await store.refresh()
        // Build 0 predates the free release, so it reads as a paying customer, but
        // nothing live is gated and every pack is new: no pack unlocks for free.
        XCTAssertTrue(store.isExistingBuyer)
        for pack in GamePack.allCases { XCTAssertFalse(store.isUnlocked(pack)) }
        let newer = make(FakeSource(original: "20"))
        await newer.refresh()
        XCTAssertFalse(newer.isExistingBuyer)
    }

    func testPricesLoadFromListings() async {
        let store = make(FakeSource(prices: [PackListing(productID: GamePack.earth.productID, displayPrice: "$1.99"),
                                              PackListing(productID: "junk", displayPrice: "$9")]))
        await store.refresh()
        XCTAssertEqual(store.prices, [.earth: "$1.99"])
    }
}

// MARK: - Player Won

private struct StubTrust: SuiteTrust {
    let key: P256.Signing.PublicKey
    func leafKey(chain: [Data], at date: Date) throws -> P256.Signing.PublicKey { key }
}

@MainActor
final class PlayerWonTests: XCTestCase {
    private let key = P256.Signing.PrivateKey()

    private func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    private func jws(product: String, bundle: String = PlayerWonConfig.bundleID, expires: Date,
                     environment: SuiteEnvironment = .production) -> String {
        let header = try! JSONSerialization.data(withJSONObject: ["alg": "ES256", "x5c": ["AAAA", "BBBB"]])
        let body = try! JSONSerialization.data(withJSONObject: [
            "bundleId": bundle, "productId": product, "originalTransactionId": "1000",
            "expiresDate": expires.timeIntervalSince1970 * 1000, "environment": environment.rawValue] as [String: Any])
        let input = b64url(header) + "." + b64url(body)
        let sig = try! key.signature(for: Data(input.utf8))
        return input + "." + b64url(sig.rawRepresentation)
    }

    private struct Own: SuiteOwnSource {
        var pairs: [SuiteJWSPair]
        func currentTransactions() async -> [SuiteJWSPair] { pairs }
    }

    private func makeSuite(_ tx: [String], accepting: Set<SuiteEnvironment> = [.production]) -> SuiteAccess {
        let verifier = SuiteVerifier(trust: StubTrust(key: key.publicKey),
                                     allowedBundleIDs: PlayerWonConfig.catalog.sellingBundleIDs,
                                     acceptedEnvironments: accepting)
        return SuiteAccess(verifier: verifier, stores: [InMemoryEntitlementStore()],
                           own: Own(pairs: tx.map { SuiteJWSPair(transaction: $0, renewal: nil) }), catalog: PlayerWonConfig.catalog)
    }

    private func defaults() -> UserDefaults { UserDefaults(suiteName: "pw-\(UUID().uuidString)")! }

    func testConfigSellsPlayerWonAndUltimateOnly() {
        let ids = PlayerWonConfig.productIDs
        XCTAssertEqual(Set(ids), [
            "com.cenode.Tri_Add.suite.playerwon.monthly", "com.cenode.Tri_Add.suite.playerwon.yearly",
            "com.cenode.Tri_Add.suite.ultimate.monthly", "com.cenode.Tri_Add.suite.ultimate.yearly",
            "com.cenode.Tri_Add.suite.ultimate.lifetime"])
        XCTAssertEqual(PlayerWonConfig.sellableTiers, [.playerWon, .ultimate])
        XCTAssertEqual(PlayerWonConfig.catalog.family(of: PlayerWonConfig.bundleID), .game)
        // A release build from TestFlight or App Review buys in the sandbox and must unlock.
        XCTAssertEqual(SuiteEnvironment.accepted(isDebug: false, receiptFileName: "sandboxReceipt"), [.production, .sandbox])
        XCTAssertEqual(SuiteEnvironment.accepted(isDebug: false, receiptFileName: "receipt"), [.production])
        // A Mac's TestFlight receipt has another name; the verified install covers it.
        XCTAssertEqual(SuiteEnvironment.accepted(isDebug: false, receiptFileName: "receipt", install: .sandbox), [.production, .sandbox])
        let verifier = SuiteVerifier.forThisBuild(trust: StubTrust(key: key.publicKey), allowedBundleIDs: [PlayerWonConfig.bundleID])
        XCTAssertEqual(verifier.acceptedEnvironments, SuiteEnvironment.forThisBuild)
    }

    /// TestFlight and App Review buy in the sandbox. A release build installed that way unlocks; an App Store install does not.
    func testSandboxPurchaseUnlocksOnTestFlightAndReviewInstallsOnly() async {
        let tx = jws(product: "com.cenode.Tri_Add.suite.playerwon.monthly", expires: Date().addingTimeInterval(86_400),
                     environment: .sandbox)
        let cases: [(receipt: String, install: SuiteEnvironment?, unlocks: Bool)] = [
            ("sandboxReceipt", nil, true),      // iPhone or iPad from TestFlight or App Review
            ("receipt", .sandbox, true),        // a Mac, where only the verified install says so
            ("receipt", .production, false),    // bought from the App Store
        ]
        for c in cases {
            let accepted = SuiteEnvironment.accepted(isDebug: false, receiptFileName: c.receipt, install: c.install)
            let flag = PlayerWonFlag(defaults: defaults())
            await PlayerWon(flag: flag, suite: makeSuite([tx], accepting: accepted)).refresh()
            XCTAssertEqual(flag.isActive, c.unlocks, "\(c.receipt), install \(String(describing: c.install))")
        }
    }

    func testBundledAppleRootCertificateIsPresent() {
        XCTAssertNotNil(Bundle.main.url(forResource: PlayerWonConfig.rootCertificateName, withExtension: "cer"))
        XCTAssertNotNil(PlayerWonConfig.makeSuiteAccess())
        // Goes with the iCloud entitlement, or MillerSuite leaves iCloud off.
        XCTAssertEqual(Bundle.main.object(forInfoDictionaryKey: SuiteSharing.cloudInfoKey) as? Bool, true)
        // Without the identifier nothing is shared with the other apps.
        XCTAssertEqual(SuiteSharing.cloudContainer, "iCloud.com.blainemiller.suite")
    }

    func testActiveSubscriptionUnlocksEveryPackThroughTheSeam() async {
        let tx = jws(product: "com.cenode.Tri_Add.suite.playerwon.yearly", expires: Date().addingTimeInterval(86_400 * 30))
        let flag = PlayerWonFlag(defaults: defaults())
        let pw = PlayerWon(flag: flag, suite: makeSuite([tx]))
        XCTAssertFalse(flag.isActive)
        await pw.refresh()
        XCTAssertTrue(pw.isActive)
        XCTAssertTrue(flag.isActive)
        let store = PackStore(source: FakeSourceLite(), defaults: defaults(), vault: PackClaimVault(stores: [MemoryClaimStore()]))
        store.bundles = [flag]
        for pack in GamePack.allCases { XCTAssertTrue(store.isUnlocked(pack)) }
    }

    func testUltimateAlsoCoversButSuiteTierDoesNot() async {
        let future = Date().addingTimeInterval(86_400 * 30)
        let ultimate = PlayerWon(flag: PlayerWonFlag(defaults: defaults()),
                                 suite: makeSuite([jws(product: "com.cenode.Tri_Add.suite.ultimate.monthly", expires: future)]))
        await ultimate.refresh()
        XCTAssertTrue(ultimate.isActive)
        // A utility-family Suite subscription bought in another app does not cover a game.
        let suiteOnly = PlayerWon(flag: PlayerWonFlag(defaults: defaults()),
                                  suite: makeSuite([jws(product: "com.blainemiller.Deepsi.suite.suite.yearly",
                                                        bundle: "com.blainemiller.Deepsi", expires: future)]))
        await suiteOnly.refresh()
        XCTAssertFalse(suiteOnly.isActive)
    }

    func testLapsedOrAbsentSubscriptionLocksAgain() async {
        let d = defaults()
        let flag = PlayerWonFlag(defaults: d)
        flag.set(true)
        XCTAssertTrue(PlayerWonFlag(defaults: d).isActive, "the last answer is cached for offline launches")
        let expired = jws(product: "com.cenode.Tri_Add.suite.playerwon.yearly", expires: Date().addingTimeInterval(-86_400 * 60))
        let pw = PlayerWon(flag: flag, suite: makeSuite([expired]))
        await pw.refresh()
        XCTAssertFalse(pw.isActive)
        XCTAssertFalse(PlayerWonFlag(defaults: d).isActive)
        // No suite at all (certificate missing): inactive, nothing crashes.
        let none = PlayerWon(flag: PlayerWonFlag(defaults: defaults()), suite: nil)
        await none.refresh()
        XCTAssertFalse(none.isActive)
    }

    func testPeriodLabelsAreDistinct() {
        XCTAssertNotEqual(SuitePeriod.monthly.perLabel, SuitePeriod.yearly.perLabel)
    }

    func testSupportNoteMatchesTheSuiteWording() {
        XCTAssertEqual(PackCopy.supportNote, SuiteCopy.supportNote)
    }
}

private struct FakeSourceLite: PackStoreSource {
    func originalAppVersion() async -> String? { nil }
    func purchasedProductIDs() async -> Set<String> { [] }
    func listings() async -> [PackListing] { [] }
    func purchase(productID: String) async throws -> Bool { false }
    func sync() async {}
}
