# Changelog

All notable changes to Tri-Add are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
