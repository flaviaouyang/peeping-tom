#!/bin/sh
# Builds a universal (Apple silicon and Intel) release PeepingTom.app in build/. Signs it with the certificate
# named in PEEPING_TOM_SIGN_IDENTITY, with the hardened runtime and a secure timestamp as notarization requires,
# or ad hoc without one.
set -eu
cd "$(dirname "$0")/.."
archs="--arch arm64 --arch x86_64"
# shellcheck disable=SC2086
swift build -c release --product PeepingTom $archs
app=build/PeepingTom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
# shellcheck disable=SC2086
cp "$(swift build -c release $archs --show-bin-path)/PeepingTom" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp -R Sources/PeepingTom/Fonts Sources/PeepingTom/SceneArt "$app/Contents/Resources/"
if [ -n "${PEEPING_TOM_SIGN_IDENTITY:-}" ]; then
    codesign --force --options runtime --timestamp --sign "$PEEPING_TOM_SIGN_IDENTITY" "$app"
else
    # Ad-hoc signing names the app by its code hash, which changes with every build, so macOS would treat each
    # build as a new app and forget where its menu bar icon was dragged. An explicit requirement on the bundle
    # identifier keeps the app's identity the same across builds.
    codesign --force --sign - --requirements '=designated => identifier "io.github.flaviaouyang.peeping-tom"' "$app"
fi
echo "$app"
