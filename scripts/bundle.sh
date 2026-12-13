#!/bin/sh
# Builds a release PeepingTom.app in build/ with an ad-hoc signature.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product PeepingTom
app=build/PeepingTom.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/PeepingTom" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
cp -R Sources/PeepingTom/Fonts Sources/PeepingTom/SceneArt "$app/Contents/Resources/"
# Ad-hoc signing names the app by its code hash, which changes with every build, so macOS would treat each
# build as a new app and forget where its menu bar icon was dragged. An explicit requirement on the bundle
# identifier keeps the app's identity the same across builds.
codesign --force --sign - --requirements '=designated => identifier "io.github.flaviaouyang.peeping-tom"' "$app"
echo "$app"
