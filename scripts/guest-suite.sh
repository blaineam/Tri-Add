#!/usr/bin/env bash
#
# One soren suite of this repo in the QA guest. On a developer Mac it hands itself to
# gate-in-guest, which syncs the repo to the guest and runs this same script there, so no
# test or simulator ever starts on the Mac. GATE_PREPARE, if set, is run first and places the
# sibling packages and tools the helper does not sync; it gets the suite name.
set -euo pipefail
SUITE="${1:?usage: guest-suite.sh <suite>}"

if [[ -z "${GATE_IN_GUEST:-}" ]]; then
    [ -x "$HOME/.local/bin/gate-in-guest" ] || { echo "no gate-in-guest helper; nothing is run on this Mac"; exit 2; }
    [ -z "${GATE_PREPARE:-}" ] || "$GATE_PREPARE" "$SUITE"
    exec "$HOME/.local/bin/gate-in-guest" "$0" "$@"
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UP="$(dirname "$ROOT")"
B="${TMPDIR:-/tmp}/triadd-gate"
[ -d /Volumes/QA/tmp ] && B=/Volumes/QA/tmp/triadd-gate
mkdir -p "$B/tmp" "$B/home"
export HOME="$B/home" TMPDIR="$B/tmp/" SOREN_CONFIG_DIR="$B/home/.soren"
export PATH="$UP/gate-tools/bin:$UP/gate-tools/xcodegen/bin:$PATH"
export SOREN_NO_REMOTE=1 SOREN_NO_HANK=1 SOREN_VM=0 SOREN_ADHOC_SIGN=1 SOREN_BUILD_FIRST=1
export SOREN_JSON="$B/$SUITE.json" SOREN_JUNIT="$B/$SUITE.xml"
rm -f "$SOREN_JSON"
cd "$ROOT"
# gate-in-guest restarts the guest's audio server before each run. A simulator already booted then
# has no audio output (the audio tests fail); boot it again.
xcrun simctl shutdown all >/dev/null 2>&1 || true
rc=0
node "$UP/tools/soren/soren.mjs" ci . "$SUITE" > "$B/$SUITE.log" 2>&1 || rc=$?
# Hand the outer soren the counts and line coverage of the run that happened here.
node -e '
const [file, rc] = process.argv.slice(1);
const s = JSON.parse(require("fs").readFileSync(file, "utf8")).suites[0];
const n = /(\d+) tests, (\d+) failed/.exec(s.summary || "");
console.log(`${s.ok ? "PASS" : "FAIL"} ${s.name}: ${s.summary}`);
if (n) console.log(`Executed ${n[1]} tests, with ${n[2]} failures`);
if (s.coverage) console.log("soren-coverage: " + JSON.stringify({ targets: s.coverage.targets }));
if (!s.ok || s.skipped) process.exit(1);
' "$SOREN_JSON" "$rc" || { grep -E "error:|\*\* TEST|✘| failed" "$B/$SUITE.log" | head -40 | cut -c1-300; exit 1; }
exit "$rc"
