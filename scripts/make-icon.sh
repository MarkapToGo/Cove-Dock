#!/bin/bash
# Compiles Resources/AppIcon.icon (open it in Icon Composer to change it) into Resources/CompiledIcon.
# Needs Xcode. The result is kept, so building the app itself does not.
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${XCODE:-/Volumes/NVMe/Applications/Xcode.app}/Contents/Developer"
out=Resources/CompiledIcon
mkdir -p "$out"
"$DEVELOPER_DIR/usr/bin/actool" Resources/AppIcon.icon --compile "$out" --platform macosx --minimum-deployment-target 26.0 \
    --app-icon AppIcon --output-partial-info-plist "$out/partial.plist" > /dev/null
rm "$out/partial.plist"
ls "$out"
