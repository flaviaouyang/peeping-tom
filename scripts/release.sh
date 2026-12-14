#!/bin/sh
# Builds the release disk image build/PeepingTom-<version>.dmg and its SHA-256 file, with the version from
# Resources/Info.plist. Signs the app and the image with the keychain's Developer ID Application certificate (or
# the one named in PEEPING_TOM_SIGN_IDENTITY), then notarizes and staples the image with the notarytool keychain
# profile named in PEEPING_TOM_NOTARY_PROFILE (default: peeping-tom).
#
# --unsigned builds an ad-hoc signed image without notarizing, to test the packaging. Never publish it.
set -eu
cd "$(dirname "$0")/.."
unsigned=false
case "${1:-}" in
    --unsigned) unsigned=true ;;
    "") ;;
    *) echo "usage: $0 [--unsigned]" >&2; exit 2 ;;
esac
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
dmg=build/PeepingTom-$version.dmg

if $unsigned; then
    unset PEEPING_TOM_SIGN_IDENTITY
else
    identity=${PEEPING_TOM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
        | sed -nE 's/.*"(Developer ID Application: [^"]*)".*/\1/p' | head -1)}
    if [ -z "$identity" ]; then
        echo "No Developer ID Application certificate in the keychain. Install one, or set" >&2
        echo "PEEPING_TOM_SIGN_IDENTITY; pass --unsigned for a test image." >&2
        exit 1
    fi
    profile=${PEEPING_TOM_NOTARY_PROFILE:-peeping-tom}
    if ! xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
        echo "No working notarytool keychain profile \"$profile\". Create it with:" >&2
        echo "  xcrun notarytool store-credentials $profile --apple-id <Apple ID> --team-id <team ID>" >&2
        exit 1
    fi
    export PEEPING_TOM_SIGN_IDENTITY="$identity"
fi

./scripts/bundle.sh >&2
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R build/PeepingTom.app "$stage/Peeping Tom.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Peeping Tom" -srcfolder "$stage" -format UDZO -ov "$dmg" >&2

if ! $unsigned; then
    codesign --force --timestamp --sign "$identity" "$dmg"
    result=$(xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format json)
    case "$result" in
        *'"status":"Accepted"'*) ;;
        *)
            echo "Notarization failed: $result" >&2
            echo "Read Apple's log with: xcrun notarytool log <id> --keychain-profile $profile" >&2
            exit 1
            ;;
    esac
    xcrun stapler staple "$dmg" >&2
    spctl --assess --type open --context context:primary-signature --verbose "$dmg" >&2
fi

(cd build && shasum -a 256 "${dmg#build/}" >"${dmg#build/}.sha256")
echo "$dmg"
