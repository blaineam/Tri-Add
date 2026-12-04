#!/usr/bin/env bash
#
# The iPhone, iPad and iMessage legs of capture_screenshots.sh, driven by Hank (see _shared/screenshots/hank-capture.sh): the three
# app scenes and the three iMessage drawer states, all nine listing locales, in Tools/triadd.shots.json. The iMessage scenes run the
# UI-test scheme while the frame is taken. The watch leg is capture_watch_hank.sh.
# Same environment: ONLY_LOCALES="de-DE ja", ONLY_DEVICES="iphone", SKIP_IMESSAGE=1, SKIP_APP=1, SKIP_BUILD=1, TRIADD_SHOT_WORK.
# (ONLY_SCENES retakes stay in the shell script.)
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
PROJECT="Tri-Add.xcodeproj"
SCHEME="TriAddUITests"
WORK="${TRIADD_SHOT_WORK:-${TMPDIR:-/tmp}/triadd-shots}"   # outside iCloud
DD="$WORK/dd"
export TRIADD_DD="$DD"
APP="$DD/Build/Products/Debug-iphonesimulator/Tri-Add.app"
DEVICES=(
    "Tri-Add Shots iPhone 18 Pro Max|com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max:iphone-6.9"
    "Tri-Add Shots iPad Pro 13-inch (M5)|com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB:ipad-13"
)
SCENES_FILE="Tools/triadd.shots.json"
OUT_DIR="$ROOT/screenshots"
HANK_SHOTS_ARGS="--allow-commands"
CAP_SKIP_BASE=1; export CAP_SKIP_BASE
case "${ONLY_DEVICES:-}" in *iphone*ipad*|*ipad*iphone*|"") ;; *iphone*) export CAP_DEVICES="iphone-6.9" ;; *ipad*) export CAP_DEVICES="ipad-13" ;; esac

# Locale sets: English is the base set, the others go to <key>/<locale>/ (the app sets and the iMessage sets are separate targets).
read -r -a WANT <<<"${ONLY_LOCALES:-en-US de-DE es-ES fr-FR it ja ko pt-BR zh-Hans}"
LOC=""; BASE=false
for l in "${WANT[@]}"; do if [ "$l" = en-US ]; then BASE=true; else LOC="$LOC $l"; fi; done
if [ "${SKIP_APP:-0}" = 1 ]; then export HANK_APP_BASE=false HANK_APP_LOCALES=""; else export HANK_APP_BASE=$BASE HANK_APP_LOCALES="$LOC"; fi
if [ "${SKIP_IMESSAGE:-0}" = 1 ]; then export HANK_IM_BASE=false HANK_IM_LOCALES=""; else export HANK_IM_BASE=$BASE HANK_IM_LOCALES="$LOC"; fi

# One build (app + embedded watch app + iMessage extension + UI-test runner) serves both simulators.
HANK_BUILT=0
hank_build_install() {  # udid key
    if [ "$HANK_BUILT" = 0 ] && [ "${SKIP_BUILD:-0}" != 1 ]; then
        mkdir -p "$WORK" "$DD"
        xcodebuild build-for-testing -project "$PROJECT" -scheme "$SCHEME" -configuration Debug \
            -destination 'generic/platform=iOS Simulator' -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO >"$WORK/build.log" 2>&1 \
            || { echo "build failed — see $WORK/build.log" >&2; return 1; }
        HANK_BUILT=1
    fi
    [ -d "$APP" ] || { echo "no built app at $APP" >&2; return 1; }
    xcrun simctl bootstatus "$1" -b >/dev/null 2>&1 || true
    xcrun simctl uninstall "$1" "$BUNDLE_ID" >/dev/null 2>&1 || true
    xcrun simctl install "$1" "$APP"
}
# Simulators play app audio out loud: mute for the capture window and restore the exact previous state, also on abnormal exit.
SAVED_MUTED="$(osascript -e 'output muted of (get volume settings)' 2>/dev/null || true)"
osascript -e 'set volume output muted true' >/dev/null 2>&1 || true
unmute() { case "$SAVED_MUTED" in true|false) osascript -e "set volume output muted $SAVED_MUTED" >/dev/null 2>&1 || true ;; esac; }
trap unmute EXIT
rc=0
hank_capture || rc=$?
# the English set is also the base set the .monkr designs embed (the shell script mirrors en-US both ways)
MIRROR="${HANK_SHOTS_OUT:-$OUT_DIR}"
for key in iphone-6.9 ipad-13 imessage-iphone imessage-ipad; do
    if ls "$MIRROR/$key"/*.png >/dev/null 2>&1; then mkdir -p "$MIRROR/$key/en-US" && cp "$MIRROR/$key"/*.png "$MIRROR/$key/en-US/"; fi
done
exit $rc
