import XCTest
@testable import Tri_Add

final class PackClaimTests: XCTestCase {
    private func at(_ s: TimeInterval) -> Date { Date(timeIntervalSince1970: s) }

    func testFirstClaimWinsAndIsFinal() {
        let a = MemoryClaimStore(), b = MemoryClaimStore()
        let vault = PackClaimVault(stores: [a, b])
        XCTAssertNil(vault.current())
        let first = vault.claim(slug: "neon", now: at(100))
        XCTAssertEqual(first.slug, "neon")
        // A second attempt (any pack, any time) returns the original and changes nothing.
        let second = vault.claim(slug: "retro", now: at(200))
        XCTAssertEqual(second, first)
        XCTAssertEqual(a.load(), first)
        XCTAssertEqual(b.load(), first)
    }

    func testEarliestClaimWinsAcrossStoresAndRepairsTheOther() {
        let early = PackClaim(slug: "earth", claimedAt: at(10))
        let late = PackClaim(slug: "retro", claimedAt: at(99))
        let keychain = MemoryClaimStore(early), cloud = MemoryClaimStore(late)
        let vault = PackClaimVault(stores: [keychain, cloud])
        XCTAssertEqual(vault.current(), early)
        XCTAssertEqual(cloud.load(), early, "the later claim is overwritten so devices converge")
        XCTAssertEqual(keychain.load(), early)
    }

    func testEmptyStoreIsFilledFromTheOneThatHasAClaim() {
        let have = PackClaim(slug: "pastel", claimedAt: at(5))
        let a = MemoryClaimStore(have), b = MemoryClaimStore()
        XCTAssertEqual(PackClaimVault(stores: [a, b]).current(), have)
        XCTAssertEqual(b.load(), have, "a reinstall restores the claim into the empty store")
    }

    func testTieBreaksBySlugSoDevicesAgree() {
        let x = PackClaim(slug: "neon", claimedAt: at(1)), y = PackClaim(slug: "earth", claimedAt: at(1))
        XCTAssertEqual(PackClaimVault.merged([x, y])?.slug, "earth")
        XCTAssertEqual(PackClaimVault.merged([y, x])?.slug, "earth")
        XCTAssertNil(PackClaimVault.merged([]))
    }

    func testClaimRoundTripsThroughJSON() throws {
        let claim = PackClaim(slug: "gauntlet", claimedAt: at(1_800_000_000))
        XCTAssertEqual(try JSONDecoder().decode(PackClaim.self, from: JSONEncoder().encode(claim)), claim)
    }
}
