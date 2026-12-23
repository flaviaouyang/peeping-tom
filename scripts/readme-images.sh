#!/bin/sh
# Rebuilds the README's three picture rows in docs/readme/ from the snapshots in docs/screenshots/, framed in the
# product page's day and night panels. Run it after the screenshots change. Needs Google Chrome.
set -eu
cd "$(dirname "$0")/.."
chrome=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
[ -x "$chrome" ] || { echo "Google Chrome not found at $chrome; set CHROME to its binary" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp docs/screenshots/*.png "$work/"

# Writes a row of two panels: row <name> <left panel> <left image> <right panel> <right image>.
row() {
    cat >"$work/$1.html" <<EOF
<!doctype html>
<style>
html,body{margin:0;background:transparent}
main{display:grid;grid-template-columns:1fr 1fr;gap:8px;width:880px}
div{display:grid;place-items:center;padding:44px 0;border-radius:16px}
.day{background:linear-gradient(155deg,#e0e4f6,#b9bce0)}
.night{background:linear-gradient(135deg,#30377c,#191d52)}
img{display:block;width:340px;height:auto;border-radius:4%;filter:drop-shadow(0 16px 22px #0003)}
.day img{outline:1px solid #b9bce0}
.night img{outline:1px solid #ffffff26}
</style>
<main><div class="$2"><img src="$3"></div><div class="$4"><img src="$5"></div></main>
EOF
    "$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
        --default-background-color=00000000 --window-size=880,598 \
        --screenshot="$work/$1.png" "file://$work/$1.html" 2>/dev/null
    cp "$work/$1.png" "docs/readme/$1.png"
    echo "docs/readme/$1.png"
}

row schedule day schedule-indigo-light.png night schedule-indigo-dark.png
row disk-usage night disk-indigo-light.png day usage-indigo-light.png
row details day job-details-indigo-light.png night keep-awake-indigo-light.png
