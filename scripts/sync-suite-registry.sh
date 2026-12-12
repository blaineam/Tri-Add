#!/bin/bash
# Writes the private Miller Suite app registry into the bundle resources.
# Sources, first found wins:
#   $MILLER_SUITE_REGISTRY_B64 (Xcode Cloud secret env var), then ../_private/miller-suite-registry.json.
# If neither is present the registry already committed at TriAdd/Resources is left as it is, so a
# build never ships without one (without it Player Won fails closed and never unlocks).
set -euo pipefail
cd "$(dirname "$0")/.."
DEST="TriAdd/Resources/miller-suite-registry.json"
if [ -n "${MILLER_SUITE_REGISTRY_B64:-}" ]; then
    printf '%s' "$MILLER_SUITE_REGISTRY_B64" | base64 --decode > "$DEST.tmp"
    python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d.get("games") and "utilities" in d' "$DEST.tmp" \
        && mv "$DEST.tmp" "$DEST" && echo "→ registry written from MILLER_SUITE_REGISTRY_B64" \
        || { rm -f "$DEST.tmp"; echo "! MILLER_SUITE_REGISTRY_B64 is not a valid registry; keeping $DEST" >&2; }
elif [ -f "../_private/miller-suite-registry.json" ]; then
    cp "../_private/miller-suite-registry.json" "$DEST"
    echo "→ registry copied from ../_private"
else
    echo "→ no registry source; keeping committed $DEST"
fi
