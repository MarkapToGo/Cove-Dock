#!/bin/bash
# Puts the built app into /Applications and opens it. The version before stays in build/before, `install.sh back` returns to it.
set -euo pipefail
cd "$(dirname "$0")/.."
new="build/Cove Dock.app" old="/Applications/Cove Dock.app" before="build/before/Cove Dock.app"
[ "${1:-}" = back ] && new="$before"
[ -d "$new" ] || { echo "$new is missing"; exit 1; }
codesign --verify "$new"
ditto "$new" build/next.app
osascript -e 'tell application id "app.cove.Dock" to quit' > /dev/null 2>&1 || true
for _ in {1..30}; do pgrep -f "^$old/" > /dev/null || break; sleep 0.3; done
if pgrep -f "^$old/" > /dev/null; then echo "Cove Dock is still open"; rm -rf build/next.app; exit 1; fi
if [ -d "$old" ]; then
    rm -rf build/before/kept.app; mkdir -p build/before
    mv "$old" build/before/kept.app
fi
mv build/next.app "$old"
[ -d build/before/kept.app ] && { rm -rf "$before"; mv build/before/kept.app "$before"; }
open "$old"
echo "Installed $old"
