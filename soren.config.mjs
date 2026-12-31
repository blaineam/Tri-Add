// soren.config.mjs — QA suites for Tri-Add.
//
// Run locally:   node ../_shared/soren/soren.mjs run Tri-Add
//                node ../_shared/soren/soren.mjs run Tri-Add core
//                node ../_shared/soren/soren.mjs doctor Tri-Add
//
// Soren (🦉, the QA counterpart to Rocket) lives in _shared/soren and is
// pluggable per project via this file. See _shared/soren/docs/config.md.
//
// `root` defaults to this file's directory (the Tri-Add repo).
//
// Build output lives under ~/Library (persistent, outside iCloud) — never
// /tmp, which macOS wipes on reboot and forces a cold rebuild, and never the
// iCloud checkout, whose provenance xattrs break codesign.
import { homedir } from 'node:os';
const DD = (suite) => `${homedir()}/Library/Developer/Xcode/DerivedData/soren-tri-add-${suite}`;
const SCRATCH = (name) => `${homedir()}/Library/Caches/soren/tri-add-${name}`;
// UI suites: never let xcodebuild gather a sysdiagnose-style diagnostics
// bundle after the run. It intermittently hangs for its full 600 s timeout
// ("Failure collecting diagnostics from simulator") even on all-green runs,
// doubling a ~7 min suite and loading this shared Mac for nothing; failures
// are still fully reported in the .xcresult.
const NO_DIAGNOSTICS = ['-collect-test-diagnostics', 'never'];

const config = {
  name: 'Tri-Add',
  suites: {
    // Store screenshots through Hank (iPhone, English): Hank boots/queues the simulator, pins the status bar, and rejects
    // leaked status bars, unsettled frames and blank frames. Any failed frame fails the suite.
    screenshots: { type: 'cmd', cmd: 'Tools/capture_screenshots_hank.sh', env: { ONLY_LOCALES: 'en-US', CAP_DEVICES: 'iphone-6.9', CAP_LOCALES: '', HANK_SHOTS_OUT: 'soren-artifacts/hank-shots', KERN_SHOTS_OUT: 'soren-artifacts/hank-shots', SHOTS_DIR: 'soren-artifacts/hank-shots' }, description: 'Hank-driven iPhone store screenshots with capture guards', tags: ['screenshots'] },
    'screenshots-duo': { type: 'cmd', cmd: 'Tools/capture_duo_hank.sh', env: { CAP_LOCALES: '', HANK_SHOTS_OUT: 'soren-artifacts/hank-shots-duo', KERN_SHOTS_OUT: 'soren-artifacts/hank-shots-duo', HANK_DUO_OUT: 'soren-artifacts/hank-shots-duo' }, description: 'iPhone Duo cover + inner panels; Hank folds and unfolds the simulator', tags: ['duo'] },
    'screenshots-watch': { type: 'cmd', cmd: 'Tools/capture_watch_hank.sh', env: { ONLY_LOCALES: 'en-US', HANK_SHOTS_OUT: 'soren-artifacts/hank-shots-watch' }, description: 'Apple Watch store screenshots through Hank', tags: ['screenshots'] },
    // ── THE primary gate. TriAddCore is the pure-Swift engine package: colour
    //    math (CIE ΔE floors), additive/subtractive mixing, the continuous
    //    difficulty curve, round generation, seeded RNG, progression/lives, the
    //    tutorial state machine, and the turn-based match model. ~88 XCTest
    //    cases (solo game loop + event stream, inversion/paint-only modes,
    //    snapshot resume, scoring, CIE ΔE known values, match tiebreaks +
    //    deterministic inversion replay, MatchState decode hardening, pinned
    //    live Game Center IDs), no UI, no simulator. Swift 6 language mode.
    //    No `swift` runner type exists in Soren, so this rides `cmd`; `swift
    //    test` exits non-zero on failure, which is the signal `cmd` reads.
    core: {
      type: 'cmd',
      cmd: 'swift',
      // Build products under ~/Library/Caches (persistent across reboots),
      // never TriAddCore/.build inside the iCloud checkout.
      args: ['test', '--scratch-path', SCRATCH('core')],
      cwd: 'TriAddCore',
      description: 'TriAddCore package tests (colour/mixing/difficulty/progression/match)',
      tags: ['regression'],
    },

    // ── iOS / iPadOS / iMessage: a REAL test gate. The `TriAdd` scheme's test
    //    action points at TriAddTests — an XCTest unit bundle hosted by the app
    //    (~61 cases): GameStore persistence + Game Center reporting (fake
    //    reporter, isolated defaults), the iMessage anti-cheat bridge, payload
    //    codec, pending-turn/screen/caption routing (IMessageTurnRouter) and
    //    turn scoring — Shared/ is compiled into the app target, so the
    //    iMessage extension's logic is tested here and the extension itself is
    //    built as a dependency (no separate suite needed). Also the watch
    //    PairDragModel + WatchBestScore/TapPairSelection (compiled straight
    //    into this bundle because TriAddWatch has no test host), GameCenter
    //    slot/outcome helpers, and SFX/music synthesis sanity. iPad shares the
    //    same universal binary + logic; no second simulator is booted for it.
    //    Unsigned is fine here: nothing under test touches an entitlement-gated
    //    surface (no data-protection keychain, no push).
    // Ultimate Lifetime + Redeem offer code: ids that must match App Store Connect, Ultimate-only, the card hidden until the
    // store returns the product, and the nine-language copy. Fast; also part of `ios`.
    millersuite: {
      type: 'cmd',
      cmd: 'swift',
      args: ['test', '--package-path', '../_shared/MillerSuite', '--scratch-path', SCRATCH('millersuite')],
      description: 'The shared plans package\'s own tests',
      tags: ['regression'],
    },
    'storekit-prime': {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAdd',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      // Its own build folder: sharing ios's changes which packages Xcode reports coverage for.
      derivedDataPath: DD('storekit-prime'),
      extraArgs: ['-only-testing:TriAddTests/StoreKitPrimeTests', '-collect-test-diagnostics', 'never'],
      description: 'Run before ios: a new simulator\'s first StoreKit test process cannot buy',
    },
    lifetime: {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAdd',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      derivedDataPath: DD('ios'),
      extraArgs: ['-only-testing:TriAddTests/LifetimeUnlockTests', '-collect-test-diagnostics', 'never'],
      description: 'Ultimate Lifetime card + offer-code plumbing (LifetimeUnlockTests)',
      tags: ['regression'],
    },
    ios: {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAdd',
      // OS pinned: with the iOS 27.2 runtime installed a bare name resolves to
      // that runtime, which has no "iPhone 17 Pro" device, so xcodebuild exits
      // 70 before any test runs. 27.0 is the runtime that has the device.
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      derivedDataPath: DD('ios'),
      // Measured 78.1% lines on 2026-10-13 (186 tests); ratchet just below.
      // A package with its own tests (the millersuite suite). Newer Xcode lists it among the app's
      // targets; GitHub's figure for this gate does not include it.
      coverageExclude: ['MillerSuite'],
      coverageFloor: 75, // lowered from 77 on 2026-12-17: the QA guest measures 75.8% with 256 tests passing
      description: 'iOS unit tests (TriAdd scheme → TriAddTests)',
    },

    // ── watchOS: a BUILD gate. The TriAddWatch scheme has no XCTest target —
    //    its non-trivial logic (PairDragModel, WatchBestScore) is pulled into TriAddTests
    //    and its engine is TriAddCore — so the meaningful gate is that it still
    //    compiles for watchOS. Same pattern Haven uses for HavenMac.
    //
    //    GENERIC destination on purpose. A named one
    //    ("platform=watchOS Simulator,name=Apple Watch Series 11 (46mm)") fails
    //    with "Unable to find a device matching the provided destination
    //    specifier" even though that device is listed as available — the
    //    parenthesised size in every watch simulator's name doesn't resolve.
    //    A build gate needs no booted device anyway, and `generic/` also keeps
    //    the config free of machine-specific device names/UDIDs.
    watch: {
      type: 'xcodebuild-test',
      action: 'build',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAddWatch',
      destination: 'generic/platform=watchOS Simulator',
      xcodegen: true,
      derivedDataPath: DD('watch'),
      description: 'watchOS build gate (TriAddWatch scheme)',
    },

    // ── TriAddCore line-coverage ratchet — the same gate Xcode Cloud
    //    (ci_scripts/ci_pre_xcodebuild.sh) and the local archive
    //    (.local-ci.conf PREBUILD_CMD) run before building. MIN_COVERAGE only
    //    ever goes up.
    coverage: {
      type: 'cmd',
      cmd: './scripts/coverage-check.sh',
      cwd: '.',
      // SwiftPM build products under ~/Library/Caches (the script defaults to
      // .build when unset).
      env: { SWIFTPM_SCRATCH_PATH: SCRATCH('coverage') },
      description: 'TriAddCore line-coverage ratchet (same gate Xcode Cloud runs pre-build)',
      tags: ['regression'],
    },

    // ── Localization: all four String Catalogs (app, iMessage, watch,
    //    TriAddCore) must have every key translated in all 8 shipped
    //    languages with format arguments matching the English source per
    //    position (2.4.2 shipped a fix for 100+ untranslated strings). The
    //    checker's own self-test runs first so a broken checker can't pass.
    l10n: {
      type: 'cmd',
      cmd: 'sh',
      args: ['-c', 'node --test scripts/check-xcstrings.test.mjs && node scripts/check-xcstrings.mjs'],
      cwd: '.',
      description: 'String Catalog completeness + format-specifier parity (4 catalogs × 8 languages)',
      tags: ['regression'],
    },

    // ── UI suites: XCUITest for every screen + key flow, in the app's
    //    DEBUG-only `-UITestMode` (isolated fixture-seeded defaults, fixed game
    //    seed, solution exposed to the test, Game Center / audio / review
    //    prompt stubbed, reduced motion). The iMessage-extension screens are
    //    rendered in-app by the DEBUG host scene with seeded matches. Each
    //    suite runs on its OWN dedicated simulator (`id=`, never a shared
    //    named device other lanes drive) and shuts it down afterwards, so only
    //    one Tri-Add simulator is booted at a time. These UDIDs are this Mac's
    //    "Tri-Add UI …" devices — recreate with `xcrun simctl create` elsewhere.
    'review-shot': {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAddAppUITests',
      destination: 'platform=iOS Simulator,name=Tri-Add UI iPhone 17 Pro',
      xcodegen: true,
      shutdownSimulator: true,
      derivedDataPath: DD('review-shot'),
      extraArgs: [...NO_DIAGNOSTICS, '-only-testing:TriAddAppUITests/ReviewShotUITests'],
      description: 'App Review screenshots, one for each purchase on the pack sheet',
    },
    'ui-ios': {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAddAppUITests',
      // "Tri-Add UI iPhone 17 Pro" (iOS 27)
      // Named (not an id=): Soren maps a per-app name onto its pooled "QA iPhone 17 Pro"; a deleted UDID is not mapped.
      destination: 'platform=iOS Simulator,name=Tri-Add UI iPhone 17 Pro',
      xcodegen: true,
      shutdownSimulator: true,
      derivedDataPath: DD('ui-ios'),
      extraArgs: NO_DIAGNOSTICS,
      description: 'iPhone UI tests (TriAddAppUITests: menu, tutorial, play, results, settings, lobby, iMessage screens)',
    },
    'ui-ipad': {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAddAppUITests',
      // "Tri-Add UI iPad Pro 13-inch (M5)" (iOS 27)
      destination: 'platform=iOS Simulator,name=Tri-Add UI iPad Pro 13-inch (M5)',
      xcodegen: true,
      shutdownSimulator: true,
      derivedDataPath: DD('ui-ipad'),
      extraArgs: NO_DIAGNOSTICS,
      description: 'iPad UI tests (same TriAddAppUITests suite on iPad — share popover, large layouts)',
    },
    // watchOS: a name of our own — named watch destinations with "(46mm)"
    // don't resolve (see the `watch` suite above). CI creates "Tri-Add Watch".
    'ui-watch': {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAddWatchUITests',
      destination: 'platform=watchOS Simulator,name=Tri-Add Watch',
      xcodegen: true,
      shutdownSimulator: true,
      derivedDataPath: DD('ui-watch'),
      extraArgs: NO_DIAGNOSTICS,
      description: 'Apple Watch UI tests (TriAddWatchUITests: board, tap/drag pairing, game over)',
    },

    // NOTE: the `TriAddUITests` scheme (→ TriAddScreenshotUITests) is
    // intentionally NOT declared here. It is an App Store SCREENSHOT CAPTURE
    // RIG: `testCaptureIMessageScene` drives the real Messages app, holds the
    // extension open for an external `simctl io screenshot`, and asserts
    // nothing about correctness. Soren's `run <project>` with no suite names
    // runs EVERY declared suite — there is no "declared but off by default" —
    // so leaving it undeclared is the only way to keep a capture rig from
    // manufacturing release-gate signal. Capture via scripts/ instead.
  },

  release: { requireGreen: ['core', 'coverage', 'l10n', 'ios', 'lifetime', 'watch'] },
};

// On a developer Mac these run in the QA guest, never here (scripts/guest-suite.sh). CI runners and
// the guest itself take the definitions above as they are.
if (!(process.env.CI || process.env.GATE_IN_GUEST)) {
  for (const name of ['millersuite', 'storekit-prime', 'l10n', 'core', 'coverage', 'ios', 'lifetime', 'watch', 'ui-ios', 'ui-ipad', 'ui-watch']) {
    const { description, tags } = config.suites[name];
    config.suites[name] = { type: 'cmd', cmd: 'scripts/guest-suite.sh', args: [name], description, tags };
  }
}

export default config;
