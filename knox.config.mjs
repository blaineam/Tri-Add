// Knox 🦊 audit config for Tri-Add — a colour-mixing puzzle game for iPhone,
// iPad, and Apple Watch. Resolved by `knox audit Tri-Add`. This file lives WITH
// the repo so the audit surface travels with the code.
//
// Tri-Add has NO backend of its own: no accounts, no credentials, no keys, no
// payment, no telemetry, no network requests. It is a local puzzle game with
// two peer-facing seams bolted on:
//
//   1. The iMessage extension (TriAddMessages), which deserialises a match
//      payload authored by ANOTHER USER — the one genuinely untrusted input.
//   2. Game Center turn-based co-op/competitive matches (same problem, other
//      transport), which are seeded-deterministic: both sides derive the same
//      puzzles from a shared seed, so seed handling is score-integrity-relevant.
//
// Plus one local seam worth a look: an App Group UserDefaults suite shared by
// the app, the Messages extension, and the watch app, and a legacy bundle id
// (com.cenode.Tri-Add) that inherits Game Center achievements/leaderboards from
// the 2014 release.
//
// This is a short threat model on purpose. Tri-Add does not warrant a
// crypto/identity review — it has neither.

export default {
  project: 'Tri-Add',
  root: '.',

  scope: [
    // ── The untrusted-input boundary: a peer-authored MSMessage payload is
    //    base64 → LZFSE-decompressed → JSONDecoded into a match, then rendered
    //    and played inside the bubble.
    'Shared/MatchPayloadCodec.swift',
    'Shared/IMessageMatchBridge.swift',
    'Shared/MultiplayerGameView.swift',
    'Shared/MatchSetupView.swift',
    'TriAddMessages',                  // the extension process itself

    // ── Opponent-authored match state + the seeded determinism the match model
    //    depends on. If the seed or round index arriving from a peer is trusted
    //    without validation, both the fairness guarantee and the generator's
    //    bounds assumptions break.
    'TriAddCore/Sources/TriAddCore/Multiplayer',
    'TriAddCore/Sources/TriAddCore/Random/SeededRNG.swift',
    'TriAdd/Multiplayer',

    // ── Score / lives / progression: what a peer or a local tamperer can move,
    //    and what gets submitted to the legacy Game Center leaderboards.
    'TriAddCore/Sources/TriAddCore/Session',
    'TriAddCore/Sources/TriAddCore/Progression',

    // ── The App Group shared by app + extension + watch, and the entitlements
    //    that grant it. Check the extension and the watch app aren't granted
    //    more than they need.
    'Shared/SharedDefaults.swift',
    'TriAdd/Resources/TriAdd.entitlements',
    'TriAddMessages/TriAddMessages.entitlements',
    'TriAddWatch/TriAddWatch.entitlements',
  ],

  focusAreas: [
    'input-validation',   // peer payload → decoder → game model
    'deserialization',
    'business-logic',     // seed/turn/score integrity vs. a cheating opponent
    'platform',           // App Group, extension sandbox, entitlements
    'privacy',            // no telemetry, no PII — verify that holds
  ],

  threatModel: `
    Tri-Add is a local puzzle game with peer-to-peer multiplayer and NO server
    of its own. There are no accounts, credentials, keys, payment data, or
    network endpoints under the developer's control. Keep the audit inside the
    surfaces that actually exist.

    Attacker capabilities:
      - A MALICIOUS iMESSAGE CORRESPONDENT — the crown-jewel surface. An
        iMessage extension parses a payload authored entirely by another person
        before the user does anything. The attacker controls the whole MSMessage
        URL: non-base64 input, base64 of garbage, an LZFSE stream that expands
        to an enormous size (decompression bomb → memory exhaustion / extension
        jetsam), or JSON decoding to a match with hostile values (negative or
        huge round counts, out-of-range colour/slot indices, NaN/Inf colour
        components that flow into CIE ΔE and SwiftUI colour math, absurd
        strings). What matters: is the decompressed size bounded before
        allocation, are decoded indices and counts validated before they reach
        an array subscript or a colour conversion, and does a failed decode fail
        CLOSED rather than into a half-built match.
      - A MALICIOUS GAME CENTER OPPONENT sending crafted GKTurnBasedMatch data —
        the same deserialisation problem plus seed/turn integrity: can the
        opponent choose a seed that degenerates the puzzle generator (e.g.
        collapsing the ΔE distinctness floor or producing an unsolvable round),
        replay/skip turns, or claim an arbitrary co-op streak or competitive
        score that the local client then submits to a leaderboard.
      - A LOCAL TAMPERER with the unlocked device or the app container editing
        App Group UserDefaults (best score, best level, max difficulty, lives).
        Relevant mainly where a tampered local value is forwarded to Game Center
        or trusted as an invariant by the engine.
      - NOT in scope: a Tri-Add server (there is none), a network MITM (the app
        makes no requests of its own), and Apple's Game Center / iMessage
        infrastructure itself.

    Trust boundaries:
      - The Messages extension process ↔ the sender's payload. Hostile until
        validated.
      - App ↔ Messages extension ↔ watch app, via the "group.com.cenode.Tri-Add"
        UserDefaults suite. All three write to it; consider what one component
        can do to another through that shared state.
      - App ↔ Game Center (opponent-authored match data, legacy achievement and
        leaderboard identifiers inherited from the 2014 com.cenode.Tri-Add
        release).

    Crown jewels (deliberately modest — this is a puzzle game):
      - Availability + memory safety of the iMessage extension when parsing a
        hostile bubble. A crash or OOM there is remotely triggerable by anyone
        who can message the user.
      - Integrity of the seeded-determinism contract that makes competitive
        matches fair, and of anything submitted to the legacy Game Center
        leaderboards.
      - The absence of data exfiltration: the app advertises "no ads, no
        tracking" and must actually send nothing beyond the match payload the
        user chose to send.
  `,

  acceptedRisks: [
    { id: 'accepted.no-payload-encryption', note: 'Match payloads ride in the MSMessage URL as plain base64/LZFSE with no encryption or signature. By design: iMessage already encrypts transport, the content is a puzzle state, and there is no key infrastructure. Do NOT flag "match state is unauthenticated" on its own — flag only where a crafted payload can crash, exhaust memory, corrupt shared state, or escalate beyond the current match.' },
    { id: 'accepted.opponent-can-cheat-own-score', note: 'With no authoritative server, an opponent can misreport their own progress in a peer match; adding a server is out of scope. Report integrity findings only where a peer influences the LOCAL player\'s state, persisted bests, or a Game Center leaderboard submission.' },
    { id: 'accepted.local-defaults-not-tamper-proof', note: 'Best score, best level, max difficulty, and lives live in App Group UserDefaults and are not tamper-proof against the device owner. Self-cheating locally is accepted; laundering a tampered local value into a Game Center leaderboard is NOT.' },
    { id: 'accepted.legacy-bundle-id', note: 'The bundle id com.cenode.Tri-Add and the legacy Game Center achievement/leaderboard identifiers are intentionally carried over from the 2014 release to preserve player history. Do not flag the stale-looking identifier prefix.' },
    { id: 'accepted.no-backend', note: 'Tri-Add ships no server, no accounts, and no telemetry. Findings presupposing a backend, session management, or auth do not apply. If you find code that DOES send data off-device outside Game Center/iMessage, flag it loudly — that would contradict the app\'s stated no-tracking promise.' },
  ],

  contextDocs: ['README.md'],
};
