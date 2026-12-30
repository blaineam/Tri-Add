//
//  PackSheet.swift
//  Tri-Add
//
//  The one place Tri-Add asks for money: seven packs, the free pick, Player Won and Ultimate, on the shared showcase paywall.
//  Buying stays where it was: packs in `PackStore`, plans in the shared `SuitePaywallModel`.
//

import SwiftUI
import MillerSuite

struct PackSheet: View {
    @Binding var isPresented: Bool
    /// The locked pack that was tapped, so the screen opens on it.
    var focus: GamePack? = nil
    @State private var store = PackShowcaseStore.combined()

    var body: some View {
        SuiteShowcaseView(store: store, content: .triAdd, style: .triAdd, focus: focusID) { bought in
            // After a pack the screen stays, because the rest is still for sale. A plan opens everything.
            if GamePack.pack(forProductID: bought) == nil { isPresented = false }
        }
        .task { PlansOffer.center.plansOpened() }
    }

    private var focusID: String? {
        #if DEBUG
        if let id = ScreenshotMode.focusProductID { return id }
        #endif
        return focus?.productID
    }
}

/// One opening of the pack sheet. Carried as a sheet item, so the locked pack that was tapped reaches the sheet.
struct PacksRequest: Identifiable {
    var focus: GamePack? = nil
    var id: String { focus?.rawValue ?? "all" }
}

extension View {
    func packSheet(_ request: Binding<PacksRequest?>) -> some View {
        sheet(item: request) { asked in
            PackSheet(isPresented: Binding(get: { request.wrappedValue != nil }, set: { if !$0 { request.wrappedValue = nil } }), focus: asked.focus)
        }
    }
}

/// `PackStore` as the showcase needs it.
@MainActor @Observable
final class PackShowcaseStore: SuiteShowcaseStore {
    private let packs = PackStore.shared

    static func combined() -> SuiteCombinedShowcaseStore {
        let model = SuitePaywallModel(bundleID: PlayerWonConfig.bundleID, family: .game)
        model.onPurchased = { await PlayerWon.shared.refresh() }
        // With Player Won active, Ultimate is still worth offering. Player Won itself is not. Ultimate Lifetime leaves nothing to sell.
        var plans: any SuiteShowcaseStore = SuiteModelShowcaseStore(model: model) { _, tier in
            PlayerWon.shared.ownsForGood || (tier == .playerWon && PlayerWon.shared.isActive)
        }
        #if DEBUG
        if ScreenshotMode.scene?.hasPrefix("packs") == true { plans = CapturePlansStore() }
        #endif
        return SuiteCombinedShowcaseStore(own: PackShowcaseStore(), bundles: plans)
    }

    var offers: [SuiteShowcaseOffer] {
        GamePack.allCases.compactMap { pack in
            let owned = packs.isUnlocked(pack)
            // No price yet and not theirs: the App Store hasn't answered, so it isn't offered.
            guard let price = packs.prices[pack] ?? (owned ? "" : nil) else { return nil }
            return SuiteShowcaseOffer(id: pack.productID, name: pack.displayName,
                                      detail: pack.kind == .lookAndSound ? String(localized: "Look and music") : String(localized: "20 puzzles"),
                                      displayPrice: price, price: 0, term: .once, owned: owned)
        }
    }
    var busy: Bool { packs.isWorking }
    var message: String? { packs.message }
    func load() async {
        await packs.refresh()
        await PlayerWon.shared.refresh()
    }
    func buy(_ id: String) async -> SuiteShowcaseOutcome {
        guard let pack = GamePack.pack(forProductID: id) else { return .failed }
        let before = packs.message
        await packs.buy(pack)
        if packs.purchased.contains(pack) { return .bought }
        return packs.message == before ? .cancelled : .failed
    }
    func restore() async { await packs.restore() }
}

#if DEBUG
/// Screenshot capture only (`-screensPacks…`): the simulator has no App Store catalogue, so the plans are the listed ones that
/// `PlayerWon.refresh` seeds for capture runs. Nothing can be bought.
@MainActor @Observable
private final class CapturePlansStore: SuiteShowcaseStore {
    var offers: [SuiteShowcaseOffer] {
        (PlayerWon.shared.offers + [PlayerWon.shared.lifetimeOffer].compactMap { $0 }).map { plan in
            let trial = plan.trialDays > 0 ? plan.trialDays : nil
            let (name, term): (String, SuiteShowcaseOffer.Term) = switch plan.period {
            case .monthly: ("Monthly", .monthly(trialDays: trial))
            case .yearly: ("Yearly", .yearly(trialDays: trial))
            case .lifetime: ("Lifetime", .once)
            }
            return SuiteShowcaseOffer(id: plan.id, name: name, displayPrice: plan.displayPrice, price: plan.price, term: term, bundle: plan.tier)
        }
    }
    var busy: Bool { false }
    var message: String? { nil }
    func load() async { await PlayerWon.shared.refresh() }
    func buy(_ id: String) async -> SuiteShowcaseOutcome { .cancelled }
    func restore() async {}
}
#endif

extension SuiteShowcaseStyle {
    static let triAdd = SuiteShowcaseStyle(always: .dark, SuiteTheme(
        background: ["#05060F", "#0B0F2E"], surface: "#141A45", surfaceStroke: "#333A6B", accent: ["#1F6BFF", "#C022DC"],
        textPrimary: "#FFFFFF", textSecondary: "#BDC5F2", titleDesign: .rounded))
}

extension SuiteShowcaseContent {
    @MainActor static var triAdd: SuiteShowcaseContent {
        let store = PackStore.shared
        func pack(_ p: GamePack, _ picture: String) -> Pack { Pack(productID: p.productID, title: p.displayName, included: store.isUnlocked(p), art: AnyViewBox(SuiteFill(Image(picture)))) }
        func bubble(_ name: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ phase: Double) -> SuiteScene.Layer {
            .init(AnyViewBox(Image("Paywall-bubble-\(name)").resizable().scaledToFit()), at: UnitPoint(x: x, y: y), size: size, move: .bob(0.022, seconds: 5 + phase * 2), phase: phase)
        }
        let hero = SuiteScene(background: AnyViewBox(SuiteFill(Image("Paywall-hero-sky"))), layers: [
            .init(AnyViewBox(Image("Paywall-hero-mark").resizable().scaledToFit()), at: UnitPoint(x: 0.5, y: 0.44), size: 0.92, move: .bob(0.012, seconds: 6)),
            bubble("pink", 0.11, 0.24, 0.13, 0.1), bubble("cyan", 0.80, 0.17, 0.10, 0.4), bubble("blue", 0.09, 0.62, 0.10, 0.7), bubble("pink", 0.93, 0.60, 0.08, 0.9),
        ])
        return SuiteShowcaseContent(
            appName: "Tri-Add",
            headline: String(localized: "More light,\nmore to solve"),
            subheadline: String(localized: "New looks, new music and sixty hand-picked puzzles."),
            hero: AnyViewBox(hero),
            sections: [
                .card(.init(title: String(localized: "A whole new feel"), detail: String(localized: "Each look changes the backdrop and brings its own soundtrack."),
                            artHeight: 236, art: AnyViewBox(PaywallPicture(narrow: "Paywall-looks-narrow", wide: "Paywall-looks-wide")))),
                .shelf(title: String(localized: "Look & Sound"), detail: String(localized: "Each one is bought once, and yours to keep."),
                       packs: [pack(.neon, "Paywall-look-neon"), pack(.pastel, "Paywall-look-pastel"), pack(.retro, "Paywall-look-retro"), pack(.earth, "Paywall-look-earth")]),
                .shelf(title: String(localized: "Challenges"), detail: String(localized: "Twenty puzzles in each, with your own bests to beat."),
                       packs: [pack(.precision, "Paywall-challenge-precision"), pack(.painter, "Paywall-challenge-painter"), pack(.gauntlet, "Paywall-challenge-gauntlet")],
                       width: 208, aspect: 1.38),
            ],
            featured: [GamePack.neon.productID, GamePack.precision.productID],
            preselected: GamePack.neon.productID,
            bundlesTitle: String(localized: "Or unlock every game I make"),
            bundles: [
                .init(tier: .playerWon, title: String(localized: "Player Won"), detail: String(localized: "Tri-Add and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.playerWon, own: PlayerWonConfig.bundleID, colors: [Color(red: 1, green: 0.36, blue: 0.55), Color(red: 0.48, green: 0.17, blue: 0.88)]))),
                .init(tier: .ultimate, title: String(localized: "Ultimate"), detail: String(localized: "Every app and every game."),
                      art: AnyViewBox(PaywallBundles.wall(.ultimate, own: PlayerWonConfig.bundleID, colors: [Color(red: 0.25, green: 0.42, blue: 1), Color(red: 0.63, green: 0.17, blue: 0.88)]))),
            ],
            freeNote: store.isExistingBuyer ? String(localized: "Thank you for buying Tri-Add when it was a paid app.")
                                            : String(localized: "Free for everyone: every mode, and one pack you choose."),
            freePick: store.canClaimFreePick ? .init(
                productIDs: Set(GamePack.allCases.filter { !store.isUnlocked($0) }.map(\.productID)),
                note: String(localized: "One pack is free. Pick your favorite."),
                confirmation: String(localized: "You can keep one pack free, once. It can't be changed later."),
                button: { id in String(localized: "Keep \(GamePack.pack(forProductID: id)?.displayName ?? "") free") },
                claim: { id in if let pack = GamePack.pack(forProductID: id) { store.claimFreePick(pack) } }) : nil,
            supportNote: PackCopy.supportNote,
            termsURL: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!,
            privacyURL: URL(string: "https://wemiller.com/privacy/")!)
    }
}
