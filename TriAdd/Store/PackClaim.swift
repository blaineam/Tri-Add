//
//  PackClaim.swift
//  Tri-Add
//
//  The free pick: every player may keep ONE pack of their choice for free, once.
//  It is a local entitlement (no StoreKit product) stored in the Keychain and in
//  iCloud key-value storage so it survives a reinstall and follows the player to
//  their other devices. Once made it is never changed or removed by the app.
//

import Foundation
import Security

struct PackClaim: Codable, Equatable, Sendable {
    let slug: String
    let claimedAt: Date
}

protocol PackClaimStore: Sendable {
    func load() -> PackClaim?
    func save(_ claim: PackClaim)
}

/// Several stores, one answer. The EARLIEST claim wins (ties broken by slug), so
/// two devices that each claimed before syncing converge on the same pack; the
/// losing store is repaired to match. The app never writes a claim when one
/// exists, which is what makes the pick final.
struct PackClaimVault: Sendable {
    let stores: [any PackClaimStore]

    static func merged(_ claims: [PackClaim]) -> PackClaim? {
        claims.min { a, b in a.claimedAt != b.claimedAt ? a.claimedAt < b.claimedAt : a.slug < b.slug }
    }

    /// The winning claim; stores that disagree or are empty are brought in line.
    func current() -> PackClaim? {
        let all = stores.compactMap { $0.load() }
        guard let winner = Self.merged(all) else { return nil }
        for store in stores where store.load() != winner { store.save(winner) }
        return winner
    }

    /// Claims `slug` unless a claim already exists; returns the claim in force.
    @discardableResult
    func claim(slug: String, now: Date = Date()) -> PackClaim {
        if let existing = current() { return existing }
        let claim = PackClaim(slug: slug, claimedAt: now)
        for store in stores { store.save(claim) }
        return claim
    }
}

// MARK: - Stores

/// Test and UI-test store: a claim held in memory only.
final class MemoryClaimStore: PackClaimStore, @unchecked Sendable {
    private let lock = NSLock()
    private var claim: PackClaim?
    init(_ claim: PackClaim? = nil) { self.claim = claim }
    func load() -> PackClaim? { lock.withLock { claim } }
    func save(_ claim: PackClaim) { lock.withLock { self.claim = claim } }
}

/// A generic-password Keychain item. Synchronizable, so it also rides iCloud
/// Keychain for players who have it on, and it survives deleting the app.
struct KeychainClaimStore: PackClaimStore {
    var service = "com.cenode.Tri-Add.packs"
    var account = "freeClaim"

    private func baseQuery() -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account,
         kSecAttrSynchronizable as String: kSecAttrSynchronizableAny]
    }

    func load() -> PackClaim? {
        var q = baseQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return try? JSONDecoder().decode(PackClaim.self, from: data)
    }

    func save(_ claim: PackClaim) {
        guard let data = try? JSONEncoder().encode(claim) else { return }
        let update = SecItemUpdate(baseQuery() as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard update == errSecItemNotFound else { return }
        var add = baseQuery()
        add[kSecAttrSynchronizable as String] = true
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }
}

/// iCloud key-value storage. Without the entitlement (an unsigned build) it
/// simply never returns a value, so it can never wrongly report a claim.
struct CloudClaimStore: PackClaimStore, @unchecked Sendable {
    static let key = "triadd.packs.freeClaim"
    private var kv: NSUbiquitousKeyValueStore { .default }

    func load() -> PackClaim? {
        guard let data = kv.data(forKey: Self.key) else { return nil }
        return try? JSONDecoder().decode(PackClaim.self, from: data)
    }

    func save(_ claim: PackClaim) {
        guard let data = try? JSONEncoder().encode(claim) else { return }
        kv.set(data, forKey: Self.key)
        kv.synchronize()
    }
}
