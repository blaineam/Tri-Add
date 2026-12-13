//
//  PackStore.swift
//  Tri-Add
//
//  StoreKit + state for the optional packs. Decisions live in `PackAccess`
//  (pure); this file only gathers the facts (purchases, first-install build,
//  the free pick, Player Won) and publishes them.
//

import Foundation
import Observation
import StoreKit

/// A product the App Store can sell right now, as the sheet needs it.
struct PackListing: Equatable, Sendable {
    let productID: String
    let displayPrice: String
}

/// Where store facts come from, so tests can drive the store.
protocol PackStoreSource: Sendable {
    func originalAppVersion() async -> String?
    func purchasedProductIDs() async -> Set<String>
    func listings() async -> [PackListing]
    func purchase(productID: String) async throws -> Bool
    func sync() async
}

struct StoreKitPackSource: PackStoreSource {
    func originalAppVersion() async -> String? {
        guard case .verified(let tx)? = try? await AppTransaction.shared else { return nil }
        return tx.originalAppVersion
    }

    func purchasedProductIDs() async -> Set<String> {
        var ids = Set<String>()
        for await result in Transaction.currentEntitlements {
            if case .verified(let tx) = result, tx.revocationDate == nil,
               GamePack.pack(forProductID: tx.productID) != nil { ids.insert(tx.productID) }
        }
        return ids
    }

    func listings() async -> [PackListing] {
        let ids = GamePack.allCases.map(\.productID)
        let products = (try? await Product.products(for: ids)) ?? []
        return products.map { PackListing(productID: $0.id, displayPrice: $0.displayPrice) }
    }

    func purchase(productID: String) async throws -> Bool {
        guard let product = try await Product.products(for: [productID]).first else { return false }
        switch try await product.purchase() {
        case .success(let result):
            if case .verified(let tx) = result {
                await tx.finish()
                return true
            }
            return false
        default:
            return false
        }
    }

    func sync() async { try? await AppStore.sync() }
}

@Observable
@MainActor
final class PackStore {
    static let shared = PackStore()

    /// Packs bought outright (cached for offline launches, re-verified every launch).
    private(set) var purchased: Set<GamePack>
    /// Paid for the app when it cost money (first install is an earlier build).
    private(set) var isExistingBuyer: Bool
    /// The one pack claimed for free, if any.
    private(set) var freePick: GamePack?
    /// Prices the App Store reported (empty until loaded or when unreachable).
    private(set) var prices: [GamePack: String] = [:]
    private(set) var isWorking = false
    var message: String?

    /// The player's chosen look (may be a pack that is currently locked; the
    /// choice is kept and only the display falls back).
    private(set) var savedLook: GamePack?

    /// Additional entitlement sources (Player Won). Any active one unlocks every pack.
    var bundles: [any PackEntitlementSource] = [NoBundleEntitlement()] {
        didSet { applyBundles() }
    }
    private(set) var bundleActive = false

    @ObservationIgnored private let source: PackStoreSource
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let vault: PackClaimVault
    @ObservationIgnored private var updates: Task<Void, Never>?

    private enum Key {
        static let purchased = "triadd.packs.purchased"
        static let existingBuyer = "triadd.packs.existingBuyer"
        static let look = "triadd.packs.look"
    }

    init(source: PackStoreSource = PackStore.defaultSource,
         defaults: UserDefaults = SharedDefaults.resolved,
         vault: PackClaimVault = PackStore.defaultVault) {
        self.source = source
        self.defaults = defaults
        self.vault = vault
        let cached = (defaults.stringArray(forKey: Key.purchased) ?? []).compactMap(GamePack.init(rawValue:))
        self.purchased = Set(cached)
        self.isExistingBuyer = defaults.bool(forKey: Key.existingBuyer)
        self.savedLook = defaults.string(forKey: Key.look).flatMap(GamePack.init(rawValue:))
        self.freePick = vault.current().flatMap { GamePack(rawValue: $0.slug) }
        #if DEBUG
        if Self.hermeticUnlocked { purchased = Set(GamePack.allCases) }
        #endif
    }

    static var defaultSource: PackStoreSource {
        #if DEBUG
        if UITestMode.isActive { return FakePackSource() }
        #endif
        return StoreKitPackSource()
    }

    static var defaultVault: PackClaimVault {
        #if DEBUG
        if UITestMode.isActive { return PackClaimVault(stores: [MemoryClaimStore()]) }
        #endif
        return PackClaimVault(stores: [KeychainClaimStore(), CloudClaimStore()])
    }

    #if DEBUG
    /// Hermetic UI-test mode has no App Store, so it runs with every pack
    /// unlocked unless the test passes `-UITestPacksLocked` to see the free app.
    static var hermeticUnlocked: Bool { UITestMode.isActive && !UITestMode.packsLocked }
    #endif

    // MARK: Queries

    func isUnlocked(_ pack: GamePack) -> Bool {
        PackAccess.isUnlocked(pack, purchased: purchased, freePick: freePick,
                              bundleActive: bundleActive, existingBuyer: isExistingBuyer)
    }

    /// The look to show: the saved one if unlocked, else nil (the free classic look).
    var effectiveLook: GamePack? {
        PackAccess.effectiveLook(saved: savedLook) { isUnlocked($0) }
    }

    var canClaimFreePick: Bool { freePick == nil }

    // MARK: Lifecycle

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let tx) = result { await tx.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    #if DEBUG
    /// App Review screenshots only (`-screensPacks`): the simulator has no StoreKit
    /// catalogue, so show the real listed prices instead of disabled buttons.
    func seedScreenshotPrices() {
        prices = Dictionary(uniqueKeysWithValues: GamePack.allCases.map { ($0, "$1.99") })
    }
    #endif

    func refresh() async {
        #if DEBUG
        if ScreenshotMode.scene?.hasPrefix("packs") == true { seedScreenshotPrices(); return }
        #endif
        #if DEBUG
        if Self.hermeticUnlocked { return }
        #endif
        isExistingBuyer = PackAccess.isExistingBuyer(originalAppVersion: await source.originalAppVersion())
        defaults.set(isExistingBuyer, forKey: Key.existingBuyer)
        let ids = await source.purchasedProductIDs()
        setPurchased(Set(ids.compactMap(GamePack.pack(forProductID:))))
        freePick = vault.current().flatMap { GamePack(rawValue: $0.slug) }
        if prices.isEmpty {
            var found: [GamePack: String] = [:]
            for listing in await source.listings() {
                if let pack = GamePack.pack(forProductID: listing.productID) { found[pack] = listing.displayPrice }
            }
            prices = found
        }
    }

    // MARK: Actions

    func buy(_ pack: GamePack) async {
        isWorking = true
        defer { isWorking = false }
        do {
            if try await source.purchase(productID: pack.productID) { setPurchased(purchased.union([pack])) }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        await source.sync()
        await refresh()
        if purchased.isEmpty && freePick == nil && !bundleActive {
            message = String(localized: "No earlier purchase was found for this Apple Account.")
        }
    }

    /// Keeps `pack` free, once. Returns false (and changes nothing) if a pick
    /// was already made.
    @discardableResult
    func claimFreePick(_ pack: GamePack) -> Bool {
        guard canClaimFreePick else { return false }
        let claim = vault.claim(slug: pack.rawValue)
        freePick = GamePack(rawValue: claim.slug)
        return freePick == pack
    }

    func selectLook(_ pack: GamePack?) {
        if let pack, pack.kind != .lookAndSound { return }
        if let pack, !isUnlocked(pack) { return }
        savedLook = pack
        defaults.set(pack?.rawValue, forKey: Key.look)
    }

    /// Call after a bundle source's cached answer changed (e.g. Player Won refreshed).
    func bundlesDidChange() { applyBundles() }

    // MARK: Internals

    private func setPurchased(_ value: Set<GamePack>) {
        purchased = value
        defaults.set(value.map(\.rawValue).sorted(), forKey: Key.purchased)
    }

    private func applyBundles() {
        bundleActive = bundles.contains { $0.isActive }
    }
}

#if DEBUG
/// UI-test mode has no App Store: every pack "sells" for $1.99 and a purchase
/// always succeeds, so the paywall flow can be exercised hermetically.
struct FakePackSource: PackStoreSource {
    func originalAppVersion() async -> String? { nil }
    func purchasedProductIDs() async -> Set<String> { [] }
    func listings() async -> [PackListing] {
        GamePack.allCases.map { PackListing(productID: $0.productID, displayPrice: "$1.99") }
    }
    func purchase(productID: String) async throws -> Bool { true }
    func sync() async {}
}
#endif
