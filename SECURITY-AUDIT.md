# Security Audit

- **Last audit:** 2026-12-09 (AI-assisted, Claude, iterative loop)
- **Audited commit:** 2066b99 (main at start; fixes on branch `sec-audit-2026-12`)
- **Result:** clean after 2 passes (not built or run: see "Needs QA build"); owner action pending
- **Method:** see AUDIT-PROMPT.md template (checklist + fix-until-clean loop)

## Findings fixed
| # | Severity | Area | Summary | Fix commit |
|---|----------|------|---------|------------|
| 1 | Medium | Input validation (iMessage) | `MatchState` decoded attacker-controlled Ints (rounds, score, streak, turn counter) unclamped; extreme values trap in `MatchEngine`/`IMessageMatchBridge.progress` Int arithmetic, crashing the Messages extension whenever the bubble is opened. Also unbounded result arrays/name length. Now clamped in decode, with tests. | security: clamp decoded match payload |
| 2 | Low | TLS | `TetherRelayURL` accepted any scheme; TetherKit maps http to cleartext ws. Only https is accepted now. | same series |
| 3 | Low | URL schemes | Removed unused, unhandled `triadd://` scheme from Info.plist (no handler; pure hijack surface). | same series |
| 4 | Medium | Integrity (Game Center) | `GameCenterManager.localSlot(in:)` resolved the local slot by display name; an opponent choosing the same name (or a >40-char name, which the new decode clamp truncates) inverted the local board/outcome. Now uses gamePlayerIDs (seed-time rule), name only as fallback. Found by independent rescan. | security: Game Center slot by player id |
| 5 | Low | Input validation (iMessage) | Payload codec had no input-size cap before base64/LZFSE decode; 64 KB cap added. | same |

## Verified OK
- No secrets in tree or full git history (134 commits); ASC key/issuer come from env/`~/.appstoreconnect`, `.gitignore` covers p12/pem/key/provisioning.
- No ATS exceptions, no cleartext endpoints, no custom TLS handling, no WebViews, no Keychain use (no credentials stored), no logging of user data.
- Entitlements minimal (Game Center, one app group). Cross-play wire (`CrossPlayWire`, `RaceScoreboard`) already validates seed, clamps rounds 1...30, caps score, rejects start from non-host.
- iMessage payload decompression is output-bounded; anti-replay bridge present.
- Distribution/ plists and scripts: no secrets, no injection (all vars quoted; env-driven keys).
- No GitHub workflows in repo (Xcode Cloud scripts only).

## Accepted risks (do not re-raise)
- Best score / lives in App Group UserDefaults are not tamper-proof (documented in knox.config.mjs).
- `brew install xcodegen` unpinned in `ci_scripts/ci_post_clone.sh` (Xcode Cloud, build-time only).
- Per-match progress keys accumulate in App Group defaults (local, tiny).

## Owner action required
- `TetherKit` is a local path dependency (`../Tether/swift/TetherKit`); the relay and web lobby (Tether repo) were out of scope here and should get their own audit (origin checks, rate limits, message size limits, lobby auth).
- `MillerKit` is pinned at 1.1.0 (blaineam, same owner); nothing else third party.

## History
| Date | Commit | Passes | Result |
|------|--------|--------|--------|
| 2026-12-09 | 2066b99 | 2 | fixes applied, unverified by build |
| 2026-12-09 | 78e6a08 | 2 (independent rescan) | findings 4-5 fixed; earlier fixes verified (clamps cover real maxima: 750 pts/round, 30 rounds); unverified by build |
