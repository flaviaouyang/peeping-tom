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
codesign --force --sign - "$app"
echo "$app"
