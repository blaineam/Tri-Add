#!/bin/bash
set -euo pipefail

# Stop at once when this version is already on sale (shared guard, pinned). Goes on if it can't be fetched.
if guard=$(curl -fsSL --max-time 20 https://raw.githubusercontent.com/blaineam/ark/269cfb610acf7041a0ebe5f9124fed78f88bf99e/ci/xcc-version-guard.sh); then
  bash -c "$guard" xcc-version-guard "${CI_PRIMARY_REPOSITORY_PATH:-.}" || exit 1
fi

# ---- docs-only guard ------------------------------------------------------
# Mirrors the workflow's Files-and-Folders start condition in App Store Connect
# (that filter is the real gate; this is belt-and-braces for what it misses).
# If EVERY file changed in this commit is docs / screenshots / store metadata,
# there is nothing to build.
#
# NOTE: exiting non-zero is the ONLY way to stop an Xcode Cloud run early. A run
# that ends with the banner below is a DELIBERATE SKIP, not a broken build.
__REPO="${CI_PRIMARY_REPOSITORY_PATH:-$(pwd)}"
if ( cd "$__REPO" && git rev-parse HEAD~1 >/dev/null 2>&1 ); then
    __CHANGED="$(cd "$__REPO" && git diff --name-only HEAD~1 HEAD || true)"
    __RELEVANT="$(printf '%s\n' "$__CHANGED" | grep -vE '(^|/)(docs|screenshots|appstore|AppStore|Documentation|\.claude)/|\.(md|monkr)$|(^|/)(\.gitignore|\.local-ci\.conf|\.local-screenshots\.conf|knox\.config\.mjs|soren\.config\.mjs|changelog\.txt|build\.log)$' || true)"
    if [ -n "$__CHANGED" ] && [ -z "$__RELEVANT" ]; then
        echo "=============================================================="
        echo "  BUILD SKIPPED — this is NOT a failure."
        echo "  Every file in this commit is docs/screenshots/metadata:"
        printf '%s\n' "$__CHANGED" | sed 's/^/    /'
        echo "  Nothing here affects the app binary, so the run stops now"
        echo "  instead of burning compute minutes and uploading a build."
        echo "=============================================================="
        exit 1
    fi
fi
# ---- end docs-only guard --------------------------------------------------

# Xcode Cloud post-clone script.
# Installs XcodeGen and generates the Xcode project so Xcode Cloud can build
# the Tri-Add scheme (project.yml is the source of truth; the .xcodeproj is
# gitignored).

echo "=== Tri-Add: Xcode Cloud Post-Clone ==="

# project.yml consumes two local path packages that live in sibling public repos
# (../Tether/swift/TetherKit and ../_shared/MillerSuite). A clean Xcode Cloud clone
# has neither, so fetch them next to the checkout, pinned for reproducible builds.
# Bump a pin deliberately when Tri-Add needs a newer package.
TETHER_REF="aed5599feb1ecf245f0068e6895514286bcea0d4"
ARK_REF="17dcf0e9df52be466a12d7920c6997fd96a909c5"   # blaineam/ark with the showcase paywall (public package; the app registry ships in-app)
__SIBLINGS="$(cd "$CI_PRIMARY_REPOSITORY_PATH/.." && pwd)"
fetch_sibling() { # <dir> <url> <ref>
    rm -rf "$__SIBLINGS/$1"
    git clone --quiet "$2" "$__SIBLINGS/$1"
    git -C "$__SIBLINGS/$1" checkout --quiet "$3"
}
fetch_sibling Tether https://github.com/blaineam/Tether.git "$TETHER_REF"
fetch_sibling _shared https://github.com/blaineam/ark.git "$ARK_REF"
test -f "$__SIBLINGS/_shared/MillerSuite/Package.swift" || { echo "MillerSuite missing from Ark@$ARK_REF"; exit 1; }
test -f "$__SIBLINGS/Tether/swift/TetherKit/Package.swift" || { echo "TetherKit missing from Tether@$TETHER_REF"; exit 1; }

# The private suite registry (the public package no longer lists the apps): supplied as the
# MILLER_SUITE_REGISTRY_B64 Xcode Cloud secret; falls back to the committed copy.
bash "$CI_PRIMARY_REPOSITORY_PATH/scripts/sync-suite-registry.sh" || true

echo "Installing XcodeGen..."
brew install xcodegen

echo "Generating Xcode project..."
cd "$CI_PRIMARY_REPOSITORY_PATH"
xcodegen generate

echo "=== Post-clone complete ==="
