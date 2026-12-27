#!/bin/bash
# Builds everything a release needs into build/release: the installer, and the signed download for updates.
# Usage: scripts/make-release.sh <version> [build number]. The keys come from the environment or the login keychain.
set -euo pipefail
cd "$(dirname "$0")/.."
version=${1:?Which version?}
COVE_ARCHS="${COVE_ARCHS-arm64 x86_64}" COVE_VERSION="$version" COVE_BUILD="${2:-1}" scripts/build-signed.sh
# With another certificate every user would lose the permissions they gave.
codesign -d -r- "build/Cove Dock.app" 2>&1 | grep -q 'certificate leaf = H"937cdf79247d1c0f4d87fe483b52d1be1f800a62"' || { echo "Signed with another certificate than before"; exit 1; }
scripts/make-dmg.sh
rm -rf build/release; mkdir -p build/release
cp build/Cove-Dock.dmg build/release/
ditto -c -k --keepParent "build/Cove Dock.app" build/release/Cove-Dock.zip
COVE_UPDATE_KEY="${COVE_UPDATE_KEY:-$(security find-generic-password -s "Cove update signing key" -w 2>/dev/null || true)}" \
    swift scripts/sign-update.swift "$version" build/release/Cove-Dock.zip build/release
ls -lh build/release
