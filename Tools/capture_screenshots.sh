#!/bin/bash
set -euo pipefail
# Capture raw App Store screenshots for Tri-Add by booting the iPhone + iPad
# simulators and shooting a few key states via the app's screenshot launch-args
# (-screensMenu / -screensPlay / -screensTutorial). Raw PNGs land in
# screenshots/<rawKey>/ to be framed by ../_shared/update-screenshots.sh (Monkr)
# using the .monkr designs in docs/appstore-screenshots/.
#
# Watch: the TriAddWatch app has its own gated scenes
# (-screensBoard / -screensDrag / -screensGameOver, see WatchScreenshotMode)
# captured on an Apple Watch Series 11 46mm simulator — native 416x496, exactly
# the ASC APP_WATCH_SERIES_10 size — into screenshots/watch-46mm/.
#
# Usage: ./Tools/capture_screenshots.sh [all|iphone|ipad|watch]

BUNDLE_ID="com.cenode.Tri-Add"
WATCH_BUNDLE_ID="com.cenode.Tri-Add.watchkitapp"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/screenshots"

# Shared capture helpers (cap_locales / cap_locale_args for localized heroes).
source "$ROOT/../_shared/screenshots/capture-lib.sh"

DD="$ROOT/build/screenshots-dd"
ONLY="${1:-all}"

IPHONE="iPhone 17 Pro Max"
IPAD="iPad Pro 13-inch (M4)"
WATCH="Apple Watch Series 11 (46mm)"

# Scenes: "<launchArg>|<filename>"  (order = App Store display order)
SCENES=(
  "-screensPlay|01-play.png"
  "-screensMenu|02-menu.png"
  "-screensTutorial|03-tutorial.png"
)

WATCH_SCENES=(
  "-screensBoard|01-board.png"
  "-screensDrag|02-drag.png"
  "-screensGameOver|03-gameover.png"
)

# ── Audio: simulators play app audio out loud. Mute the Mac for the capture
#    windows only (builds stay unmuted) and restore the user's exact previous
#    mute state afterwards — including on abnormal exit (trap).
SAVED_MUTED=""
MUTE_STARTED_AT=0
MUTE_TOTAL=0
mute_on() {
  [ -n "$SAVED_MUTED" ] && return 0   # already muted by us
  SAVED_MUTED="$(osascript -e 'output muted of (get volume settings)')"
  osascript -e 'set volume output muted true'
  MUTE_STARTED_AT=$(date +%s)
}
mute_off() {
  [ -z "$SAVED_MUTED" ] && return 0
  osascript -e "set volume output muted $SAVED_MUTED" || true
  MUTE_TOTAL=$(( MUTE_TOTAL + $(date +%s) - MUTE_STARTED_AT ))
  echo "  (muted window so far: ${MUTE_TOTAL}s)"
  SAVED_MUTED=""
}
trap mute_off EXIT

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
  mute_on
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
    # TCC: simctl's screenshot service can't write ~/Documents — TMPDIR + mv.
    ttmp="${TMPDIR:-/tmp}/.triadd-shot-$$.png"
    xcrun simctl io "$sim" screenshot "$ttmp" >/dev/null 2>&1 \
      && mv -f "$ttmp" "$OUT/$key/$file" && echo "  $key/$file" \
      || echo "  ✗ $key/$file — simctl screenshot failed" >&2
  done

  # Localized hero captures (CAP_LOCALES=big8) → <key>/<locale>/
  if [[ "$key" == iphone* ]] && [ -n "$(cap_locales)" ]; then
    for LOCALE in $(cap_locales); do
      echo "  — locale $LOCALE"
      mkdir -p "$OUT/$key/$LOCALE"
      for scene in "-screensPlay|01-play.png" "-screensMenu|02-menu.png"; do
        local arg="${scene%%|*}" file="${scene#*|}"
        xcrun simctl terminate "$sim" "$BUNDLE_ID" 2>/dev/null || true
        # shellcheck disable=SC2046
        xcrun simctl launch "$sim" "$BUNDLE_ID" "$arg" $(cap_locale_args "$LOCALE") >/dev/null 2>&1
        sleep 4
        ttmp="${TMPDIR:-/tmp}/.triadd-shot-$$.png"
        xcrun simctl io "$sim" screenshot "$ttmp" >/dev/null 2>&1 \
          && mv -f "$ttmp" "$OUT/$key/$LOCALE/$file" && echo "  $key/$LOCALE/$file" \
          || echo "  ✗ $key/$LOCALE/$file — simctl screenshot failed" >&2
      done
    done
  fi
  mute_off
}

build_watch() {
  local destId="$1"
  xcodebuild -project "$ROOT/Tri-Add.xcodeproj" -scheme TriAddWatch \
    -destination "platform=watchOS Simulator,id=$destId" -configuration Debug \
    -derivedDataPath "$DD" build CODE_SIGNING_ALLOWED=NO >/dev/null
}

capture_watch() {
  local key="watch-46mm"
  local sim="$1"
  echo "== $WATCH ($key) =="
  mute_on
  xcrun simctl boot "$sim" 2>/dev/null || true
  xcrun simctl bootstatus "$sim" -b >/dev/null 2>&1 || sleep 8
  local app
  app="$(find "$DD/Build/Products/Debug-watchsimulator" -maxdepth 1 -name "*.app" | head -1)"
  [ -n "$app" ] || { echo "!! no watch .app built"; mute_off; return; }
  xcrun simctl install "$sim" "$app"
  mkdir -p "$OUT/$key"
  # Same warm-up as the phone: first post-install launch can lose the
  # launch-arg routing race.
  xcrun simctl launch "$sim" "$WATCH_BUNDLE_ID" >/dev/null 2>&1
  sleep 3
  xcrun simctl terminate "$sim" "$WATCH_BUNDLE_ID" 2>/dev/null || true
  for scene in "${WATCH_SCENES[@]}"; do
    local arg="${scene%%|*}" file="${scene#*|}"
    xcrun simctl terminate "$sim" "$WATCH_BUNDLE_ID" 2>/dev/null || true
    xcrun simctl launch "$sim" "$WATCH_BUNDLE_ID" "$arg" >/dev/null 2>&1
    sleep 4   # board settles fast; the drag stage waits 0.8s internally
    # TCC: simctl's screenshot service can't write ~/Documents — TMPDIR + mv.
    ttmp="${TMPDIR:-/tmp}/.triadd-shot-$$.png"
    xcrun simctl io "$sim" screenshot "$ttmp" >/dev/null 2>&1 \
      && mv -f "$ttmp" "$OUT/$key/$file" && echo "  $key/$file" \
      || echo "  ✗ $key/$file — simctl screenshot failed" >&2
  done
  xcrun simctl terminate "$sim" "$WATCH_BUNDLE_ID" 2>/dev/null || true
  mute_off
}

if [ "$ONLY" = "all" ] || [ "$ONLY" = "iphone" ]; then
  echo "Building for iPhone simulator..."; build_for "$IPHONE"
  capture_device "$IPHONE" "iphone-6.9" "iphonesimulator"
fi

if [ "$ONLY" = "all" ] || [ "$ONLY" = "ipad" ]; then
  echo "Building for iPad simulator..."; build_for "$IPAD"
  capture_device "$IPAD" "ipad-13" "iphonesimulator"
fi

if [ "$ONLY" = "all" ] || [ "$ONLY" = "watch" ]; then
  # The watch name exists on two runtimes AND re-appears via phone pairings, so
  # a name= destination is ambiguous under Xcode 27 ("multiple devices matched")
  # and exits 70. Resolve one udid; build + install target the same device.
  WATCH_UDID="$(udid "$WATCH" || true)"
  [ -n "$WATCH_UDID" ] || { echo "!! no simulator for $WATCH"; exit 1; }
  echo "Building for watch simulator..."; build_watch "$WATCH_UDID"
  capture_watch "$WATCH_UDID"
fi

# iMessage screenshots: driven through the REAL Messages app via an XCUITest.
# (Skipped here — sim renders the extension black; capture on a real device.)
if [ "${CAPTURE_IMESSAGE:-0}" = "1" ]; then
  echo "Capturing iMessage screenshots (real Messages app)..."
  "$ROOT/Tools/capture_imessage.sh" || echo "!! iMessage capture failed (see output above)"
fi

echo "Raw screenshots in $OUT. Frame with ../_shared/update-screenshots.sh --skip-capture --no-upload"
