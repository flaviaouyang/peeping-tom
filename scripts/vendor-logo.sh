#!/bin/sh
# Renders Antigravity's logo, whose colours are blurred shapes that AppKit can't draw from an SVG, into the PNG the app
# bundles: 160 px, eight times its size on the Usage page. The other vendors' logos are paths in VendorLogo.swift.
# Needs Google Chrome.
set -eu
cd "$(dirname "$0")/.."
chrome=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -x "$chrome" ] || { echo "Google Chrome not found at $chrome; set CHROME to its binary" >&2; exit 1; }
out="$PWD/Sources/PeepingTom/Logos/antigravity.png"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp Resources/logos/antigravity.svg "$work/"
printf '<!doctype html><style>html,body{margin:0}img{display:block}</style>' >"$work/page.html"
printf '<img src="antigravity.svg" width="160" height="160">' >>"$work/page.html"
"$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
    --default-background-color=00000000 --window-size=160,160 \
    --screenshot="$out" "file://$work/page.html" 2>/dev/null
echo "$out"
