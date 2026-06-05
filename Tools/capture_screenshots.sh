#!/bin/bash
set -euo pipefail
# Capture raw App Store screenshots for Tri-Add by booting the iPhone + iPad
# simulators, installing the app, and screenshotting key states. Raw PNGs land
# in screenshots/<rawKey>/ to be framed by ../_shared/update-screenshots.sh
# (Monkr) using the .monkr designs in docs/appstore-screenshots/.
#
# Usage: ./Tools/capture_screenshots.sh
#
# Note: this captures the menu + first-run walkthrough today. For scripted
# gameplay states (mid-mix, an inversion, results), add a UI-test or a
# `triadd.screenshotRoute` UserDefaults harness and extend the STATES list.

BUNDLE_ID="com.cenode.Tri-Add"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/screenshots"

IPHONE="iPhone 17 Pro Max"
IPAD="iPad Pro 13-inch (M4)"

build_app() {
  local dest="$1"
  xcodebuild -project "$ROOT/Tri-Add.xcodeproj" -scheme TriAdd \
    -destination "$dest" -configuration Debug \
    -derivedDataPath "$ROOT/build/screenshots-dd" \
    build CODE_SIGNING_ALLOWED=NO >/dev/null
  echo "$ROOT/build/screenshots-dd/Build/Products/Debug-iphonesimulator/Tri-Add.app"
}

shoot() {
  local sim="$1" key="$2"
  mkdir -p "$OUT/$key"
  xcrun simctl boot "$sim" 2>/dev/null || true
  sleep 5
  local app; app="$(build_app "platform=iOS Simulator,name=$3")"
  xcrun simctl install "$sim" "$app"
  xcrun simctl launch "$sim" "$BUNDLE_ID"
  sleep 4
  xcrun simctl io "$sim" screenshot "$OUT/$key/01-walkthrough.png"
  echo "captured $key/01-walkthrough.png"
}

iphone_udid="$(xcrun simctl list devices available | grep -m1 "$IPHONE" | grep -oE '[0-9A-F-]{36}')"
ipad_udid="$(xcrun simctl list devices available | grep -m1 "$IPAD" | grep -oE '[0-9A-F-]{36}')"

[ -n "$iphone_udid" ] && shoot "$iphone_udid" "iphone-6.9" "$IPHONE"
[ -n "$ipad_udid" ] && shoot "$ipad_udid" "ipad-13" "$IPAD"

echo "Raw screenshots in $OUT. Frame + upload with ../_shared/update-screenshots.sh"
