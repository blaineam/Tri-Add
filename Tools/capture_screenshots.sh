#!/bin/bash
set -euo pipefail
# Capture raw App Store screenshots for Tri-Add by booting the iPhone + iPad
# simulators and shooting a few key states via the app's screenshot launch-args
# (-screensMenu / -screensPlay / -screensTutorial). Raw PNGs land in
# screenshots/<rawKey>/ to be framed by ../_shared/update-screenshots.sh (Monkr)
# using the .monkr designs in docs/appstore-screenshots/.
#
# Usage: ./Tools/capture_screenshots.sh

BUNDLE_ID="com.cenode.Tri-Add"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/screenshots"
DD="$ROOT/build/screenshots-dd"

IPHONE="iPhone 17 Pro Max"
IPAD="iPad Pro 13-inch (M4)"

# Scenes: "<launchArg>|<filename>"  (order = App Store display order)
SCENES=(
  "-screensPlay|01-play.png"
  "-screensMenu|02-menu.png"
  "-screensTutorial|03-tutorial.png"
)

udid() { xcrun simctl list devices available | grep -m1 "$1 (" | grep -oE '[0-9A-F-]{36}'; }

build_for() {
  local destName="$1"
  xcodebuild -project "$ROOT/Tri-Add.xcodeproj" -scheme TriAdd \
    -destination "platform=iOS Simulator,name=$destName" -configuration Debug \
    -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO >/dev/null
}

capture_device() {
  local devName="$1" key="$2" appDir="$3"
  local sim; sim="$(udid "$devName")"
  [ -n "$sim" ] || { echo "!! no simulator for $devName"; return; }
  echo "== $devName ($key) =="
  xcrun simctl boot "$sim" 2>/dev/null || true
  sleep 5
  local app="$DD/Build/Products/Debug-$appDir/Tri-Add.app"
  xcrun simctl install "$sim" "$app"
  mkdir -p "$OUT/$key"
  # Warm-up: the very first launch after a fresh install can lose the
  # launch-arg routing race (scene 1 once captured the walkthrough instead
  # of the game). Launch + terminate once so scene launches start warm.
  xcrun simctl launch "$sim" "$BUNDLE_ID" >/dev/null 2>&1
  sleep 3
  xcrun simctl terminate "$sim" "$BUNDLE_ID" 2>/dev/null || true
  for scene in "${SCENES[@]}"; do
    local arg="${scene%%|*}" file="${scene#*|}"
    xcrun simctl terminate "$sim" "$BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$sim" "$BUNDLE_ID" "$arg" >/dev/null 2>&1
    sleep 4
    xcrun simctl io "$sim" screenshot "$OUT/$key/$file" >/dev/null 2>&1 && echo "  $key/$file"
  done
}

echo "Building for iPhone simulator..."; build_for "$IPHONE"
capture_device "$IPHONE" "iphone-6.9" "iphonesimulator"

echo "Building for iPad simulator..."; build_for "$IPAD"
capture_device "$IPAD" "ipad-13" "iphonesimulator"

# iMessage screenshots: driven through the REAL Messages app via an XCUITest.
# (Skipped here — sim renders the extension black; capture on a real device.)
if [ "${CAPTURE_IMESSAGE:-0}" = "1" ]; then
  echo "Capturing iMessage screenshots (real Messages app)..."
  "$ROOT/Tools/capture_imessage.sh" || echo "!! iMessage capture failed (see output above)"
fi

echo "Raw screenshots in $OUT. Frame with ../_shared/update-screenshots.sh --skip-capture --no-upload"
