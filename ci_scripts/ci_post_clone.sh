#!/bin/bash
set -euo pipefail

# Xcode Cloud post-clone script.
# Installs XcodeGen and generates the Xcode project so Xcode Cloud can build
# the Tri-Add scheme (project.yml is the source of truth; the .xcodeproj is
# gitignored).

echo "=== Tri-Add: Xcode Cloud Post-Clone ==="

echo "Installing XcodeGen..."
brew install xcodegen

echo "Generating Xcode project..."
cd "$CI_PRIMARY_REPOSITORY_PATH"
xcodegen generate

echo "=== Post-clone complete ==="
