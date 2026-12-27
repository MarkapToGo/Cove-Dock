#!/bin/bash
# Draws the pictures of the GitHub page into docs/pictures. Needs Google Chrome.
# top.png is a real picture of the Dock in front of a drawn bay, so the terminal needs the right to record the screen.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p docs/pictures
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
draw() { # <page> <width> <height> <scale> <picture>
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --user-data-dir="$work/chrome" --allow-file-access-from-files --hide-scrollbars \
        --force-device-scale-factor="$4" --default-background-color=00000000 --window-size="$2,$3" --screenshot="$5" "file://$PWD/scripts/pictures/$1" 2>/dev/null
}
draw features.html 1300 2073 2 "$PWD/docs/pictures/features.png"
draw bay.html 1300 600 2 "$work/bay.png"
draw "bay.html#photos" 960 600 1 "$work/photos.png"
draw "bay.html#letters" 960 600 1 "$work/letters.png"
cp ../Cove-Folder/docs/list.png "$work/list.png" 2>/dev/null || cp "$work/letters.png" "$work/list.png"
DOCK_PAGE="$work" swift test --filter drawThePictureForThePage >/dev/null
cp "$work/top.png" docs/pictures/top.png
echo "Drew docs/pictures"
