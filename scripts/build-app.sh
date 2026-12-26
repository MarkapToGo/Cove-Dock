#!/bin/bash
# Builds build/Cove Dock.app, for this Mac only.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product CoveDock
app="build/Cove Dock.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/CoveDock" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/*.lproj "$app/Contents/Resources/"
cp Resources/CompiledIcon/* "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"
