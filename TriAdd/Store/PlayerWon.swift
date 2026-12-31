//
//  PlayerWon.swift
//  Tri-Add
//
//  The Player Won subscription (the portfolio's clever-games bundle) via the
//  shared MillerSuite package. While it is active every pack is unlocked; it
//  never unlocks anything permanently, so a player who cancels keeps only what
//  they bought or claimed. Subscription only, no lifetime.
//
//  This file is the whole hookup: `PlayerWonFlag` is the cached Bool that the
//  synchronous `PackEntitlementSource` seam reads, and `PlayerWon` refreshes it
//  from `SuiteAccess` at launch, on foreground and on `Transaction.updates`.
//

import Foundation
import MillerSuite
import Observation
import StoreKit
import os

/// The seam's view of Player Won: a lock-guarded Bool, seeded from the last
/// verified answer so an offline launch is correct, then updated by `PlayerWon`.
final class PlayerWonFlag: PackEntitlementSource, @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)
    private let defaults: UserDefaults
    static let cacheKey = "triadd.playerwon.active"

    init(defaults: UserDefaults = SharedDefaults.resolved) {
        self.defaults = defaults
        let cached = defaults.bool(forKey: Self.cacheKey)
        lock.withLock { $0 = cached }
    }

    var isActive: Bool { lock.withLock { $0 } }

    func set(_ value: Bool) {
        lock.withLock { $0 = value }
        defaults.set(value, forKey: Self.cacheKey)
    }
}

/// One thing the Player Won section can sell.
struct PlayerWonOffer: Identifiable, Equatable, Sendable {
    let id: String
    let tier: SuiteTier
    let period: SuitePeriod
    let name: String
    let displayPrice: String
    /// Numeric StoreKit price, used only to compute the yearly saving.
    var price: Decimal = 0
    /// Free-trial length in days from StoreKit's introductory offer (0 = none).
    var trialDays: Int = 0

    /// Whole-percent saving of the yearly plan against twelve monthly payments of
    /// the same tier, computed from the StoreKit prices; nil when it can't be told.
    static func yearlySaving(yearly: PlayerWonOffer, monthly: PlayerWonOffer?) -> Int? {
        guard let monthly, monthly.price > 0, yearly.price > 0 else { return nil }
        let full = monthly.price * 12
        let pct = NSDecimalNumber(decimal: (full - yearly.price) / full * 100).doubleValue.rounded()
        return pct >= 1 ? Int(pct) : nil
    }
}

enum PlayerWonConfig {
    static let bundleID = "com.cenode.Tri-Add"
    static let rootCertificateName = "AppleRootCA-G3"

    /// The owner's private app registry ships inside the app (never in the public
    /// MillerSuite package). Empty catalog if it is somehow missing: nothing is
    /// then covered, which fails safe.
    static let catalog: SuiteCatalog = {
        guard let url = Bundle.main.url(forResource: "miller-suite-registry", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let catalog = try? SuiteCatalog(registryJSON: data) else { return SuiteCatalog() }
        return catalog
    }()

    /// The tiers a game sells (Player Won and Ultimate); both cover Tri-Add.
    static var sellableTiers: [SuiteTier] { SuiteProductID.sellable(in: .game) }

    static var productIDs: [String] {
        StoreKitSuiteSource.productIDs(bundleID: bundleID, family: .game)
    }

    /// nil when the bundled Apple root certificate is missing: Player Won then
    /// simply reads as inactive and nothing else is affected.
    /// MillerSuite picks the shared stores and environments (TestFlight and App
    /// Review purchases count; an App Store install takes real ones only).
    static func makeSuiteAccess() -> SuiteAccess? {
        guard let url = Bundle.main.url(forResource: rootCertificateName, withExtension: "cer"),
              let der = try? Data(contentsOf: url) else { return nil }
        let trust = AppleChainTrust(rootCertificateDER: der)
        #if DEBUG
        for problem in SuiteSharing.configurationProblems() {
            Logger(subsystem: bundleID, category: "suite").warning("\(problem, privacy: .public)")
        }
        // UI tests and capture runs never touch the shared keychain or iCloud.
        if UITestMode.isActive || ScreenshotMode.isActive {
            return SuiteAccess(verifier: .forThisBuild(trust: trust, allowedBundleIDs: catalog.sellingBundleIDs.union([bundleID])),
                               stores: [], own: StoreKitSuiteSource(bundleID: bundleID), catalog: catalog)
        }
        #endif
        return .standard(bundleID: bundleID, catalog: catalog, trust: trust)
    }
}

@Observable
@MainActor
final class PlayerWon {
    static let shared = PlayerWon()

    /// Subscription plans only; the one-time Ultimate Lifetime is `lifetimeOffer`.
    private(set) var offers: [PlayerWonOffer] = []
    private(set) var lifetimeOffer: PlayerWonOffer?
    private(set) var isActive: Bool
    /// Ultimate Lifetime is owned: there is no plan left to sell this person.
    private(set) var ownsForGood = false
    private(set) var suggestsRefresh = false
    private(set) var isWorking = false
    var message: String?

    @ObservationIgnored let flag: PlayerWonFlag
    @ObservationIgnored private let suite: SuiteAccess?
    @ObservationIgnored private var products: [String: Product] = [:]
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    init(flag: PlayerWonFlag = PlayerWonFlag(), suite: SuiteAccess? = PlayerWonConfig.makeSuiteAccess()) {
        self.flag = flag
        self.suite = suite
        self.isActive = flag.isActive
    }

    func start() {
        guard updates == nil else { return }
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let tx) = result, SuiteProductID.parse(tx.productID) != nil { await tx.finish() }
                await self?.refresh()
            }
        }
        Task { await refresh() }
    }

    /// Re-reads every source and publishes the answer to the pack seam.
    func refresh() async {
        #if DEBUG
        if UITestMode.isActive { return }
        if ScreenshotMode.scene?.hasPrefix("packs") == true {
            // App Review screenshots only: the simulator has no StoreKit catalogue.
            offers = PlayerWonConfig.productIDs.compactMap { pid in
                guard let id = SuiteProductID.parse(pid), id.period != .lifetime else { return nil }
                let games = id.tier == .playerWon, yearly = id.period == .yearly
                let shown = games ? (yearly ? "$49.99" : "$5.99") : (yearly ? "$149.99" : "$17.99")
                return PlayerWonOffer(id: pid, tier: id.tier, period: id.period,
                                      name: "\(games ? "Player Won" : "Ultimate") \(yearly ? "Yearly" : "Monthly")",
                                      displayPrice: shown, price: Decimal(string: String(shown.dropFirst())) ?? 0,
                                      trialDays: games && yearly ? 7 : 0)
            }
            lifetimeOffer = PlayerWonOffer(id: "com.cenode.Tri_Add.suite.ultimate.lifetime", tier: .ultimate, period: .lifetime,
                                           name: "Ultimate Lifetime", displayPrice: "$499.99", price: 499.99, trialDays: 0)
            return
        }
        #endif
        var active = false
        if let suite {
            await suite.refresh()
            active = await suite.covers(bundleID: PlayerWonConfig.bundleID)
            suggestsRefresh = await suite.shouldSuggestRefresh()
            let held = await suite.current
            ownsForGood = active && held?.isLifetime == true
        }
        flag.set(active)
        isActive = active
        onChange?()
        if offers.isEmpty { await loadOffers() }
    }

    private func loadOffers() async {
        let fetched = (try? await Product.products(for: PlayerWonConfig.productIDs)) ?? []
        var out: [PlayerWonOffer] = []
        for product in fetched {
            guard let id = SuiteProductID.parse(product.id) else { continue }
            products[product.id] = product
            var trial = 0
            if let intro = product.subscription?.introductoryOffer, intro.paymentMode == .freeTrial {
                let n = intro.period.value
                switch intro.period.unit {
                case .day: trial = n
                case .week: trial = n * 7
                case .month: trial = n * 30
                default: break
                }
            }
            out.append(PlayerWonOffer(id: product.id, tier: id.tier, period: id.period,
                                      name: product.displayName, displayPrice: product.displayPrice,
                                      price: product.price, trialDays: trial))
        }
        lifetimeOffer = out.first { $0.period == .lifetime }
        offers = out.filter { $0.period != .lifetime }.sorted { ($0.tier, $0.period.rawValue) < ($1.tier, $1.period.rawValue) }
    }

    func buy(_ offer: PlayerWonOffer) async {
        guard let product = products[offer.id] else { return }
        isWorking = true
        defer { isWorking = false }
        do {
            if case .success(let result) = try await product.purchase(), case .verified(let tx) = result {
                await tx.finish()
                await refresh()
            }
        } catch {
            message = error.localizedDescription
        }
    }

    func restore() async {
        isWorking = true
        defer { isWorking = false }
        try? await AppStore.sync()
        await refresh()
    }
}

extension SuitePeriod {
    /// Localised "per month" / "per year" for the paywall.
    var perLabel: String {
        switch self {
        case .monthly: String(localized: "per month")
        case .yearly: String(localized: "per year")
        case .lifetime: "" // a one-time purchase has no billing period; the lifetime card shows no "per" label
        }
    }
}

// MARK: - Offering the plans

/// Shows the packs and plans on its own, rarely, to someone who keeps playing and has bought nothing (the shared rule: MillerSuite, SuiteOffer.swift).
/// A finished game is the win; the menu is the calm moment, so it can never land on a game or a result.
@MainActor
enum PlansOffer {
    static let center = makeCenter()

    private static func makeCenter() -> SuiteOfferCenter {
        let center = SuiteOfferCenter(
            policy: SuiteOfferPolicy(appID: PlayerWonConfig.bundleID, rules: .game),
            productIDs: PlayerWonConfig.productIDs + GamePack.allCases.map(\.productID),
            ownership: {
                await PackStore.shared.refresh()
                await PlayerWon.shared.refresh()
                return await .check(alreadyPaid: PlayerWon.shared.isActive || PackStore.shared.hasPaid)
            })
        center.isEnabled = !UITestMode.isActive && !ScreenshotMode.isActive && !UnitTestHost.isActive
        return center
    }
}

extension PackStore {
    /// Whether anything was ever paid for here: the game while it had a price, a pack or a plan. The free pack is not a purchase.
    var hasPaid: Bool { isExistingBuyer || !purchased.isEmpty }
}
