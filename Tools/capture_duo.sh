#!/usr/bin/env bash
#
# Captures Tri-Add on the iPhone Duo — the COVER panel (1398x2034) and the INNER panel (2853x2007
# landscape when unfolded) — for the APP_IPHONE_DUO store slot. Mirrors the iPhone leg of
# Tools/capture_screenshots.sh: same scenes, same DEBUG launch arguments (-screensPlay / -screensMenu /
# -screensTutorial). The iPad, watch and iMessage legs are out of scope.
#
# PRECONDITION: two booted iPhone Duo simulators, one folded (cover live) and one unfolded (inner
# live). A fresh boot always comes up folded and the fold cannot be scripted, so unfold one in
# Xcode's device hub once; this script never boots, reboots or shuts a Duo sim down (that would drop
# the posture). That is why capture_screenshots.sh's system-language reboot (set_system_language) is
# DROPPED here: locales are applied through launch arguments only (cap_locale_args). See
# _shared/screenshots/capture-lib.sh (cap_duo_*).
#
# The app embeds a watch app, so the build passes sdk "none": forcing -sdk iphonesimulator makes the
# watch target build for the same sdk and collide ("Multiple commands produce ...app").
#
# Output: screenshots/iphone-duo-cover/ and screenshots/iphone-duo-inner/ (+ <locale>/ when CAP_LOCALES is set).
# Usage: ./Tools/capture_duo.sh        CAP_LOCALES=big8 ./Tools/capture_duo.sh        CAP_SKIP_CLEAN=1 ...
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
SHARED=""; d="$PROJECT_ROOT"
while [ "$d" != "/" ]; do [ -d "$d/_shared/screenshots" ] && { SHARED="$d/_shared"; break; }; d="$(dirname "$d")"; done
[ -n "$SHARED" ] || { echo "could not locate _shared" >&2; exit 1; }
# shellcheck disable=SC1091
source "$SHARED/screenshots/capture-lib.sh"

BUNDLE_ID="com.cenode.Tri-Add"
export CAP_APP_NAME="Tri-Add"
# 24-hour locales print the pinned clock as "09:41".
export CAP_STATUSBAR_ALLOW="09:41,Skip,Omitir,•,Überspringen,Passer,Saltar,Salta,スキップ,건너뛰기,Pular,跳过"   # the tutorial's own Skip button in each language, not a status-bar leak
OUT_DIR="$PROJECT_ROOT/screenshots"

# "<file slug>|<launch arg>|<settle seconds>"   (same order/args as capture_screenshots.sh APP_SCENES)
SCENES=(
    "01-play|-screensPlay|5"
    "02-menu|-screensMenu|4"
    "03-tutorial|-screensTutorial|4"
)

# Simulators play app audio out loud — mute for the capture window, restore the exact previous state.
SAVED_MUTED=""
mute_on()  { [ -n "$SAVED_MUTED" ] && return 0; SAVED_MUTED="$(osascript -e 'output muted of (get volume settings)')"; osascript -e 'set volume output muted true'; }
mute_off() {
    [ -z "$SAVED_MUTED" ] && return 0
    case "$SAVED_MUTED" in true|false) osascript -e "set volume output muted $SAVED_MUTED" || true ;; esac
    SAVED_MUTED=""
}
trap mute_off EXIT

xcodegen generate > /dev/null 2>&1 || true
cap_duo_prepare "Tri-Add.xcodeproj" "TriAdd" "$BUNDLE_ID" \
    "$HOME/Library/Developer/Xcode/DerivedData/tri-add-shots-duo" none
mute_on

# Each screen is shown ONCE, opened (inner) or folded (cover) — the plan lives in .local-screenshots.conf
# (DUO_PLAN=(01:inner 02:cover ...)); only the planned panel is captured for each scene.
# shellcheck disable=SC1091
source "$PROJECT_ROOT/.local-screenshots.conf"
plan_posture() { local e; for e in "${DUO_PLAN[@]}"; do [ "${e%%:*}" = "$1" ] && { echo "${e##*:}"; return; }; done; }

# CAP_SKIP_CLEAN=1 keeps the existing frames (e.g. an English-only recapture over the other languages' sets).
for POSTURE in cover inner; do
    [ "${CAP_SKIP_CLEAN:-0}" = 1 ] || rm -rf "$OUT_DIR/iphone-duo-$POSTURE"
    mkdir -p "$OUT_DIR/iphone-duo-$POSTURE"
done

capture_locale() {  # capture_locale <locale or "" for the English base>
    local locale="$1" entry file arg settle nn posture udid dir
    local args=""; [ -n "$locale" ] && args="$(cap_locale_args "$locale")"
    echo "  — ${locale:-en-US}"
    # Warm-up on both panels: the first launch after a fresh install / language change can lose the
    # launch-arg routing race (scene 1 once captured the walkthrough in the iPhone rig).
    for posture in cover inner; do
        udid="$(cap_duo_udid "$posture")"
        cap_terminate_foreign "$udid" "$BUNDLE_ID"
        # shellcheck disable=SC2086
        CAP_EXTRA_LAUNCH_ARGS="-screensMenu $args" cap_launch "$udid" "$BUNDLE_ID"
    done
    sleep 6
    for entry in "${SCENES[@]}"; do
        IFS='|' read -r file arg settle <<<"$entry"
        nn="${file%%-*}"; posture="$(plan_posture "$nn")"
        [ -n "$posture" ] || { echo "  ✗ $file is not in DUO_PLAN" >&2; return 1; }
        udid="$(cap_duo_udid "$posture")"
        dir="$OUT_DIR/iphone-duo-$posture"; [ -n "$locale" ] && dir="$dir/$locale"; mkdir -p "$dir"
        cap_terminate_foreign "$udid" "$BUNDLE_ID"
        # shellcheck disable=SC2086
        CAP_EXTRA_LAUNCH_ARGS="$arg $args" cap_launch "$udid" "$BUNDLE_ID"
        cap_duo_shot "$posture" "$dir/$file.png" "$settle"
    done
}

capture_locale ""
for LOCALE in $(cap_locales); do capture_locale "$LOCALE"; done
for POSTURE in cover inner; do xcrun simctl terminate "$(cap_duo_udid "$POSTURE")" "$BUNDLE_ID" >/dev/null 2>&1 || true; done
echo "✓ Duo captures: $OUT_DIR/iphone-duo-{cover,inner}"
