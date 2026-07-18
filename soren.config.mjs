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
export default {
  name: 'Tri-Add',
  suites: {
    // ── THE primary gate. TriAddCore is the pure-Swift engine package: colour
    //    math (CIE ΔE floors), additive/subtractive mixing, the continuous
    //    difficulty curve, round generation, seeded RNG, progression/lives, the
    //    tutorial state machine, and the turn-based match model. 29 XCTest
    //    cases, no UI, no simulator. Swift 6 language mode.
    //    No `swift` runner type exists in Soren, so this rides `cmd`; `swift
    //    test` exits non-zero on failure, which is the signal `cmd` reads.
    core: {
      type: 'cmd',
      cmd: 'swift',
      args: ['test'],
      cwd: 'TriAddCore',
      description: 'TriAddCore package tests (colour/mixing/difficulty/progression/match)',
      tags: ['regression'],
    },

    // ── iOS: a REAL test gate. Unlike Pinline and Zap, the `TriAdd` scheme's
    //    test action points at TriAddTests — an actual XCTest unit bundle
    //    hosted by the app, covering app-layer smoke plus the watch
    //    PairDragModel drag-to-pair state machine (compiled straight into this
    //    bundle because TriAddWatch has no test host of its own).
    //    Unsigned is fine here: nothing under test touches an entitlement-gated
    //    surface (no data-protection keychain, no push).
    ios: {
      type: 'xcodebuild-test',
      project: 'Tri-Add.xcodeproj',
      scheme: 'TriAdd',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro',
      xcodegen: true,
      description: 'iOS unit tests (TriAdd scheme → TriAddTests)',
    },

    // ── watchOS: a BUILD gate. The TriAddWatch scheme has no XCTest target —
    //    its only non-trivial logic (PairDragModel) is pulled into TriAddTests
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
      description: 'watchOS build gate (TriAddWatch scheme)',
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

  release: { requireGreen: ['core', 'ios', 'watch'] },
};
