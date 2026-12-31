#!/usr/bin/env bash
# The released version (2.5.1) keeps its data when this build is installed over it.
# For a throwaway CI machine: run from the folder above Tri-Add; it checks out and builds both.
set -euo pipefail
OLD_COMMIT=cda7c5d
ID=com.cenode.Tri-Add
ROOT=$PWD
pin() { git -C "$ROOT/Tri-Add" show "$1:ci_scripts/ci_post_clone.sh" | sed -n "s/^$2=\"\([0-9a-f]\{40\}\)\".*/\1/p"; }
fetch() { git init -q "$1"; git -C "$1" fetch -q --depth 1 "https://github.com/$2" "$3"; git -C "$1" checkout -q FETCH_HEAD; }

mkdir -p old new
git -C Tri-Add worktree add -q --detach "$ROOT/old/Tri-Add" "$OLD_COMMIT"
git -C Tri-Add worktree add -q --detach "$ROOT/new/Tri-Add" HEAD
for v in old new; do
  ref=$OLD_COMMIT; [ "$v" = new ] && ref=HEAD
  fetch "$v/_shared" blaineam/ark "$(pin $ref ARK_REF)"
  fetch "$v/Tether" blaineam/Tether "$(pin $ref TETHER_REF)"
done
[ -d tools ] || fetch tools blaineam/ark "${TOOLS_REF:-0bc925abd9a8e0cfef2ceb919b2bd1502523b9e5}"
bash tools/ci/pipeline/install-xcodegen.sh
export PATH="$HOME/.ark-tools/xcodegen-2.49.0/xcodegen/bin:$PATH"

D=$(xcrun simctl create "Tri-Add upgrade" com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro)
for v in old new; do
  (cd $v/Tri-Add && xcodegen generate >/dev/null && xcodebuild build -quiet -project Tri-Add.xcodeproj -scheme TriAdd \
    -destination "platform=iOS Simulator,id=$D" -derivedDataPath "$ROOT/dd-$v" \
    -skipPackagePluginValidation -skipMacroValidation CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=-)
done
xcrun simctl bootstatus "$D" -b >/dev/null

app() { find "$ROOT/dd-$1/Build/Products/Debug-iphonesimulator" -maxdepth 1 -name '*.app' ! -name '*Runner*' | head -1; }
version() { echo "$(plutil -extract CFBundleShortVersionString raw "$1/Info.plist") ($(plutil -extract CFBundleVersion raw "$1/Info.plist"))"; }
prefs() {
  local g; g=$(xcrun simctl get_app_container "$D" $ID group.com.cenode.Tri-Add 2>/dev/null) || g=$(xcrun simctl get_app_container "$D" $ID data)
  echo "$g/Library/Preferences/group.com.cenode.Tri-Add"
}
KEYS="bestScore=-int=4321 bestLevel=-int=17 lumens=-int=250 tutorialDone=-bool=true packs.look=-string=neon sfxEnabled=-bool=false"
dump() { for k in $KEYS; do n=${k%%=*}; echo "$n=$(xcrun simctl spawn "$D" defaults read "$(prefs)" "triadd.$n" 2>&1 | tail -1)"; done; }

xcrun simctl install "$D" "$(app old)"; echo "old: $(version "$(app old)")"
xcrun simctl launch "$D" $ID >/dev/null; sleep 10; xcrun simctl terminate "$D" $ID
for k in $KEYS; do IFS='=' read -r n t val <<<"$k"; xcrun simctl spawn "$D" defaults write "$(prefs)" "triadd.$n" "$t" "$val"; done
xcrun simctl launch "$D" $ID >/dev/null; sleep 10; xcrun simctl terminate "$D" $ID
before=$(dump)

xcrun simctl install "$D" "$(app new)"; echo "new: $(version "$(app new)")"
pid=$(xcrun simctl launch "$D" $ID | awk '{print $NF}'); sleep 15
kill -0 "$pid" || { echo "::error::the new build stopped after launching over old data"; exit 1; }
xcrun simctl terminate "$D" $ID
after=$(dump)

printf 'before:\n%s\nafter:\n%s\n' "$before" "$after"
[ "$before" = "$after" ] || { echo "::error::data changed across the update"; exit 1; }
[ "$(grep -c 'does not exist' <<<"$after")" = 0 ] || { echo "::error::data is missing"; exit 1; }
echo "2.5.1 data kept"
