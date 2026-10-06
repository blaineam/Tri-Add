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

export default {
  name: 'Tri-Add',
  suites: {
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
    ios: {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAdd',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      derivedDataPath: DD('ios'),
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

    // NOTE: the `TriAddUITests` scheme (→ TriAddScreenshotUITests) is
    // intentionally NOT declared here. It is an App Store SCREENSHOT CAPTURE
    // RIG: `testCaptureIMessageScene` drives the real Messages app, holds the
    // extension open for an external `simctl io screenshot`, and asserts
    // nothing about correctness. Soren's `run <project>` with no suite names
    // runs EVERY declared suite — there is no "declared but off by default" —
    // so leaving it undeclared is the only way to keep a capture rig from
    // manufacturing release-gate signal. Capture via scripts/ instead.
  },

  release: { requireGreen: ['core', 'coverage', 'l10n', 'ios', 'watch'] },
};
