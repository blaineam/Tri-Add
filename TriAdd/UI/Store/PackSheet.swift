//
//  PackSheet.swift
//  Tri-Add
//
//  The one place Tri-Add asks for money: what each optional pack adds, its
//  one-time price, the free pick, Player Won, restore, and the honest note that
//  all of it is optional.
//

import SwiftUI
import StoreKit
import MillerSuite

struct PackSheet: View {
    @Binding var isPresented: Bool
    private let store = PackStore.shared
    private let playerWon = PlayerWon.shared
    @State private var pendingClaim: GamePack?
    @State private var selectedOfferID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    @Environment(\.horizontalSizeClass) private var sizeClass
    private var perRow: Int { sizeClass == .regular && !typeSize.isAccessibilitySize ? 2 : 1 }

    var body: some View {
        page.onAppear { PlansOffer.center.plansOpened() }
    }

    private var page: some View {
        NavigationStack {
            ZStack {
                AnimatedSpectrumBackground(opacity: 0.28)
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 26) {
                            hero
                            if store.canClaimFreePick { freePickBanner }
                            section("Look & Sound", packs: GamePack.lookPacks)
                            section("Challenges", packs: GamePack.challengePacks)
                            playerWonSection.id("playerWonSection")
                            footer
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 12)
                        .frame(maxWidth: perRow > 1 ? 940 : 640)
                        .frame(maxWidth: .infinity)
                    }
                    .task {
                        // Capture rig only (`-screensPacksPlayerWon`): bring Player Won into view.
                        if ScreenshotMode.scene == "packsPlayerWon" {
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation { proxy.scrollTo("playerWonSection", anchor: .top) }
                        }
                        // App Review screenshot of the one-time Ultimate Lifetime purchase.
                        if ScreenshotMode.scene == "packsLifetime" {
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation { proxy.scrollTo("lifetimeCard", anchor: .center) }
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { isPresented = false }.accessibilityIdentifier("PacksDoneButton")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .task {
            await store.refresh()
            await playerWon.refresh()
            if selectedOfferID == nil { selectedOfferID = defaultOffer?.id }
        }
        .confirmationDialog(
            pendingClaim.map { String(localized: "Keep \($0.displayName) free?") } ?? "",
            isPresented: Binding(get: { pendingClaim != nil }, set: { if !$0 { pendingClaim = nil } }),
            titleVisibility: .visible
        ) {
            Button("Keep it free") {
                if let pack = pendingClaim { store.claimFreePick(pack) }
                pendingClaim = nil
            }
            .accessibilityIdentifier("PacksClaimConfirm")
            Button("Cancel", role: .cancel) { pendingClaim = nil }
        } message: {
            Text("You can keep one pack free, once. It can't be changed later.")
        }
    }

    private func restore() async {
        await store.restore()
        await playerWon.restore()
    }

    // MARK: Hero

    private var hero: some View {
        VStack(spacing: 10) {
            TriAddMark(size: 84)
                .accessibilityHidden(true)
            Text("Optional Packs")
                .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("PacksTitle")
            Text("Tri-Add is free to play, with every mode, the classic look and every accessibility feature. Packs are optional extras bought once. They never change a puzzle's colours, the scoring or the rules.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }

    private var freePickBanner: some View {
        Label("Choose one pack to keep free, once. Tap “Keep free” on the pack you want.",
              systemImage: "gift.fill")
            .font(.subheadline.weight(.semibold))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .accessibilityIdentifier("PacksFreePickBanner")
    }

    // MARK: Pack cards

    private func section(_ title: LocalizedStringKey, packs: [GamePack]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(.title2, design: .rounded).weight(.heavy))
                .accessibilityAddTraits(.isHeader)
            // Plain rows (not lazy) so every card is in the accessibility tree.
            ForEach(Array(stride(from: 0, to: packs.count, by: perRow)), id: \.self) { start in
                HStack(alignment: .top, spacing: 14) {
                    ForEach(Array(packs[start..<min(start + perRow, packs.count)])) { pack in card(pack) }
                    if start + perRow > packs.count, perRow > 1 {
                        ForEach(0..<(start + perRow - packs.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity) }
                    }
                }
            }
        }
    }

    private func card(_ pack: GamePack) -> some View {
        let unlocked = store.isUnlocked(pack)
        let tint = pack.kind == .lookAndSound ? pack.palette.first : Color.accentColor
        return VStack(alignment: .leading, spacing: 12) {
            Group {
                if pack.kind == .lookAndSound {
                    LookPreview(palette: pack.palette, locked: !unlocked)
                } else {
                    ChallengePreview(locked: !unlocked)
                }
            }
            .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: pack.symbol).foregroundStyle(tint)
                Text(pack.displayName).font(.system(.headline, design: .rounded).weight(.heavy))
            }
            Text(pack.summary).font(.subheadline).foregroundStyle(.secondary)
            if unlocked {
                Label(unlockedLabel(pack), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("PackUnlocked.\(pack.rawValue)")
            } else {
                ViewThatFits(in: .horizontal) {
                    buyRow(pack, tint: tint, axis: .horizontal)
                    buyRow(pack, tint: tint, axis: .vertical)
                }
                .controlSize(.large)
            }
        }
        .padding(14)
        .background {
            RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.regularMaterial)
            RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("PackRow.\(pack.rawValue)")
    }

    private func buyRow(_ pack: GamePack, tint: Color, axis: Axis) -> some View {
        let layout = axis == .horizontal ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        return layout {
                    Button {
                        Task { await store.buy(pack) }
                    } label: {
                        Text(buyTitle(pack)).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
                    .disabled(store.isWorking || store.prices[pack] == nil)
                    .accessibilityIdentifier("PackBuy.\(pack.rawValue)")
                    if store.canClaimFreePick {
                        Button("Keep free") { pendingClaim = pack }
                            .buttonStyle(.bordered)
                            .padding(.vertical, 4)
                            .accessibilityIdentifier("PackClaim.\(pack.rawValue)")
                    }
        }
    }

    private func unlockedLabel(_ pack: GamePack) -> String {
        if store.purchased.contains(pack) { return String(localized: "Unlocked") }
        if store.freePick == pack { return String(localized: "Your free pick") }
        return String(localized: "Included with Player Won")
    }

    private func buyTitle(_ pack: GamePack) -> String {
        if let price = store.prices[pack] { return String(localized: "Unlock for \(price)") }
        return String(localized: "Unlock")
    }

    // MARK: Player Won

    private var defaultOffer: PlayerWonOffer? {
        playerWon.offers.first { $0.tier == .playerWon && $0.period == .yearly } ?? playerWon.offers.first
    }

    private var selectedOffer: PlayerWonOffer? {
        playerWon.offers.first { $0.id == selectedOfferID } ?? defaultOffer
    }

    private func saving(for offer: PlayerWonOffer) -> Int? {
        guard offer.period == .yearly else { return nil }
        let monthly = playerWon.offers.first { $0.tier == offer.tier && $0.period == .monthly }
        return PlayerWonOffer.yearlySaving(yearly: offer, monthly: monthly)
    }

    @ViewBuilder
    private var playerWonSection: some View {
        if playerWon.isActive || !playerWon.offers.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                Text("Player Won")
                    .font(.system(.title2, design: .rounded).weight(.heavy))
                    .accessibilityAddTraits(.isHeader)
                Text("A subscription that unlocks every pack in Tri-Add, including new ones, and the optional extras in the other Player Won games, while you are subscribed. Cancel any time in your Apple Account settings; the packs you bought or kept free stay yours.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if playerWon.isActive {
                    Label("Player Won is active", systemImage: "checkmark.seal.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("PlayerWonActive")
                    if playerWon.suggestsRefresh {
                        Text("If it was bought in another Tri-Add game, open that game once to refresh it, or subscribe here.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                // Full-width rows: four columns are far too narrow for a price on a phone.
                VStack(spacing: 10) {
                    ForEach(playerWon.offers) { offer in planCard(offer) }
                }
                lifetimeCard
                if let offer = selectedOffer {
                    Button {
                        Task { await playerWon.buy(offer) }
                    } label: {
                        Text(ctaTitle(offer)).font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(playerWon.isWorking)
                    .accessibilityIdentifier("PlayerWonBuy.\(offer.id)")
                    // App Review 3.1.2(c): say how long the trial lasts, what is billed after it, and that it renews.
                    Text(billingDisclosure(offer))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("PlayerWonBillingNote")
                }
            }
            .padding(16)
            .background {
                RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.regularMaterial)
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(LinearGradient(colors: [Color.red, Color.green, Color.blue].map { $0.opacity(0.10) },
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.accentColor.opacity(0.4), lineWidth: 1)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("PlayerWonSection")
        }
    }

    /// Ultimate Lifetime: one payment, no subscription. Shown only once the store returns the product.
    @ViewBuilder
    private var lifetimeCard: some View {
        if let offer = playerWon.lifetimeOffer {
            VStack(alignment: .leading, spacing: 8) {
                Text("Ultimate Lifetime").font(.system(.headline, design: .rounded).weight(.bold))
                Text("One payment. Every app and game, for good.")
                    .font(.subheadline).foregroundStyle(Color.accentColor)
                Text(LocalizedStringKey(SuiteCopy.lifetimeNote))
                    .font(.footnote).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    Task { await playerWon.buy(offer) }
                } label: {
                    Text("Buy for \(offer.displayPrice)").font(.title3.weight(.bold)).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(playerWon.isWorking)
                .accessibilityIdentifier("PlayerWonLifetimeBuy.\(offer.id)")
            }
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.primary.opacity(0.05))
                RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("PlayerWonLifetime")
            .id("lifetimeCard")
        }
    }

    private func billingDisclosure(_ offer: PlayerWonOffer) -> String {
        offer.trialDays > 0
            ? String(localized: "\(offer.trialDays)-day free trial, then \(offer.displayPrice) \(offer.period.perLabel). Renews automatically until you cancel in your Apple Account settings.")
            : String(localized: "\(offer.displayPrice) \(offer.period.perLabel). Renews automatically until you cancel in your Apple Account settings.")
    }

    private func ctaTitle(_ offer: PlayerWonOffer) -> String {
        offer.trialDays > 0
            ? String(localized: "Start \(offer.trialDays)-day free trial")
            : String(localized: "Subscribe")
    }

    private func planCard(_ offer: PlayerWonOffer) -> some View {
        let selected = offer.id == selectedOffer?.id
        let save = saving(for: offer)
        return Button {
            selectedOfferID = offer.id
        } label: {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(offer.name).font(.system(.subheadline, design: .rounded).weight(.bold))
                    if let save {
                        Text("Save \(save)%")
                            .font(.caption.weight(.heavy))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Color.accentColor, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 2) {
                    Text(offer.displayPrice).font(.system(.title3, design: .rounded).weight(.heavy))
                    Text(offer.period.perLabel).font(.footnote).foregroundStyle(.secondary)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier("PlayerWonPlan.\(offer.id)")
    }

    // MARK: Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button("Restore Purchases") { Task { await restore() } }
                .frame(maxWidth: .infinity)
                .disabled(store.isWorking || playerWon.isWorking)
                .accessibilityIdentifier("PacksRestoreButton")
            if SuiteOfferCode.isSupported {
                // Apple's own sheet: how a gifted offer code is claimed.
                Button { Task { await SuiteOfferCode.present() } } label: { Label("Redeem offer code", systemImage: "gift") }
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("PacksRedeemButton")
            }
            if let message = store.message ?? playerWon.message {
                Text(message).font(.footnote).foregroundStyle(.secondary)
            }
            if store.isExistingBuyer {
                Label("Thank you for buying Tri-Add when it was a paid app.", systemImage: "heart.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("PacksThanks")
            }
            Text("Each pack is one purchase, yours on every device signed in to your Apple Account. No subscription needed.")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Text(PackCopy.supportNote)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("PacksSupportNote")
            // App Review 3.1.2: functional Terms of Use (Apple's standard EULA) and Privacy links beside the subscriptions.
            HStack(spacing: 16) {
                if let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/") {
                    Link("Terms of Use", destination: terms).accessibilityIdentifier("PacksTermsLink")
                }
                if let privacy = URL(string: "https://wemiller.com/privacy/") {
                    Link("Privacy Policy", destination: privacy).accessibilityIdentifier("PacksPrivacyLink")
                }
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Live previews

/// What a Look & Sound pack adds, shown as the three colours blending, gently
/// breathing, with a waveform for its soundtrack. Still under Reduce Motion.
private struct LookPreview: View {
    let palette: SpectrumPalette
    let locked: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(LinearGradient(colors: [palette.first, palette.second, palette.third].map { (c: Color) in c.opacity(0.30) },
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { ctx in
                let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate
                ZStack {
                    petal(palette.first, dx: -26, dy: 12, phase: 0, t: t)
                    petal(palette.second, dx: 26, dy: 12, phase: 2.1, t: t)
                    petal(palette.third, dx: 0, dy: -18, phase: 4.2, t: t)
                }
            }
            VStack {
                HStack {
                    Spacer()
                    Image(systemName: "waveform")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(.primary.opacity(0.75))
                        .symbolEffect(.variableColor.iterative.reversing, options: .repeating, isActive: !reduceMotion)
                }
                Spacer()
                HStack {
                    Spacer()
                    Image(systemName: locked ? "lock.fill" : "checkmark.circle.fill")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(locked ? Color.primary.opacity(0.6) : Color.green)
                }
            }
            .padding(10)
        }
        .frame(height: 124)
    }

    private func petal(_ color: Color, dx: CGFloat, dy: CGFloat, phase: Double, t: Double) -> some View {
        let s = 1 + 0.06 * sin(t * 1.5 + phase)
        return Circle()
            .fill(color.opacity(0.88))
            .frame(width: 58, height: 58)
            .scaleEffect(s)
            .offset(x: dx, y: dy)
            .blendMode(scheme == .dark ? .plusLighter : .normal)
    }
}

/// What a Challenge pack adds: twenty numbered puzzle tiles. The first three are
/// lit as a lead-in even before unlocking; the rest light up once it is yours.
private struct ChallengePreview: View {
    let locked: Bool
    private let tints: [Color] = [.red, .green, .blue]

    var body: some View {
        VStack(spacing: 5) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 5) {
                    ForEach(1...10, id: \.self) { col in
                        tile(row * 10 + col)
                    }
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.primary.opacity(0.06)))
        .overlay(alignment: .bottomTrailing) {
            Image(systemName: locked ? "lock.fill" : "checkmark.circle.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(locked ? Color.primary.opacity(0.6) : Color.green)
                .padding(8)
        }
        .frame(height: 124)
    }

    private func tile(_ n: Int) -> some View {
        let lit = !locked || n <= 3
        return RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(lit ? tints[(n - 1) % 3].opacity(0.85) : Color.primary.opacity(0.12))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                Text("\(n)")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(lit ? Color.white : Color.primary.opacity(0.45))
            }
    }
}
