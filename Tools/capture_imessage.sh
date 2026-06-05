#!/usr/bin/env bash
#
# Captures App Store iMessage screenshots for Tri-Add by driving the REAL
# Messages app with the TriAddScreenshotUITests XCUITest. Each scene is selected
# by the extension's `triaddIMessageScreenshotMode` default; the test opens the
# demo conversation and the Tri-Add iMessage app, then screenshots. Screenshots
# are exported from the .xcresult into screenshots/imessage-iphone/.
#
# Usage: ./Tools/capture_imessage.sh
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

# Locate Apps/_shared by ascending.
SHARED=""; d="$PROJECT_ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/capture-lib.sh"

EXT_BUNDLE="com.cenode.Tri-Add.messages"
SCHEME="TriAddUITests"
PROJECT="Tri-Add.xcodeproj"
TEST_ID="TriAddScreenshotUITests/ScreenshotUITests/testCaptureIMessageScene"

DEVICES=(
    "iPhone 17 Pro Max:imessage-iphone"
)

# "<output-name>:<screenshot mode>"
SCENES=(
    "01-versus:competitive"
    "02-coop:coop"
)

OUT_DIR="$PROJECT_ROOT/screenshots"
xcodegen generate >/dev/null 2>&1 || true

DERIVED_SHARED="$PROJECT_ROOT/.build-screenshots-imsg"

# The test navigates the real Messages app, opens the Tri-Add app, and HOLDS for
# ~30s. We grab the frame with `simctl io screenshot` mid-hold (it works headless,
# unlike XCUIScreen which returns black). Returns once the shot is captured.
run_and_grab() {  # udid out
    local udid="$1" out="$2"
    rm -rf "$DERIVED_SHARED/Logs/Test" 2>/dev/null || true
    xcodebuild test-without-building -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$udid" \
        -only-testing:"$TEST_ID" -derivedDataPath "$DERIVED_SHARED" \
        CODE_SIGNING_ALLOWED=NO >/dev/null 2>&1 &
    local testpid=$!
    # Wait for navigation to land, then grab a few frames and keep the last
    # non-black one (the hold window is ~30s).
    sleep 22
    mkdir -p "$(dirname "$out")"
    local got=1
    for _ in 1 2 3 4 5; do
        xcrun simctl io "$udid" screenshot "$out" >/dev/null 2>&1 || true
        # accept once the file exists and isn't tiny/all-black
        if [ -f "$out" ] && [ "$(stat -f%z "$out" 2>/dev/null || echo 0)" -gt 40000 ]; then got=0; fi
        sleep 2
    done
    kill "$testpid" >/dev/null 2>&1 || true
    wait "$testpid" 2>/dev/null || true
    return $got
}

for entry in "${DEVICES[@]}"; do
    DEVICE_NAME="${entry%%:*}"; KEY="${entry##*:}"; DEVICE_OUT="$OUT_DIR/$KEY"
    DERIVED="$PROJECT_ROOT/.build-screenshots-$KEY"
    rm -rf "$DEVICE_OUT"
    echo ""; echo "==> $DEVICE_NAME (real Messages app)"
    UDID="${IMSG_UDID:-$(cap_resolve_udid "$DEVICE_NAME")}"; echo "  UDID: $UDID"
    cap_boot "$UDID"
    cap_clean_statusbar "$UDID" || true
    echo "  building test bundle…"
    xcodebuild build-for-testing -project "$PROJECT" -scheme "$SCHEME" \
        -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath "$DERIVED_SHARED" \
        CODE_SIGNING_ALLOWED=NO >/dev/null 2>&1 || { echo "  !! test build failed"; continue; }
    for sc in "${SCENES[@]}"; do
        name="${sc%%:*}"; mode="${sc##*:}"
        echo "  → $name ($mode)"
        xcrun simctl spawn "$UDID" defaults write "$EXT_BUNDLE" triaddIMessageScreenshotMode -string "$mode" >/dev/null 2>&1
        xcrun simctl openurl "$UDID" "sms:+18885551212" >/dev/null 2>&1 || true
        run_and_grab "$UDID" "$DEVICE_OUT/$name.png" && echo "    saved" || echo "    !! capture weak"
    done
    xcrun simctl spawn "$UDID" defaults delete "$EXT_BUNDLE" triaddIMessageScreenshotMode >/dev/null 2>&1 || true
    cap_clear_statusbar "$UDID" || true
done

echo ""; echo "==> iMessage screenshots in: $OUT_DIR/imessage-iphone"
ls "$OUT_DIR"/imessage-iphone/ 2>/dev/null || true
