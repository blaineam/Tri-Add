# Changelog

All notable changes to Tri-Add are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## 2.5.2 (33)

### Security

- Refunded Suite plans and Ultimate Lifetime purchases stop unlocking, and purchases are checked more strictly (Apple's own signing marks are required).
- The app ships Apple's privacy manifest.

## 2.5.2 (32)

- A gem button for packs and plans in the main menu's top corner; a small gray outline once you have bought anything, including Tri-Add itself when it was paid.
- The pack screen no longer spins forever when the App Store does not answer: it says so and offers to try again.
- A new pack screen: pictures of each look and challenge pack, the price and renewal terms always in view, and Player Won and Ultimate below the packs. Tapping a locked look or challenge opens the screen on that pack.
- The free trial is only mentioned to people the App Store says can still have it.
- Ultimate Lifetime and Suite purchases made in TestFlight or by App Review now unlock (release builds accept Apple's sandbox only when installed from there).
- Suite purchases are shared with the owner's other apps the standard way (MillerSuite 1.1.0): both shared keychain groups and your private iCloud database, so a purchase can reach your other devices. A Mac TestFlight or App Review purchase now counts too.
- A refunded Ultimate Lifetime stops unlocking in the other apps as well.
- The optional-support note now ends "the app keeps working either way", in all nine languages.

## [Unreleased]

### Fixed
- Paywall support note no longer says "in his spare time" (matches the shared wording); the sellable-product test counts the Ultimate Lifetime id.

### Added
- App Review screenshot of the Ultimate Lifetime purchase is captured by a Soren suite (`review-shot`) from a StoreKit configuration or the DEBUG capture scene, and attached to the product in App Store Connect.
- Ultimate Lifetime and offer codes in the Player Won sheet: when the store returns the one-time Ultimate Lifetime product, a card offers it (one payment, no subscription, unlocks every app and game in the Miller Suite and Player Won), and a Redeem offer code button opens Apple's own sheet so a gifted code can be claimed. Nothing changes for anyone who does not use them; the lifetime card stays hidden until the product exists in the store.

## [2.5.0] - 2026-12-12

### Added

- **Optional packs (one-time, $1.99 each).** Tri-Add is free to play with every mode, the classic
  look and every accessibility feature, and gains optional extras that never change a puzzle's
  colours, the scoring or the rules:
  - **Look & Sound** (Settings): *Neon Night*, *Pastel Dream*, *Earth Tones* and *Retro CRT*, each a
    drifting-backdrop palette plus its own generated soundtrack (tempo, key, scale, chords, timbre).
    The free classic look and synthwave soundtrack are unchanged, bit for bit.
  - **Challenges** (a new button on the menu): *Hairline*, *Painter's Trial* and *Inversion Gauntlet*,
    fixed sets of 20 puzzles that are the same for everyone, with no lives (a miss costs the round,
    never the run), 1 to 3 stars and a personal best. They do not touch the leaderboards.
  - **One free pack**: every player may keep any one pack free, once (kept in the Keychain and iCloud
    key-value store, so it survives a reinstall and follows you to your other devices; it can't be
    changed afterwards).
  - **Player Won** (subscription, via the shared `MillerSuite` package): unlocks every pack while
    subscribed; packs you bought or kept free stay yours if you cancel. Sold as the game tiers
    (`SuiteProductID.sellable(in: .game)`); it is also honoured when bought in another Player Won game.
  - Every purchase screen carries the optional-support note in all nine languages, and has Restore
    Purchases. Multiplayer is untouched: versus, co-op, iMessage and Play with Friends need no pack
    and never ask an invited player to buy anything.
  - New code: `TriAdd/Store/` (`GamePack`, `PackAccess`, `PackStore`, `PackClaim`, `PlayerWon`),
    `TriAddCore` `Challenge` engine, `MusicStyle`. Covered by `ChallengeTests`, `PackAccessTests`,
    `PackStoreTests` (incl. Player Won with signed test JWS), `PackClaimTests`, `MusicStyleTests` and
    `PacksUITests`. Details and the release checklist: [docs/GAME-PACKS.md](docs/GAME-PACKS.md).

### Changed

- **Free to play.** Tri-Add is now a free download; the optional packs and the Player Won
  subscription are the only paid features, and the store copy labels them as such.

### Fixed

- **App Review 3.1.2.** The App Store description links Apple's standard Terms of Use (EULA) in every
  localization, and the pack store footer links the Terms of Use and Privacy Policy beside the
  subscriptions.
- **Free-trial terms are stated up front.** Under the subscribe button the paywall now says how long
  the trial lasts, what is billed after it (from the StoreKit price) and that the plan renews
  automatically until cancelled in Apple Account settings.

## [2.4.6] - 2026-12-09

### Security

- **Hostile iMessage bubbles can no longer crash the extension.** Match payloads are
  attacker-controlled; decoded counters (rounds, scores, streaks, turn counter), result
  arrays, names and the originator id are now clamped on decode, so out-of-range values
  can't reach unchecked integer arithmetic in `MatchEngine`.
- **Cross-play relay URL must be https.** TetherKit maps `http` to cleartext `ws`, so a
  non-https `TetherRelayURL` now falls back to the public relay.
- Removed the unused, unhandled `triadd://` URL scheme registration.
- Added `SECURITY-AUDIT.md`.
- **Game Center slot no longer follows the display name.** The local player's slot (board,
  turn, won/lost outcome) was resolved by display name, so an opponent with an identical
  name could invert it; it now uses the same gamePlayerID rule as match seeding (name is
  only a fallback, and is compared after the 40-character decode truncation).
- iMessage payloads over 64 KB are rejected before base64 / LZFSE decoding.

### Added

- **Play with Friends — invite by link.** A new menu entry hosts a lobby over the free
  Tether relay (`tether-relay.wemiller.workers.dev`). Share the link or QR code and a
  friend on any device (Android included) joins in their browser with no install, then
  everyone races the same 10 seeded rounds with a live scoreboard. Handles disconnects
  (auto-reconnect that keeps your progress), host migration (lowest id), and shows a
  clear offline screen — the rest of the app stays offline-capable. Game Center and
  iMessage multiplayer are unchanged. Built on the new local `TetherKit` package
  (`project.yml`); rounds come from the app's Swift `MatchEngine`, which is bit-identical
  to the Rust core the web guests run. Strings localized in all nine languages. Covered
  by `CrossPlayTests` (wire codec, scoreboard, scoring).

## [2.4.4] - 2026-11-06

No more crash when the audio output changes while Tri-Add is in the background.

### Fixed

- **Crash on an audio configuration change with no output hardware.**
  Found through Ridgeshot's 1.3.6 crash report; Tri-Add carries the same audio code. When the audio engine's
  configuration changed while the app was backgrounded or mid route change
  (headphones, AirPlay, a display with audio), the output node reported a
  0 Hz / 0-channel format and the SFX player pool was reconnected with it —
  `AVAudioEngine.connect` raises an uncatchable
  `IsFormatSampleRateAndChannelCountValid` exception on such a format, so the
  app aborted. The SFX pool, the procedural music player and the iMessage SFX
  pool now check the format first (`AVAudioFormat.isUsableForConnection`),
  leave the audio graph alone while it is unusable, and rebuild on the next
  sound or the next foreground. Covered by `AudioManagerTests`.

- **Sound effects going silent after the audio output's sample rate changed.**
  The pre-synthesised SFX buffers stayed at the launch-time rate, so after a
  route change to a different rate every cached buffer failed the player's
  format check and was dropped. The cache is now re-synthesised whenever the
  pool reconnects at a new rate (the iMessage SFX pool too). Covered by
  `AudioManagerTests`.

## [2.4.3] - 2026-10-14

Optimized for iPhone Duo.

### Added

- **Optimized for iPhone Duo.** Wide-canvas layouts for the opened Duo, plus
  iPhone Duo App Store screenshots in all nine listing languages.

### Fixed

- **Light Mixing tutorial demo looked already solved.** The three bubbles were
  sized at a fixed 104pt, so on the small tutorial card they sat inside the
  Liquid Glass merge distance and rendered as one connected blob before any
  drag. The board now derives the bubble size and triangle spread from its own
  container (phone, iPad, Duo folded and opened), keeping the bubbles separate
  at rest; they only connect when dragged together. The tutorial card is also
  capped in size on large canvases.

## [2.4.2] — 2026-09-23

Every screen in every language.

### Fixed

- **English left over in translated builds.** More than 100 pieces of UI text were
  passed around as plain `String`s, which SwiftUI shows verbatim, so they never
  reached the String Catalogs: the main-menu buttons (Play, Paint Mode, How to
  Play), the in-game banners (Perfect!, Missed, lives left, Flipped!), the
  results pills, the swatch labels, the Settings credits, story and achievement
  list, the Versus & Co-op HUD and results, the Game Center lobby, and the
  iMessage setup, results and bubble art. They are now localized in all eight
  languages (app, iMessage and TriAddCore catalogs); achievements show
  `Achievement.localizedTitle` / `localizedDetail`.

### Changed

- **App Store screenshots re-shot per language on every device.** iPhone, iPad,
  Apple Watch, iMessage iPhone and iMessage iPad now each have a set in all nine
  listing languages, taken on dedicated simulators with the system language set
  to match, a pinned 9:41 status bar and no stray back-links. The legacy 3.5"
  and 4" iPhone sets (English-only art from the original release) are gone; the
  App Store scales the 6.5" set down instead.
- `Tools/capture_screenshots.sh` rewritten around that (plus a watch
  clock-face check, `Tools/watch_check.swift`); the iMessage UI test now opens
  the simulator's sample thread and finds the apps button by position, since its
  label is localized.

## [2.4.1] — 2026-09-01

Maintenance release: refreshed, fully localized App Store screenshots across all eight additional languages, and small under-the-hood refinements.

## [2.4.0] — Unreleased

Localization, MillerKit, and the App Review resubmission.

### Added

- **In-app localization.** String Catalogs in the Big 8 (de, es, fr, it, ja,
  ko, pt-BR, zh-Hans) for every target — app, watch, and iMessage — plus
  localized App Store metadata and `whats_new`.
- **MillerKit.** Rating CTA in Settings (`LoveThisAppSection`), an automatic
  review prompt on a new personal best (never on game over), and a real
  About section read from the app bundle.

### Changed

- **watchOS app icon background lightened — watch only.** App Review rejected
  2.4.0 (build 8) under Guideline 4 because the `#121218` field reads as black
  on the Watch Home Screen; the HIG for watchOS icons says "Avoid using black
  for your icon's background. Lighten a black background so the icon doesn't
  blend into the display background." The watch icon now sits on a neutral
  `#3A3A42` (`WATCH_BG` in `scripts/generate-icon.py`, rim ≈ 27% luminance
  vs. 11% before). The iOS and iMessage icons are byte-identical to before.
  Build 9.

### Notes

- **Builds.** Build 6 was a local archive rejected with ITMS-90111 (beta
  toolchain); builds 7 and 8 were cut by Xcode Cloud on push to main (the
  build number is the Xcode Cloud run number), and build 9 follows the same
  path. `CURRENT_PROJECT_VERSION` in project.yml tracks it for local builds.

## [2.3.0] — 2026-06-11

OS 26 adoption pass.

### Added

- **Code-coverage gate.** `scripts/coverage-check.sh` runs the hermetic
  TriAddCore suite (`swift test --enable-code-coverage`) and fails CI if
  Sources line coverage drops below 86% (measured 87.0%; ratchet -- raise
  as coverage grows, never lower). Wired into `.local-ci.conf`
  (`PREBUILD_CMD`, after xcodegen) and Xcode Cloud
  (`ci_scripts/ci_pre_xcodebuild.sh`). The SwiftUI app/watch/iMessage
  shells are excluded by construction (all game logic lives in
  TriAddCore).
- **Tutorial/progression/match-state tests.** 5 hermetic tests covering
  the deterministic tutorial script (every demo round's advertised
  solution actually solves it), life-gain celebration copy, MixMode
  presentation + inversion involution, the full achievement-unlock state
  machine (incl. legacy vendor-id registry integrity and the 7-day
  Constant Color run), and MatchState's legacy-payload decoding defaults
  (TutorialStep and FeedbackEvent 0% -> 100%; package 71.1% -> 87.0%).

- **Watch App Store screenshots.** The watch app gained the same gated
  screenshot flow as the phone (`WatchScreenshotMode`, launch args
  `-screensBoard` / `-screensDrag` / `-screensGameOver`): a fixed-seed Level-7
  demo board, the drag-to-pair gesture staged mid-hover, and the game-over
  card. `Tools/capture_screenshots.sh watch` captures them on the Apple Watch
  Series 11 46mm simulator (native 416x496 — the ASC `APP_WATCH_SERIES_10`
  size) into `screenshots/watch-46mm/`, and the new
  `docs/appstore-screenshots/TriAdd-watch.monkr` (jet-black Series 11 frame on
  the Tri-Add Spectrum gradient) frames them via the shared Monkr pipeline.
  The capture script now also mutes the Mac for the capture windows only and
  restores the previous mute state on exit.
- **Watch: drag-to-pair.** Drag one bubble onto another to mix the pair — the
  dot follows your finger (lifted and slightly enlarged), the drop target
  glows green as you hover, and releasing snaps the dot home and submits.
  Releasing over nothing springs the dot back. Hit-testing is deliberately
  forgiving (bubble radius + 12 pt slop, nearest-center wins) for 40–45 mm
  screens. Haptics: `.click` when the hover target is acquired or switches,
  `.success`/`.failure` on submit, same as tap. Tap-to-pair still works
  exactly as before (the drag needs 8 pt of movement before it claims the
  touch), so one-handed and assistive use is unchanged. The gesture's state
  machine lives in `PairDragModel` (pure CoreGraphics), unit-tested from the
  iOS test bundle.

### Fixed

- **`TriAddTests` could never run.** XcodeGen derives `TEST_HOST` from the
  target name (`TriAdd`) while the app's `PRODUCT_NAME` is `Tri-Add`, so the
  test host path never resolved and `xcodebuild test` failed before launching.
  `TEST_HOST`/`BUNDLE_LOADER` are now set explicitly; the suite runs green.

### Notes

- **PermissionKit not needed: no custom communication surface.** Multiplayer
  matchmaking is the system `GKTurnBasedMatchmakerViewController` and the
  iMessage extension only rides existing conversations — there is no in-app
  chat or custom invite UI to gate behind parental approval.
- **Liquid Glass**: no `UIDesignRequiresCompatibility` opt-out has ever been
  set; the app adopts the system appearance as built with the 26 SDK.
- **Age rating**: content audit (solo, walkthrough, co-op/competitive
  turn-based, iMessage, watch tap-to-mix) found nothing age-sensitive — no
  Declared Age Range gate required.

## [2.2.0] — 2026-06-10

### Added

- **iPad landscape support.** The iPad build now supports all four
  orientations (`UISupportedInterfaceOrientations~ipad`); previously iPad was
  locked to portrait like iPhone. Verified on the iPad Pro 13" simulator
  (onboarding, Level board, corner color wells all lay out correctly).
  iPhone remains portrait-only.
- **iPad free resizing.** Dropped `UIRequiresFullScreen` so the window
  resizes freely in Split View / Stage Manager / iPadOS 26 windowing; the
  mix board's width cap keeps bubbles reachable at any window size.
- **Real achievement badge art in Settings.** The achievements list now
  renders each badge with its actual Game Center artwork design (symbol on
  brand gradient, mirrored from `scripts/achievement-art.swift`) instead of
  one repeated SF symbol; locked badges show desaturated with a lock.
- **Main menu scrolls in short windows.** At the smallest iPadOS window
  sizes the menu fell back to clipping; it now scrolls (`ViewThatFits`).

### Changed

- **Walkthrough auto-advances.** Read-only slides move on by themselves after
  a reading-time delay (scaled to text length, 4–8s). Practice slides show no
  Continue button at all — a correct mix celebrates, flashes a "Nice!"
  affirmation, and flows to the next slide ~1.2s later. Read-only slides keep
  their button as an instant skip, and VoiceOver users get explicit Continue
  buttons everywhere (auto-advance disabled).
- **Bubble triangle no longer spans the full iPad display.** The mix-board
  triangle is now capped at half the board width (with a 500pt floor) so the
  color bubbles stay within comfortable reach on iPad; iPhone and small
  resized windows keep using the full width.

### Infrastructure

- **Strip-xattrs build phase now runs on every build**
  (`basedOnDependencyAnalysis: false`). The previous stamp-file output let
  Xcode skip the phase on incremental builds while iCloud re-tagged files
  with `com.apple.provenance`, failing codesign with "resource fork, Finder
  information, or similar detritus not allowed".

## [2.1.0] — 2026-06-06

### Added

- **Paint-only mode** with a dedicated `triadd.paint.score` leaderboard.
- **Multiplayer rematch** (accept/decline) including Game Center rematch, plus
  animated win/lose game-over with Game Center display names.

### Fixed

- **Board freeze after round 1** and dead button hit-boxes (build 2).
- **Inversion theme forcing** now resolves the opposite of the true system
  scheme in `RootView`, with a gentle cross-dissolve for the theme flip.
- **Inversion frequency** tuned down.

## [2.0.0] — 2026-06-04

A complete, modern rebuild of the original 2014 Tri-Add (Objective-C) in Swift 6 / SwiftUI,
relaunched in place on the existing App Store record (`com.cenode.Tri-Add`).

### Added
- **Continuous linear difficulty** replacing discrete levels — drives color granularity,
  distractor closeness, and soft time pressure, with a CIE ΔE floor keeping colors distinct.
- **Additive *and* subtractive** mixing modes.
- **Inversion stages** that flip mixing mid-run with an interrupting animation, a persistent
  mode indicator, and a Light/Dark appearance flip (otherwise respects the system setting).
- **Earnable extra lives** (streaks, perfect mixes, surviving inversions, score milestones,
  first play of day; start 3, cap 5).
- **Interrupting success/failure celebration animations.**
- **Dynamic procedural music** scaling with difficulty + streak, shifting on inversion.
- **Interactive walkthrough** replacing the old guide video.
- **Expanded Game Center**: legacy achievements/leaderboards preserved + new ones
  (subtractive, inversion, difficulty, multiplayer) and new leaderboards.
- **Turn-based co-op + competitive** multiplayer via GameKit.
- **iMessage extension** for in-bubble turn-based play.
- **Apple Watch app** (simplified tap-to-mix).
- No ads, no tracking.

### Changed
- Rebuilt as a first-class citizen: XcodeGen, Swift 6 strict concurrency, SPM core package,
  Xcode Cloud, shared local-CI + Monkr screenshot pipeline.

### Gameplay & polish pass
- **Infinite levels** are now the headline metric (reported to the legacy Rankings
  leaderboard); the difficulty gauge was removed (difficulty stays behind the scenes) and
  the ramp slowed.
- **Hard per-round timer** with a countdown ring — run out of time and you lose a life.
- **2-preview budget** per round so you can't brute-force every pair before the clock runs out.
- **Anti-cheat pause** that hides the board + target and freezes the clock.
- **Richer effects**: particle bursts/confetti/sparks, screen flashes, and shakes replace the
  plain result card.
- **New symmetric logo** showing only the mixed intersection regions (yellow/cyan/magenta +
  white center), used for the app icon, iMessage icon, watch icon, and in-app mark.
- **Redesigned interactive walkthrough** (gradient headlines, progress pips, the mark, glow CTA).
- New achievement badge art uploaded for the `triadd.*` achievements.
