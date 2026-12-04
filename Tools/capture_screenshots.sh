#!/usr/bin/env bash
#
# capture_screenshots.sh — Tri-Add App Store capture rig: all 9 listing
# locales × iPhone, iPad, Apple Watch, iMessage-iPhone, iMessage-iPad.
#
# Writes screenshots/<key>/<locale>/NN-scene.png — each locale dir is that
# locale's COMPLETE set (the uploader deletes before it uploads) — and mirrors
# en-US into screenshots/<key>/ as the base set the .monkr designs embed.
#
# Why it looks like this (each line is a scar):
#   * DEDICATED simulators named for this app. Shared stock sims inherited
#     other apps' state — the iPad raws once carried a "12:40 PM … Tri-Add"
#     status bar (real clock + a back-link), and Luma's rig once captured the
#     wrong app entirely. Nothing else is installed on these.
#   * The simulator's SYSTEM language is switched per locale (defaults -g +
#     reboot), not only the app's: the iPad status bar prints the date, and
#     Messages' own chrome must match the listing language.
#   * The status bar is pinned to 9:41 (cap_clean_statusbar) after every boot.
#     watchOS sims refuse status-bar overrides, so the watch clock is live.
#   * A missed watch launch silently captures a CLOCK FACE — every watch frame
#     is checked for the app's own content before it is kept (Tools/watch_check.swift).
#   * simctl writes screenshots from the CoreSimulator daemon, which cannot
#     write into ~/Documents — capture to TMPDIR and mv (cap_screenshot).
#   * Every simulator this rig boots is shut down when it finishes a device.
#
# Usage:
#   ./Tools/capture_screenshots.sh                          # everything
#   ONLY_LOCALES="de-DE ja" ./Tools/capture_screenshots.sh
#   ONLY_DEVICES="iphone ipad watch" ./Tools/capture_screenshots.sh
#   SKIP_IMESSAGE=1 / SKIP_APP=1 / SKIP_BUILD=1
#   ONLY_SCENES="02-menu" ./Tools/capture_screenshots.sh     # retake just these

set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

SHARED=""; d="$ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/capture-lib.sh"

BUNDLE_ID="com.cenode.Tri-Add"
WATCH_BUNDLE_ID="com.cenode.Tri-Add.watchkitapp"
EXT_BUNDLE="com.cenode.Tri-Add.messages"
STUB_KEY="triaddIMessageScreenshotMode"
OUT="${SHOTS_OUT:-$ROOT/screenshots}"
WORK="${TRIADD_SHOT_WORK:-${TMPDIR:-/tmp}/triadd-shots}"   # outside iCloud
DD="$WORK/dd"
export CAP_APP_NAME="Tri-Add"
# 24-hour locales print the pinned clock as "09:41".
export CAP_STATUSBAR_ALLOW="09:41"

LOCALES="${ONLY_LOCALES:-en-US de-DE es-ES fr-FR it ja ko pt-BR zh-Hans}"

# "<device-type id>|<sim name>|<app key>|<imessage key>|<short>"
DEVICES=(
  "com.apple.CoreSimulator.SimDeviceType.iPhone-18-Pro-Max|Tri-Add Shots iPhone 18 Pro Max|iphone-6.9|imessage-iphone|iphone"
  "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5-12GB|Tri-Add Shots iPad Pro 13-inch (M5)|ipad-13|imessage-ipad|ipad"
)
WATCH_DTYPE="com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-11-46mm"
WATCH_NAME="Tri-Add Shots Apple Watch Series 11 (46mm)"
WATCH_KEY="watch-46mm"

# "<file slug>|<launch arg>|<settle seconds>"   (order = App Store order)
APP_SCENES=(
  "01-play|-screensPlay|5"
  "02-menu|-screensMenu|4"
  "03-tutorial|-screensTutorial|4"
)
WATCH_SCENES=(
  "01-board|-screensBoard|6"
  "02-drag|-screensDrag|6"
  "03-gameover|-screensGameOver|6"
)
# "<file slug>|<extension stub mode>"
IMESSAGE_SCENES=(
  "01-menu|menu"
  "02-versus|competitive"
  "03-coop|coop"
)

log() { printf '\033[36m▶\033[0m %s\n' "$*"; }

# ── Audio: simulators play app audio out loud. Mute for the capture window
#    and restore the user's exact previous mute state (also on abnormal exit).
SAVED_MUTED=""
mute_on()  { [ -n "$SAVED_MUTED" ] && return 0; SAVED_MUTED="$(osascript -e 'output muted of (get volume settings)')"; osascript -e 'set volume output muted true'; }
mute_off() {
  [ -z "$SAVED_MUTED" ] && return 0
  case "$SAVED_MUTED" in true|false) osascript -e "set volume output muted $SAVED_MUTED" || true ;; esac
  SAVED_MUTED=""
}

BOOTED=()
cleanup() {
  mute_off
  for u in ${BOOTED[@]+"${BOOTED[@]}"}; do xcrun simctl shutdown "$u" >/dev/null 2>&1 || true; done
}
trap cleanup EXIT

runtime_for() {  # iOS|watchOS -> newest available runtime identifier
  xcrun simctl list runtimes -j | python3 -c "
import json,sys
rs=[r for r in json.load(sys.stdin)['runtimes'] if r['isAvailable'] and r['name'].startswith('$1 ')]
rs.sort(key=lambda r:(tuple(int(x) for x in r['version'].split('.')), r['buildversion'][-1:].isdigit(), r['buildversion']), reverse=True)
print(rs[0]['identifier'])"
}

sim_udid() {  # name devicetype platform -> udid (creates the dedicated sim if missing)
  local name="$1" dtype="$2" plat="$3" udid
  udid=$(xcrun simctl list devices -j | python3 -c "
import json,sys
for devs in json.load(sys.stdin)['devices'].values():
    for d in devs:
        if d['name']=='''$name''' and d.get('isAvailable',True): print(d['udid']); sys.exit()")
  [ -n "$udid" ] || udid=$(xcrun simctl create "$name" "$dtype" "$(runtime_for "$plat")")
  echo "$udid"
}

lang_of() {  # ASC locale -> AppleLanguages value / AppleLocale value
  case "$1" in
    en-US) echo "en en_US" ;;
    zh-Hans) echo "zh-Hans zh_CN" ;;
    pt-BR) echo "pt-BR pt_BR" ;;
    it) echo "it it_IT" ;;
    ja) echo "ja ja_JP" ;;
    ko) echo "ko ko_KR" ;;
    *) echo "${1%%-*} ${1//-/_}" ;;
  esac
}
launch_args() {  # locale -> app launch args
  local lang locale; read -r lang locale <<<"$(lang_of "$1")"
  echo "-AppleLanguages ($lang) -AppleLocale $locale"
}

boot() {  # udid
  xcrun simctl boot "$1" >/dev/null 2>&1 || true
  xcrun simctl bootstatus "$1" -b >/dev/null
  BOOTED+=("$1")
}

set_system_language() {  # udid locale [bundle-to-keep] — needs a reboot to reach SpringBoard
  local udid="$1" lang locale
  read -r lang locale <<<"$(lang_of "$2")"
  xcrun simctl spawn "$udid" defaults write -g AppleLanguages -array "$lang"
  xcrun simctl spawn "$udid" defaults write -g AppleLocale -string "$locale"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
  boot "$udid"
  sleep 3
  cap_clean_statusbar "$udid" "${3:-$BUNDLE_ID}"
}

build_all() {
  log "building Tri-Add (iOS app + embedded watch app + iMessage ext + UI-test runner)"
  mkdir -p "$DD"
  xcodebuild build-for-testing -project Tri-Add.xcodeproj -scheme TriAddUITests \
    -configuration Debug -destination 'generic/platform=iOS Simulator' \
    -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO >"$WORK/build.log" 2>&1 \
    || { echo "build failed — see $WORK/build.log" >&2; exit 1; }
}

APP="$DD/Build/Products/Debug-iphonesimulator/Tri-Add.app"

prepare_sim() {  # udid — clean install of the app under capture
  local udid="$1"
  boot "$udid"
  xcrun simctl uninstall "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$APP"
}

launch_app() {  # udid bundle arg locale — retries: under load a launch right
  # after a reboot bounces (FBSOpenApplicationServiceErrorDomain code 4)
  local n=0
  while :; do
    xcrun simctl terminate "$1" "$2" >/dev/null 2>&1 || true
    sleep 0.5
    # shellcheck disable=SC2046
    xcrun simctl launch "$1" "$2" "$3" $(launch_args "$4") >/dev/null && return 0
    n=$((n + 1)); [ $n -ge 4 ] && return 1
    echo "  … launch failed — retrying ($n)" >&2
    xcrun simctl bootstatus "$1" -b >/dev/null 2>&1 || true
    sleep $((n * 5))
  done
}

capture_app_scenes() {  # udid key locale
  local udid="$1" key="$2" loc="$3" slug arg settle
  local dir="$OUT/$key/$loc"
  [ -n "${ONLY_SCENES:-}" ] || rm -rf "$dir"
  mkdir -p "$dir"
  xcrun simctl terminate "$udid" com.apple.MobileSMS >/dev/null 2>&1 || true
  # The OCR guard knows English status-bar text only; the localized iPad bar
  # spells out the weekday/date. Those frames are checked by eye instead.
  if [ "$key" = "ipad-13" ] && [ "$loc" != "en-US" ]; then export CAP_STATUSBAR_GUARD=0; else unset CAP_STATUSBAR_GUARD; fi
  # The iPad status bar is ~1.7% of the frame; the default 6% strip reaches
  # the walkthrough's own "Skip" button and rejects clean frames.
  if [ "$key" = "ipad-13" ]; then export CAP_STATUSBAR_STRIP=0.02; else unset CAP_STATUSBAR_STRIP; fi
  # warm-up: the first launch after a language switch / fresh install can lose
  # the launch-arg routing race (scene 1 once captured the walkthrough).
  launch_app "$udid" "$BUNDLE_ID" -screensMenu "$loc"; sleep 6
  for sc in "${APP_SCENES[@]}"; do
    IFS='|' read -r slug arg settle <<<"$sc"
    [ -n "${ONLY_SCENES:-}" ] && [[ " $ONLY_SCENES " != *" $slug "* ]] && continue
    local tries=0
    while :; do
      launch_app "$udid" "$BUNDLE_ID" "$arg" "$loc"
      cap_screenshot "$udid" "$dir/$slug.png" "$settle"
      python3 "$ROOT/Tools/island_check.py" "$dir/$slug.png" && break
      tries=$((tries + 1)); [ $tries -ge 5 ] && { echo "  ✗ $slug: island never cleared" >&2; return 1; }
      echo "  … $slug caught the Dynamic Island mid-animation — retaking" >&2
      sleep $((tries * 3))   # let whatever system activity it was settle
    done
  done
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  unset CAP_STATUSBAR_GUARD CAP_STATUSBAR_STRIP
}

imessage_one() {  # udid key locale slug mode -> 0 when a frame was kept
  local udid="$1" key="$2" loc="$3" slug="$4" mode="$5"
  local tlog="$WORK/imsg-$key-$loc-$slug.log" out="$OUT/$key/$loc/$slug.png"
  # Under heavy load CoreSimulator has torn a device's session down mid-run
  # ("Domain is tearing down", then "device is not booted") — re-boot and
  # re-pin the status bar before each attempt.
  if ! xcrun simctl list devices | grep -q "$udid) (Booted)"; then
    boot "$udid"; sleep 3; cap_clean_statusbar "$udid" "$BUNDLE_ID"
  fi
  xcrun simctl spawn "$udid" defaults write "$EXT_BUNDLE" "$STUB_KEY" -string "$mode"
  xcodebuild test-without-building -project Tri-Add.xcodeproj -scheme TriAddUITests \
    -destination "platform=iOS Simulator,id=$udid" \
    -only-testing:TriAddScreenshotUITests/ScreenshotUITests/testCaptureIMessageScene \
    -collect-test-diagnostics never \
    -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=NO >"$tlog" 2>&1 &
  local testpid=$! waited=0 ok=1
  while [ $waited -lt 150 ] && kill -0 "$testpid" 2>/dev/null; do
    grep -q TRIADD-OPENED "$tlog" 2>/dev/null && break
    sleep 2; waited=$((waited + 2))
  done
  if grep -q TRIADD-OPENED "$tlog" 2>/dev/null; then
    # iPadOS prints the FOREGROUND app's (localized) name — Messages — in the
    # status bar, which the guard reads as a leak; eyeballed on the sheet.
    local guard=1; [ "$key" = "imessage-ipad" ] && guard=0
    if ! CAP_STATUSBAR_GUARD=$guard cap_grab_best "$udid" "$out" 10 16 2; then
      echo "  … no usable frame sampled (blank/too small or status-bar leak)" >&2
    elif ! python3 "$ROOT/Tools/island_check.py" "$out"; then
      echo "  … frame caught the Dynamic Island mid-animation" >&2
    else
      ok=0
    fi
  else
    echo "  … Tri-Add never opened in Messages ($(grep -m1 -o 'XCTAssertTrue failed - .*' "$tlog" || echo 'no marker'))" >&2
  fi
  kill "$testpid" >/dev/null 2>&1 || true; wait "$testpid" 2>/dev/null || true
  return $ok
}

capture_imessage_scenes() {  # udid key locale
  local udid="$1" key="$2" loc="$3" slug mode n
  mkdir -p "$OUT/$key/$loc"
  [ -n "${ONLY_SCENES:-}" ] || rm -f "$OUT/$key/$loc/"*.png
  xcrun simctl terminate "$udid" "$BUNDLE_ID" >/dev/null 2>&1 || true
  for sc in "${IMESSAGE_SCENES[@]}"; do
    IFS='|' read -r slug mode <<<"$sc"
    [ -n "${ONLY_SCENES:-}" ] && [[ " $ONLY_SCENES " != *" $slug "* ]] && continue
    log "  iMessage $slug ($mode)"
    n=0
    until imessage_one "$udid" "$key" "$loc" "$slug" "$mode"; do
      n=$((n + 1))
      [ $n -ge 3 ] && { echo "  ✗ $key/$loc/$slug — gave up after 3 tries" >&2; return 1; }
      echo "  … retry $n ($key/$loc/$slug)" >&2
    done
    echo "  → $key/$loc/$slug.png"
  done
  xcrun simctl spawn "$udid" defaults delete "$EXT_BUNDLE" "$STUB_KEY" >/dev/null 2>&1 || true
  xcrun simctl terminate "$udid" com.apple.MobileSMS >/dev/null 2>&1 || true
}

watch_check() {  # png — compiled once (swift interpreting costs ~5 s a call)
  local bin="$WORK/watch_check"
  if [ ! -x "$bin" ] || [ "$ROOT/Tools/watch_check.swift" -nt "$bin" ]; then
    swiftc -O "$ROOT/Tools/watch_check.swift" -o "$bin" >/dev/null
  fi
  "$bin" "$1"
}

capture_watch() {
  local udid; udid="$(sim_udid "$WATCH_NAME" "$WATCH_DTYPE" watchOS)"
  log "==== $WATCH_NAME ($udid)"
  boot "$udid"
  xcrun simctl uninstall "$udid" "$WATCH_BUNDLE_ID" >/dev/null 2>&1 || true
  xcrun simctl install "$udid" "$APP/Watch/TriAddWatch.app"
  for loc in $LOCALES; do
    log "[watch] $loc"
    set_system_language "$udid" "$loc" "$WATCH_BUNDLE_ID" 2>/dev/null || true
    local dir="$OUT/$WATCH_KEY/$loc" slug arg settle
    [ -n "${ONLY_SCENES:-}" ] || rm -rf "$dir"
    mkdir -p "$dir"
    launch_app "$udid" "$WATCH_BUNDLE_ID" -screensBoard "$loc"; sleep 6   # warm-up
    for sc in "${WATCH_SCENES[@]}"; do
      IFS='|' read -r slug arg settle <<<"$sc"
      [ -n "${ONLY_SCENES:-}" ] && [[ " $ONLY_SCENES " != *" $slug "* ]] && continue
      local tries=0
      while :; do
        launch_app "$udid" "$WATCH_BUNDLE_ID" "$arg" "$loc"
        CAP_STATUSBAR_GUARD=0 cap_screenshot "$udid" "$dir/$slug.png" "$settle"
        watch_check "$dir/$slug.png" && break
        tries=$((tries + 1)); [ $tries -ge 3 ] && { echo "  ✗ watch $slug: app never came up (clock face?)" >&2; return 1; }
        echo "  … watch $slug does not look like Tri-Add — retaking" >&2
      done
    done
    xcrun simctl terminate "$udid" "$WATCH_BUNDLE_ID" >/dev/null 2>&1 || true
  done
  set_system_language "$udid" en-US "$WATCH_BUNDLE_ID" 2>/dev/null || true
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
}

mkdir -p "$WORK"
[ "${SKIP_BUILD:-0}" = "1" ] || build_all
[ -d "$APP" ] || { echo "no built app at $APP" >&2; exit 1; }
mute_on

for entry in "${DEVICES[@]}"; do
  IFS='|' read -r dtype name appkey imkey short <<<"$entry"
  [ -n "${ONLY_DEVICES:-}" ] && [[ " $ONLY_DEVICES " != *" $short "* ]] && continue
  udid="$(sim_udid "$name" "$dtype" iOS)"
  log "==== $name ($udid)"
  prepare_sim "$udid"
  for loc in $LOCALES; do
    log "[$short] $loc"
    set_system_language "$udid" "$loc"
    [ "${SKIP_APP:-0}" = "1" ] || capture_app_scenes "$udid" "$appkey" "$loc"
    [ "${SKIP_IMESSAGE:-0}" = "1" ] || capture_imessage_scenes "$udid" "$imkey" "$loc"
  done
  # leave the sim in English so the next run starts from a known state
  set_system_language "$udid" en-US
  cap_clear_statusbar "$udid"
  xcrun simctl shutdown "$udid" >/dev/null 2>&1 || true
done

if [ -z "${ONLY_DEVICES:-}" ] || [[ " $ONLY_DEVICES " == *" watch "* ]]; then
  capture_watch
fi

# base (en-US) sets = what the .monkr designs embed
for key in iphone-6.9 ipad-13 imessage-iphone imessage-ipad "$WATCH_KEY"; do
  ls "$OUT/$key/en-US/"*.png >/dev/null 2>&1 || continue
  find "$OUT/$key" -maxdepth 1 -name '*.png' -delete
  cp "$OUT/$key/en-US/"*.png "$OUT/$key/"
done
log "done — raw sets under $OUT/<key>/<locale>/"
