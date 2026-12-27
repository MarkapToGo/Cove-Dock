#!/bin/bash
# Builds build/Cove Dock.app. Needs only Apple's command line tools.
set -euo pipefail
cd "$(dirname "$0")/.."

# COVE_ARCHS="arm64 x86_64" builds for Apple silicon and Intel in one app. Without it, only for this Mac.
flags=(-c release)
for arch in ${COVE_ARCHS:-}; do flags+=(--arch "$arch"); done
swift build "${flags[@]}" --product CoveDock
app="build/Cove Dock.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "${flags[@]}" --show-bin-path)/CoveDock" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
# A release sets both. The build number has to grow with every release.
[ -z "${COVE_VERSION:-}" ] || plutil -replace CFBundleShortVersionString -string "$COVE_VERSION" "$app/Contents/Info.plist"
[ -z "${COVE_BUILD:-}" ] || plutil -replace CFBundleVersion -string "$COVE_BUILD" "$app/Contents/Info.plist"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Resources/CompiledIcon/* "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
