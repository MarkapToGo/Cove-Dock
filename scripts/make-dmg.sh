#!/bin/bash
# Packs build/Cove Dock.app into the installer build/Cove-Dock.dmg. Run build-app.sh first.
set -euo pipefail
# Tools from the internet run below. They have no business with the keys of a release.
unset COVE_UPDATE_KEY COVE_CERTIFICATE COVE_CERTIFICATE_PASSWORD
cd "$(dirname "$0")/.."
[ -d "build/Cove Dock.app" ] || { echo "Run scripts/build-app.sh first."; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
# dmgbuild arranges the window without needing Finder, so it works on build machines too.
python3 -m venv "$work/python"
"$work/python/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==1.6.5"
swift scripts/dmg-background.swift "$work"
rm -f build/Cove-Dock.dmg
"$work/python/bin/dmgbuild" -s scripts/dmg-settings.py -D root="$PWD" -D background="$work/background.png" "Cove Dock" build/Cove-Dock.dmg > /dev/null
hdiutil verify -quiet build/Cove-Dock.dmg
echo "Built build/Cove-Dock.dmg"
