import XCTest
import TriAddCore
@testable import Tri_Add

final class PackAccessTests: XCTestCase {

    // MARK: Catalog

    func testSevenPacksInTwoKindsWithUniqueProductIDs() {
        XCTAssertEqual(GamePack.allCases.count, 7)
        XCTAssertEqual(GamePack.lookPacks.count, 4)
        XCTAssertEqual(GamePack.challengePacks.count, 3)
        let ids = GamePack.allCases.map(\.productID)
        XCTAssertEqual(Set(ids).count, ids.count)
        for pack in GamePack.allCases {
            XCTAssertEqual(GamePack.pack(forProductID: pack.productID), pack)
            // App Store Connect product ids: letters, digits, underscores, periods only.
            XCTAssertNil(pack.productID.rangeOfCharacter(from: CharacterSet(charactersIn: "-")), pack.productID)
            XCTAssertTrue(pack.productID.hasPrefix("com.cenode.Tri_Add.pack."))
            XCTAssertFalse(pack.displayName.isEmpty)
            XCTAssertFalse(pack.summary.isEmpty)
        }
        XCTAssertNil(GamePack.pack(forProductID: "com.cenode.Tri_Add.pack.nope"))
        XCTAssertNil(GamePack.pack(forProductID: "com.cenode.Tri_Add.suite.playerwon.yearly"))
    }

    func testEveryChallengePackMapsToAChallengeAndLooksToNone() {
        for pack in GamePack.challengePacks {
            XCTAssertEqual(pack.challenge?.id, pack.rawValue)
        }
        for pack in GamePack.lookPacks { XCTAssertNil(pack.challenge) }
        XCTAssertEqual(Set(GamePack.challengePacks.map(\.rawValue)), Set(ChallengeCatalog.all.map(\.id)))
    }

    func testLookPacksAreDistinctFromTheFreeClassicLook() {
        let classic = SpectrumPalette.classic
        for pack in GamePack.lookPacks {
            XCTAssertNotEqual(pack.palette, classic, "\(pack) must look different from the free backdrop")
            XCTAssertNotEqual(pack.musicStyle, .synthwave, "\(pack) must sound different from the free soundtrack")
        }
        let palettes = GamePack.lookPacks.map(\.palette)
        for (i, a) in palettes.enumerated() { for b in palettes[(i + 1)...] { XCTAssertNotEqual(a, b) } }
        // Challenge packs do not restyle anything.
        for pack in GamePack.challengePacks {
            XCTAssertEqual(pack.palette, classic)
            XCTAssertEqual(pack.musicStyle, .synthwave)
        }
    }

    // MARK: Existing buyers

    func testExistingBuyerIsAnEarlierFirstInstallBuild() {
        XCTAssertTrue(PackAccess.isExistingBuyer(originalAppVersion: "1", firstPaidBuild: 40))
        XCTAssertTrue(PackAccess.isExistingBuyer(originalAppVersion: "39", firstPaidBuild: 40))
        XCTAssertTrue(PackAccess.isExistingBuyer(originalAppVersion: " 7 ", firstPaidBuild: 40))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: "40", firstPaidBuild: 40))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: "41", firstPaidBuild: 40))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: nil, firstPaidBuild: 40))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: "", firstPaidBuild: 40))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: "1.0", firstPaidBuild: 40),
                       "an unparsable version must never be recognised")
    }

    func testReleaseThresholdIsHighestPaidBuildPlusOne() {
        XCTAssertEqual(PackAccess.firstPaidBuild, 20, "highest ASC build (19) + 1")
        XCTAssertTrue(PackAccess.isExistingBuyer(originalAppVersion: "19"))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: "20"))
        XCTAssertFalse(PackAccess.isExistingBuyer(originalAppVersion: nil))
    }


    // MARK: Unlock rules

    private func unlocked(_ pack: GamePack, purchased: Set<GamePack> = [], freePick: GamePack? = nil,
                          bundle: Bool = false, existing: Bool = false) -> Bool {
        PackAccess.isUnlocked(pack, purchased: purchased, freePick: freePick, bundleActive: bundle, existingBuyer: existing)
    }

    func testNothingIsUnlockedByDefault() {
        for pack in GamePack.allCases { XCTAssertFalse(unlocked(pack), "\(pack)") }
    }

    func testPurchaseUnlocksOnlyThatPack() {
        XCTAssertTrue(unlocked(.neon, purchased: [.neon]))
        XCTAssertFalse(unlocked(.pastel, purchased: [.neon]))
    }

    func testFreePickUnlocksOnlyThePickedPack() {
        XCTAssertTrue(unlocked(.painter, freePick: .painter))
        XCTAssertFalse(unlocked(.precision, freePick: .painter))
    }

    func testPlayerWonUnlocksEveryPackWhileActive() {
        for pack in GamePack.allCases {
            XCTAssertTrue(unlocked(pack, bundle: true))
            XCTAssertFalse(unlocked(pack, bundle: false))
        }
    }

    func testExistingBuyersPayForNewPacksLikeEveryoneElse() {
        // Owner rule: anything NEW costs money for everyone, payers included.
        for pack in GamePack.allCases {
            XCTAssertFalse(PackAccess.isIncludedForExistingBuyers(pack))
            XCTAssertFalse(unlocked(pack, existing: true), "\(pack)")
        }
    }

    func testEffectiveLookFallsBackWithoutOverwriting() {
        XCTAssertNil(PackAccess.effectiveLook(saved: nil) { _ in true })
        XCTAssertEqual(PackAccess.effectiveLook(saved: .neon) { _ in true }, .neon)
        XCTAssertNil(PackAccess.effectiveLook(saved: .neon) { _ in false }, "a lapsed pack shows the free look")
        XCTAssertNil(PackAccess.effectiveLook(saved: .painter) { _ in true }, "a challenge is never a look")
    }
}
