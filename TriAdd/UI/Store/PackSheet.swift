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

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Optional Packs")
                        .font(.largeTitle.bold())
                        .accessibilityIdentifier("PacksTitle")
                    Text("Tri-Add is free to play, with every mode, the classic look and every accessibility feature. Packs are optional extras bought once. They never change a puzzle's colours, the scoring or the rules.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if store.canClaimFreePick {
                        Label("Choose one pack to keep free, once. Tap “Keep free” on the pack you want.",
                              systemImage: "gift.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityIdentifier("PacksFreePickBanner")
                    }

                    section("Look & Sound", packs: GamePack.lookPacks)
                    section("Challenges", packs: GamePack.challengePacks)
                    playerWonSection

                    Button("Restore Purchases") { Task { await restore() } }
                        .frame(maxWidth: .infinity)
                        .disabled(store.isWorking || playerWon.isWorking)
                        .accessibilityIdentifier("PacksRestoreButton")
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
                }
                .padding()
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

    // MARK: Pack rows

    private func section(_ title: LocalizedStringKey, packs: [GamePack]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.title3.bold())
            ForEach(packs) { pack in row(pack) }
        }
    }

    private func row(_ pack: GamePack) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: pack.symbol).font(.title2).frame(width: 34).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(pack.displayName).font(.headline)
                    Text(pack.summary).font(.subheadline).foregroundStyle(.secondary)
                    if pack.kind == .lookAndSound { swatches(pack) }
                }
            }
            if store.isUnlocked(pack) {
                Label(unlockedLabel(pack), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)
                    .accessibilityIdentifier("PackUnlocked.\(pack.rawValue)")
            } else {
                HStack {
                    Button {
                        Task { await store.buy(pack) }
                    } label: {
                        Text(buyTitle(pack)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(store.isWorking || store.prices[pack] == nil)
                    .accessibilityIdentifier("PackBuy.\(pack.rawValue)")
                    if store.canClaimFreePick {
                        Button("Keep free") { pendingClaim = pack }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("PackClaim.\(pack.rawValue)")
                    }
                }
            }
        }
        .padding(12)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("PackRow.\(pack.rawValue)")
    }

    private func swatches(_ pack: GamePack) -> some View {
        let p = pack.palette
        return HStack(spacing: 6) {
            ForEach([p.first, p.second, p.third], id: \.self) { color in
                Circle().fill(color).frame(width: 16, height: 16)
            }
        }
        .padding(.top, 2)
        .accessibilityHidden(true)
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

    @ViewBuilder
    private var playerWonSection: some View {
        if playerWon.isActive || !playerWon.offers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Player Won").font(.title3.bold())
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
                ForEach(playerWon.offers) { offer in
                    Button {
                        Task { await playerWon.buy(offer) }
                    } label: {
                        Text(verbatim: "\(offer.name), \(offer.displayPrice) \(offer.period.perLabel)")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .disabled(playerWon.isWorking)
                    .accessibilityIdentifier("PlayerWonBuy.\(offer.id)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("PlayerWonSection")
        }
    }
}
