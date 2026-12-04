#!/usr/bin/env bash
#
# Tri-Add's Apple Watch leg of capture_screenshots.sh, driven by Hank (see _shared/screenshots/hank-capture.sh):
# three scenes per locale, the simulator's system language switched per locale, a watch-FACE check on every frame
# (a missed launch captures the clock face). The iPhone/iPad/iMessage legs stay in capture_screenshots.sh.
# Same environment: ONLY_LOCALES="de-DE ja", SKIP_BUILD=1, TRIADD_SHOT_WORK.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PROJECT_ROOT="$ROOT"
cd "$ROOT"
SHARED=""; d="$ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/hank-capture.sh"

BUNDLE_ID="com.cenode.Tri-Add"
WATCH_BUNDLE_ID="com.cenode.Tri-Add.watchkitapp"
PROJECT="Tri-Add.xcodeproj"
SCHEME="TriAddUITests"
WORK="${TRIADD_SHOT_WORK:-${TMPDIR:-/tmp}/triadd-shots}"   # outside iCloud
DD="$WORK/dd"
APP="$DD/Build/Products/Debug-iphonesimulator/Tri-Add.app"
DEVICES=("Tri-Add Shots Apple Watch Series 11 (46mm)|com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-11-46mm:watch-46mm")
SCENES_FILE="Tools/triadd-watch.shots.json"
OUT_DIR="$ROOT/screenshots"
CAP_SKIP_BASE=1; export CAP_SKIP_BASE

read -r -a WANT <<<"${ONLY_LOCALES:-en-US de-DE es-ES fr-FR it ja ko pt-BR zh-Hans}"
export HANK_BASE=false; HANK_LOCALES=""
for l in "${WANT[@]}"; do if [ "$l" = en-US ]; then HANK_BASE=true; else HANK_LOCALES="$HANK_LOCALES $l"; fi; done
export HANK_LOCALES HANK_BASE

# Simulators play app audio out loud: mute for the capture window and restore the exact previous state, also on abnormal exit.
SAVED_MUTED="$(osascript -e 'output muted of (get volume settings)' 2>/dev/null || true)"
osascript -e 'set volume output muted true' >/dev/null 2>&1 || true
unmute() { case "$SAVED_MUTED" in true|false) osascript -e "set volume output muted $SAVED_MUTED" >/dev/null 2>&1 || true ;; esac; }
trap unmute EXIT

# The watch app is embedded in the iOS app: one build-for-testing builds both, then the watch app is installed.
hank_build_install() {  # udid key
    if [ "${SKIP_BUILD:-0}" != "1" ] && [ ! -d "$APP/Watch/TriAddWatch.app" -o "${HANK_BUILT:-0}" = 0 ]; then
        mkdir -p "$DD" "$WORK"
        xcodebuild build-for-testing -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO >"$WORK/build.log" 2>&1 \
            || { echo "build failed — see $WORK/build.log" >&2; return 1; }
        HANK_BUILT=1
    fi
    [ -d "$APP/Watch/TriAddWatch.app" ] || { echo "no built watch app at $APP/Watch" >&2; return 1; }
    xcrun simctl bootstatus "$1" -b >/dev/null 2>&1 || true
    xcrun simctl uninstall "$1" "$WATCH_BUNDLE_ID" >/dev/null 2>&1 || true
    xcrun simctl install "$1" "$APP/Watch/TriAddWatch.app"
}
XCODEGEN=0
rc=0
hank_capture || rc=$?
MIRROR="${HANK_SHOTS_OUT:-$OUT_DIR}"
# the English set is also the base set the .monkr designs embed (the shell script mirrors en-US both ways)
if ls "$MIRROR"/watch-46mm/*.png >/dev/null 2>&1; then mkdir -p "$MIRROR/watch-46mm/en-US" && cp "$MIRROR"/watch-46mm/*.png "$MIRROR/watch-46mm/en-US/"; fi
exit $rc
