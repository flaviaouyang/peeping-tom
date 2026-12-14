#!/bin/sh
# Renders the product page's PNG icons from docs/icon.svg, for browsers that don't use an SVG favicon: icon-64.png
# (twice the 32-unit drawing, so its crisp edges stay whole pixels) and apple-touch-icon.png (six times, on the tile's
# colour, since iOS and Safari round the corners themselves). Needs Google Chrome.
set -eu
cd "$(dirname "$0")/.."
chrome=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -x "$chrome" ] || { echo "Google Chrome not found at $chrome; set CHROME to its binary" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp docs/icon.svg "$work/"
render() { # size, background, output
    printf '<!doctype html><style>html,body{margin:0;background:%s}img{display:block}</style>' "$2" >"$work/page.html"
    printf '<img src="icon.svg" width="%s" height="%s">' "$1" "$1" >>"$work/page.html"
    "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 \
        --default-background-color=00000000 --window-size="$1,$1" \
        --screenshot="$3" "file://$work/page.html" 2>/dev/null
    echo "$3"
}
render 64 transparent docs/icon-64.png
render 192 '#e0e4f6' docs/apple-touch-icon.png
