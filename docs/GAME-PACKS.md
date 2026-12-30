# Optional game packs and Player Won (Tri-Add)

Status: code complete on branch `game-packs`, not released. Nothing is created in App Store
Connect yet and no price has been changed.

## Rules (owner, 2026-12-10)

- The core stays free: every mode, the classic look and soundtrack, Game Center, iMessage, Play with
  Friends, the watch app, and every accessibility feature. Accessibility is never paywalled.
- Extras are separate **non-consumable** packs, **$1.99 each**, family-shareable, plus **one free pack of
  the player's choice** (one-time claim). No consumables, no pay-to-win, no timers, no ads.
- Tri-Add was **$4.99 up front**; the paid price is dropped to free with this release. Anyone who paid
  keeps everything that is live today (nothing live is gated: the core is free for everyone);
  everything NEW costs money for everyone, existing buyers included.
- **Player Won** (subscription only, no lifetime) unlocks every pack while subscribed.
- Multiplayer: paid options are checked only when a game is created. Nothing in versus/co-op/iMessage/
  Play with Friends is gated, so an invited player never meets a paywall.
- Every paywall carries the optional-support note, translated into the nine locales.

## The packs

| Pack | Kind | Product id |
|---|---|---|
| Neon Night, Pastel Dream, Earth Tones, Retro CRT | Look & Sound (backdrop palette + soundtrack) | `com.cenode.Tri_Add.pack.neon` / `.pastel` / `.earth` / `.retro` |
| Hairline, Painter's Trial, Inversion Gauntlet | Challenge (20 fixed puzzles) | `.precision` / `.painter` / `.gauntlet` |

Product ids use underscores (ASC forbids hyphens), the same rule as `SuiteProductID.safe`.

A look pack changes only `SpectrumPalette` (the drifting backdrop, an environment value) and the
`MusicStyle` fed to the shared synthesiser. Bubbles, targets, mixing maths and scoring never read
either. A challenge is `ChallengeDefinition` data (seed, difficulty ramp, mode pattern) in
`TriAddCore`; round `n` is a pure function of `(seed, n)`, run through the same `RoundGenerator` as
solo and versus play, so every device sees the same boards. Adding a pack = a case in `GamePack`
(+ a definition or style) + a string-catalog entry + an ASC product.

## Code map

- `TriAddCore/.../Challenge/Challenge.swift`: definitions, `ChallengeRun`, stars, `ChallengeBests`.
- `TriAdd/Store/GamePack.swift`: the catalog and `PackAccess`, the pure unlock rules.
- `TriAdd/Store/PackStore.swift`: StoreKit facts + `@Observable` state (`PackStoreSource` is the test seam).
- `TriAdd/Store/PackClaim.swift`: the free pick (Keychain + iCloud KVS; earliest claim wins; never rewritten).
- `TriAdd/Store/PackEntitlement.swift`: `PackEntitlementSource`, the seam Player Won plugs into.
- `TriAdd/Store/PlayerWon.swift`: `SuiteAccess` hookup; a cached Bool refreshed at launch, on foreground
  and on `Transaction.updates`; sells `SuiteProductID.sellable(in: .game)`.
- `TriAdd/UI/Store/PackSheet.swift`, `TriAdd/UI/ChallengesView.swift`, Settings "Look & Sound".
- `TriAdd.storekit`: local StoreKit config with the seven packs (Xcode runs only).

## Existing buyers and `firstPaidBuild`

`PackAccess.isExistingBuyer` compares `AppTransaction.originalAppVersion` to `PackAccess.firstPaidBuild`.
Because the free core never loses anything and every pack is new, existing buyers get **no packs
free** (owner rule); the check only drives a thank-you line in the pack sheet, and
`isIncludedForExistingBuyers` is the single hook if something currently live is ever gated. Set
`firstPaidBuild` to (highest build in ASC) + 1 in the release commit; 0 means "unset" and fails safe.

## Testing

`ChallengeTests` (core), `PackAccessTests`, `PackStoreTests`, `PlayerWonTests` (real signed test JWS
through `SuiteAccess`), `PackClaimTests`, `MusicStyleTests` (unit, Soren `ios`); `PacksUITests`
(Soren `ui-ios` / `ui-ipad`). UI-test mode runs with every pack unlocked; `-UITestPacksLocked`
shows the free app with a fake store selling each pack for $1.99.

## Release checklist (not done; needs the owner)

1. **MillerSuite must resolve in Xcode Cloud.** `project.yml` references `../_shared/MillerSuite` (like
   `TetherKit` references `../Tether`), which does not exist in a clean Xcode Cloud clone. Publish it as a
   remote package (or vendor it) before the release build.
2. Entitlements in `TriAdd.entitlements`: `keychain-access-groups` (own group first, then
   `com.blainemiller.suite` and `com.blainemiller.suite.entitlement`), CloudKit with the container
   `iCloud.com.blainemiller.suite`, and the iCloud key-value store. `Info.plist` carries `MillerSuiteCloudKit = YES`,
   which goes with the CloudKit entitlement, never without it. The App ID needs iCloud with CloudKit,
   that container assigned, and the `SuiteEntitlement` record type in the production schema
   (see MillerSuite `ADOPTING-SHARING.md`).
3. Set `PackAccess.firstPaidBuild`; create the seven IAPs (`create-iap.mjs`, $1.99) and the Player Won
   subscription products (`<bundle>.suite.<tier>.<period>`, group + prices need the owner's approval).
4. Store copy labels the paid features (Apple 2.3.2); `rocket submit` pinning the freemium build;
   `rocket price tri-add free --apply` only together with that submission.
5. TestFlight and App Review builds accept sandbox purchases, so Player Won can be tried there.

## Not done

- Audio preview of a locked look (the sheet shows its palette only).
- Challenge packs are solo only; no challenge leaderboards or achievements.
- Watch and iMessage keep the classic look.
