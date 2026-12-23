#!/bin/sh
# Builds a release PeepingTom.app in build/, for this Mac's architecture or, with --universal, for Apple silicon
# and Intel. Signs it with the certificate named in PEEPING_TOM_SIGN_IDENTITY, with the hardened runtime and a
# secure timestamp as notarization requires, or ad hoc without one.
set -eu
cd "$(dirname "$0")/.."
archs=""
case "${1:-}" in
    --universal) archs="--arch arm64 --arch x86_64" ;;
    "") ;;
    *) echo "usage: $0 [--universal]" >&2; exit 2 ;;
esac
# shellcheck disable=SC2086
swift build --disable-keychain -c release --product PeepingTom $archs
app=build/PeepingTom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
# shellcheck disable=SC2086
products=$(swift build --disable-keychain -c release $archs --show-bin-path)
cp "$products/PeepingTom" "$app/Contents/MacOS/"
if [ -n "$archs" ]; then
    # lipo checks one architecture per call when given a single file.
    for arch in arm64 x86_64; do lipo "$app/Contents/MacOS/PeepingTom" -verify_arch "$arch"; done
fi
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp -R Sources/PeepingTom/Fonts Sources/PeepingTom/Logos Sources/PeepingTom/SceneArt Resources/AppIcon.icns "$app/Contents/Resources/"
sparkle="$app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$app/Contents/Frameworks"
ditto "$products/Sparkle.framework" "$sparkle"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$app/Contents/Resources/Sparkle-LICENSE.txt"
cp .build/checkouts/zstd/LICENSE "$app/Contents/Resources/zstd-LICENSE.txt"
# Only sandboxed apps need Sparkle's XPC services.
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"
# Code inside is signed before what holds it. An ad-hoc build keeps no hardened runtime, which would refuse to load
# a framework without a team.
for code in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    if [ -n "${PEEPING_TOM_SIGN_IDENTITY:-}" ]; then
        codesign --force --options runtime --timestamp --sign "$PEEPING_TOM_SIGN_IDENTITY" "$code"
    else
        codesign --force --sign - "$code"
    fi
done
if [ -n "${PEEPING_TOM_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$PEEPING_TOM_SIGN_IDENTITY" "$app"
else
    # Ad-hoc signing names the app by its code hash, which changes with every build, so macOS would treat each
    # build as a new app and forget where its menu bar icon was dragged. An explicit requirement on the bundle
    # identifier keeps the app's identity the same across builds.
    codesign --force --sign - --requirements '=designated => identifier "io.github.flaviaouyang.peeping-tom"' "$app"
fi
codesign --verify --deep --strict "$app"
echo "$app"
