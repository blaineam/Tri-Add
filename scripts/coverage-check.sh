#!/usr/bin/env bash
#
# Tri-Add app-logic coverage gate (ratchet).
#
# Runs the hermetic TriAddCore unit suite (`swift test --enable-code-coverage`
# — all of Tri-Add's color-mixing/round/scoring/progression/multiplayer logic
# lives in the TriAddCore SPM package; the app, watch, and iMessage targets
# are SwiftUI shells over it) and FAILS (exit 1) if Sources line coverage
# drops below MIN_COVERAGE. Raise MIN_COVERAGE as coverage grows; never
# lower it.
#
# APP-LOGIC coverage = covered/executable lines over Sources/TriAddCore only.
# Exclusions are explicit by design — never silent:
#   - Tests/ sources and the SwiftPM-generated test runner (everything not
#     under Sources/ in the llvm-cov export)
#   - the app targets themselves (TriAdd/, TriAddWatch/, TriAddMessages/,
#     Shared/): SwiftUI view bodies + GameKit/Messages glue, not
#     unit-testable logic — tracked as future work, not silently averaged in
# Note: the suite runs on the macOS host toolchain, so any iOS-only-gated
# source would be invisible here (none exist today; revisit if #if os(iOS)
# files appear in TriAddCore).
#
# Env:
#   MIN_COVERAGE   gate threshold, integer percent (default: ratchet below)
#   SWIFTPM_SCRATCH_PATH  optional SwiftPM --scratch-path (default: TriAddCore/.build)

set -euo pipefail

# ── The ratchet. Only raise, never lower. ──
# Measured 87.0% Sources coverage on 2026-06-11 (after tutorial/progression/
# match-state tests lifted TutorialStep + FeedbackEvent from 0%).
# Measured 95.8% on 2026-10-04 after the GameSession / MatchEngine / scoring /
# colour-math / lives coverage pass — ratcheted to 95. 99.9% on 2026-10-13 after
# RoundGenerator branch tests (fallback board / relaxation) — ratcheted to 99.
MIN_COVERAGE="${MIN_COVERAGE:-99}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG="$ROOT/TriAddCore"

echo "=== Tri-Add (TriAddCore) coverage gate (min ${MIN_COVERAGE}%) ==="

cd "$PKG"
SCRATCH_ARGS=()
if [ -n "${SWIFTPM_SCRATCH_PATH:-}" ]; then SCRATCH_ARGS=(--scratch-path "$SWIFTPM_SCRATCH_PATH"); fi
LOG="/tmp/triaddcore-coverage-$$.log"
if ! swift test ${SCRATCH_ARGS[@]+"${SCRATCH_ARGS[@]}"} --enable-code-coverage > "$LOG" 2>&1; then
    echo "  UNIT TESTS FAILED — log: $LOG"
    tail -30 "$LOG"
    exit 1
fi
echo "  unit suite passed."

COV_JSON="$(swift test ${SCRATCH_ARGS[@]+"${SCRATCH_ARGS[@]}"} --show-codecov-path 2>/dev/null)"
if [ ! -f "$COV_JSON" ]; then
    echo "  coverage JSON not found at: $COV_JSON"
    exit 1
fi

python3 - "$MIN_COVERAGE" "$COV_JSON" << 'PYEOF'
import json, sys
min_cov = float(sys.argv[1])
d = json.load(open(sys.argv[2]))
files = [f for f in d["data"][0]["files"] if "/Sources/" in f["filename"]]
cov = sum(f["summary"]["lines"]["covered"] for f in files)
ex = sum(f["summary"]["lines"]["count"] for f in files)
pct = 100.0 * cov / ex if ex else 0.0
print(f"  Sources line coverage: {pct:.2f}% ({cov}/{ex} lines, {len(files)} files)")
if pct < min_cov:
    print(f"  FAIL: below MIN_COVERAGE={min_cov:.0f}%")
    worst = sorted(files, key=lambda f: f["summary"]["lines"]["percent"])[:8]
    for f in worst:
        print(f"    {f['summary']['lines']['percent']:5.1f}%  {f['filename'].rsplit('/',1)[-1]}")
    sys.exit(1)
print(f"  OK: >= MIN_COVERAGE={min_cov:.0f}%")
PYEOF

rm -f "$LOG"
echo "=== coverage gate passed ==="
