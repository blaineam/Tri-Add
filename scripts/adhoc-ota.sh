#!/usr/bin/env bash
#
# Build an ad-hoc (release-testing) IPA and stage it for OTA install on the
# wemiller.com site. Any device whose UDID is registered (see
# scripts/register-device.mjs) and included in the ad-hoc profile can install it
# over the air via Safari — no TestFlight / App Review needed.
#
# Prereq: friend's UDID registered first:
#   ASC_API_KEY_ID=... ASC_API_ISSUER_ID=... \
#     node scripts/register-device.mjs --udid <UDID> --name "Friend iPhone"
#
# Then: ./scripts/adhoc-ota.sh   (then commit+push the github.io repo)
set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1090
source ~/.zshrc 2>/dev/null || true
: "${ASC_API_KEY_ID:?set ASC_API_KEY_ID}"
: "${ASC_API_ISSUER_ID:?set ASC_API_ISSUER_ID}"

P8="$HOME/.appstoreconnect/private_keys/AuthKey_${ASC_API_KEY_ID}.p8"
ARCHIVE="build/TriAdd.xcarchive"
EXPORT="build/adhoc-export"
DIST="$HOME/Documents/scripts/blaineam.github.io/apps/tri-add/dist"
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$P8" \
      -authenticationKeyID "$ASC_API_KEY_ID" -authenticationKeyIssuerID "$ASC_API_ISSUER_ID")

command -v xcodegen >/dev/null && xcodegen generate >/dev/null 2>&1 || true

echo "▸ archiving (Release)…"
rm -rf "$ARCHIVE"
xcodebuild -project Tri-Add.xcodeproj -scheme TriAdd -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" "${AUTH[@]}" archive

echo "▸ exporting ad-hoc IPA + OTA manifest…"
rm -rf "$EXPORT"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$EXPORT" \
  -exportOptionsPlist Distribution/exportOptions-adhoc.plist "${AUTH[@]}"

echo "▸ staging into $DIST"
mkdir -p "$DIST"
cp "$EXPORT/TriAdd.ipa" "$DIST/TriAdd.ipa"
cp "$EXPORT/manifest.plist" "$DIST/manifest.plist"
ICON="TriAdd/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
sips -z 57 57 "$ICON" --out "$DIST/icon-57.png" >/dev/null
sips -z 512 512 "$ICON" --out "$DIST/icon-512.png" >/dev/null

cat > "$DIST/install.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Install Tri-Add</title><style>body{font-family:-apple-system,sans-serif;background:#121218;color:#fff;text-align:center;padding:48px 24px}
a.btn{display:inline-block;margin-top:24px;padding:16px 28px;border-radius:16px;background:linear-gradient(90deg,#33E5F2,#3a7bff);color:#fff;text-decoration:none;font-weight:700;font-size:18px}
.note{color:#9aa;margin-top:20px;font-size:14px;line-height:1.5}</style></head>
<body><h1>🎨 Tri-Add</h1><p>Ad-hoc build — open this page in <b>Safari on your iPhone</b>.</p>
<a class="btn" href="itms-services://?action=download-manifest&url=https://wemiller.com/apps/tri-add/dist/manifest.plist">Install Tri-Add</a>
<p class="note">After it installs, go to Settings → General → VPN &amp; Device Management and trust the developer if prompted.</p></body></html>
HTML

echo ""
echo "✓ staged. Now: cd ~/Documents/scripts/blaineam.github.io && git add apps/tri-add/dist && git commit -m 'Tri-Add ad-hoc OTA' && git push"
echo ""
echo "  Install page : https://wemiller.com/apps/tri-add/dist/install.html"
echo "  Direct link  : itms-services://?action=download-manifest&url=https://wemiller.com/apps/tri-add/dist/manifest.plist"
