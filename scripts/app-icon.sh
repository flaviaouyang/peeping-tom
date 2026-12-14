#!/bin/sh
# Rebuilds Resources/AppIcon.icns from Resources/AppIcon.svg. The SVG holds the approved 32-unit drawing on the macOS
# icon grid: an 832-pixel tile with a 96-pixel margin in a 1024 canvas, so a unit is a whole 26 pixels at 1024 and 13
# at 512. Each size is rendered from the vector by Google Chrome, which keeps the drawing's crisp edges at small sizes
# as the approved specimen showed them, then iconutil packs the set. Needs Google Chrome; the bundle only copies the
# committed .icns.
set -eu
cd "$(dirname "$0")/.."
chrome=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -x "$chrome" ] || { echo "Google Chrome not found at $chrome; set CHROME to its binary" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp Resources/AppIcon.svg "$work/"
mkdir "$work/AppIcon.iconset"
for size in 16 32 64 128 256 512 1024; do
    printf '<!doctype html><style>html,body{margin:0;background:transparent}img{display:block}</style>' >"$work/$size.html"
    printf '<img src="AppIcon.svg" width="%s" height="%s">' "$size" "$size" >>"$work/$size.html"
    "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
        --default-background-color=00000000 --window-size="$size,$size" \
        --screenshot="$work/$size.png" "file://$work/$size.html" 2>/dev/null
done
for size in 16 32 128 256 512; do
    cp "$work/$size.png" "$work/AppIcon.iconset/icon_${size}x${size}.png"
    cp "$work/$((size * 2)).png" "$work/AppIcon.iconset/icon_${size}x${size}@2x.png"
done
iconutil --convert icns --output Resources/AppIcon.icns "$work/AppIcon.iconset"
echo Resources/AppIcon.icns
