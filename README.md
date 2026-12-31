<div align="center">

# Tri-Add

**The color mixing game.**

[![Platform](https://img.shields.io/badge/platform-iOS%2026%20%C2%B7%20watchOS%2011-black)]()
[![Swift](https://img.shields.io/badge/Swift-6.0-orange)]()
[![UI](https://img.shields.io/badge/UI-SwiftUI-blue)]()
[![Price](https://img.shields.io/badge/price-free-green)]()

</div>

A modern relaunch of the 2014 color-mixing puzzle. Mix two of three colors to match
the target — but the difficulty rises continuously, the game flips between **additive
(light)** and **subtractive (paint)** mixing mid-run, and the longer you play the more
the music and the stakes intensify.

> Relaunch of the original Tri-Add (bundle `com.cenode.Tri-Add`, App ID `860253889`).
> Legacy Game Center achievements & leaderboards are preserved.

## The Pitch

- **Continuous, linear difficulty.** No levels — a single difficulty value rises smoothly
  as you play, shrinking color steps, tightening distractors, and adding gentle time pressure.
  Colors are always kept perceptibly distinct via a CIE ΔE floor.
- **Two ways to mix.** *Additive* adds light toward white; *subtractive* multiplies pigment
  toward black. The game teaches both.
- **Inversion stages.** Every so often the mix flips additive↔subtractive with an interrupting
  animation, a persistent indicator, and a Light/Dark theme flip so you can't miss it.
- **Earn lives by playing well.** Streaks, perfect mixes, surviving inversions, score
  milestones, and your first play each day all grant lives (start 3, cap 5).
- **Dynamic procedural music.** A layered bed whose intensity scales with difficulty and
  streak, with a major↔minor swap + stinger on every inversion.
- **Turn-based multiplayer.** Co-op (build a shared streak) and competitive (race the same
  seeded puzzles) via Game Center — also playable in **iMessage**.
- **Play with Friends (invite by link).** Host a lobby over the free Tether relay, share a link or
  QR code, and race 10 seeded rounds against friends on any device — Android and desktop
  friends join in their browser, no install. Live scoreboard, host migration, auto-reconnect.
- **Apple Watch.** A simplified mix mode — drag one bubble onto another (or tap two) to pair.
- **Nine languages.** English plus German, Spanish, French, Italian, Japanese, Korean,
  Brazilian Portuguese and Simplified Chinese — every screen of the app, the watch app and
  the iMessage extension (String Catalogs per target; engine copy in `TriAddCore`'s own
  catalog, looked up via `Bundle.module`). UI text passed around as a `String` must go
  through `String(localized:)` or SwiftUI shows it verbatim.
- **Optional packs.** Free to play with every mode; optional one-time packs ($1.99 each, plus one
  free pick of your choice, or every pack with a Player Won subscription) add backdrops and music
  (*Look & Sound*) and fixed 20-puzzle *Challenges*. Nothing changes the colours, scoring or rules,
  and accessibility is never paywalled. See [docs/GAME-PACKS.md](docs/GAME-PACKS.md).
- **No ads. No tracking.**

## Stack

| Layer | Tech |
|---|---|
| Engine | `TriAddCore` — pure Swift SPM package (color math, difficulty, generation, match logic) |
| UI | SwiftUI (iOS + watchOS) |
| Audio | AVAudioEngine — procedural music + synthesized SFX, pre-attached node pool |
| Multiplayer | GameKit `GKTurnBasedMatch`; deterministic seeded rounds |
| Cross-play | TetherKit (`../Tether/swift/TetherKit`, local SPM path) + Cloudflare relay; `TriAdd/CrossPlay/` |
| iMessage | Messages extension reusing the same board + engine |
| Build | XcodeGen (`project.yml`), Swift 6 strict concurrency, Xcode Cloud |
| Store screenshots | `Tools/capture_screenshots.sh` — dedicated simulators, 9 locales × iPhone, iPad, Watch, iMessage iPhone/iPad; framed by Monkr via `../_shared/update-screenshots.sh` |
| Devices | Universal iPhone + iPad (+ watchOS) — iPhone portrait-only; iPad all four orientations, freely resizable (Split View / Stage Manager / windowing) |

## Project Layout

```
TriAddCore/            Pure engine + tests (swift test)
TriAdd/                iOS app: App/, UI/, Game/, Audio/, Store/ (packs, Player Won), Multiplayer/, CrossPlay/, Tutorial/, Resources/
TriAddMessages/        iMessage extension
TriAddWatch/           watchOS app
Shared/                Code shared app↔extension (defaults, payload codec, in-bubble game)
TriAddTests/           App-layer unit tests (store, iMessage anti-cheat/codec/routing, Game Center glue, watch, audio)
TriAddAppUITests/      XCUITest for every app + iMessage screen (iPhone/iPad), in the DEBUG -UITestMode
TriAddWatchUITests/    XCUITest for the watch app
TriAddScreenshotUITests/  App Store iMessage screenshot capture rig (not a test gate)
scripts/, Tools/       Icon generator, screenshot capture, ASC setup
docs/                  Marketing + App Store screenshots (.monkr)
```

## Development

```sh
xcodegen generate                 # regenerate Tri-Add.xcodeproj from project.yml
swift test --package-path TriAddCore   # engine tests
node ../_shared/soren/soren.mjs run Tri-Add   # all QA suites: core, coverage, l10n, ios, watch, ui-ios, ui-ipad, ui-watch
open Tri-Add.xcodeproj
```

UI tests launch the app with `-UITestMode` (DEBUG builds only — compiled out of
Release): an isolated, fixture-seeded defaults domain, fixed game seeds, the round's
solution exposed to the test, Game Center / audio / review prompt stubbed, reduced
motion. `-UITestScene <menu|play|paint|tutorial|results|imessage…>` lands on a screen;
see `Shared/UITestMode.swift`. The `ui-*` Soren suites run on dedicated "Tri-Add UI …"
simulators by UDID.

GitHub runs lint, build, unit, qa and e2e on its Macs (`.github/pipeline.json`). The same stages by hand on a Mac:
`node ../_shared/ci/pipeline/pipeline.mjs run [stage] [--full | --skip-tests]`.

Bundle IDs: `com.cenode.Tri-Add` (app), `…​.messages`, `…​.watchkitapp`.
App Group: `group.com.cenode.Tri-Add`. Team `8ZVSPZYSVF`.

## The Story

Tri-Add started as a late-night idea right after high school — an offhand "what if" one
evening between friends. By the next day it was a whole app. **Austin Buck** and **Blaine
Miller** built the original in about **24 hours**: an idea one night, a shipped game the
next, fueled by friendship and the fun of making something together. **Crystal Buck** gave
it its name.

This version is a **complete, ground-up rebuild more than a decade later** — modern tooling,
modern polish, and a few long-wished-for features to make it more fun — staying faithful to
the spirit of that time and the fun we shared.

## Credits

- Original game: **Austin Buck & Blaine Miller**
- The name "Tri-Add": **Crystal Buck**
- 2026 rebuild: **Blaine Miller**

## License

Tri-Add is free software under the [GNU AGPL, version 3 or later](LICENSE). Copyright (C) Blaine Miller.
The name, icon and artwork are not part of that license: see [TRADEMARKS.md](TRADEMARKS.md).
Third-party parts keep their own licenses: see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
Outside contributions need the [contributor agreement](CLA.md).
