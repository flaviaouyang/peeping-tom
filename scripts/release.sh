#!/bin/sh
# Builds the release disk image build/PeepingTom-<version>.dmg and its SHA-256 file, with the version from
# Resources/Info.plist and a universal app. Signs the app and the image with the keychain's Developer ID
# Application certificate (or the identity in PEEPING_TOM_SIGN_IDENTITY), then notarizes and staples the image
# with the notarytool keychain profile named in PEEPING_TOM_NOTARY_PROFILE (default: peeping-tom).
#
# --unsigned packages the ad-hoc signed app in an unsigned image named PeepingTom-<version>-unsigned.dmg, without
# the certificate or notarization, to test the packaging. Never publish it.
set -eu
cd "$(dirname "$0")/.."
unsigned=false
case "${1:-}" in
    --unsigned) unsigned=true ;;
    "") ;;
    *) echo "usage: $0 [--unsigned]" >&2; exit 2 ;;
esac
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)

if $unsigned; then
    unset PEEPING_TOM_SIGN_IDENTITY
    dmg=build/PeepingTom-$version-unsigned.dmg
else
    dmg=build/PeepingTom-$version.dmg
    # The certificate's hash, not its name: a renewed certificate keeps the name, which codesign finds ambiguous.
    identity=${PEEPING_TOM_SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
        | sed -nE 's/^ *[0-9]+\) ([0-9A-F]{40}) "Developer ID Application: .*/\1/p' | head -1)}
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
# A failed run must not leave a new image beside an older checksum.
rm -f "$dmg" "$dmg.sha256"

./scripts/bundle.sh --universal >&2
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
cp -R build/PeepingTom.app "$stage/Peeping Tom.app"
ln -s /Applications "$stage/Applications"
hdiutil create -volname "Peeping Tom" -srcfolder "$stage" -format UDZO "$dmg" >&2

if ! $unsigned; then
    codesign --force --timestamp --sign "$identity" "$dmg"
    if ! result=$(xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait --output-format json); then
        echo "notarytool failed: $result" >&2
        exit 1
    fi
    status=$(printf '%s' "$result" | plutil -extract status raw -o - - 2>/dev/null || true)
    if [ "$status" != "Accepted" ]; then
        echo "Notarization failed: $result" >&2
        echo "Read Apple's log with: xcrun notarytool log <id> --keychain-profile $profile" >&2
        exit 1
    fi
    xcrun stapler staple "$dmg" >&2
    xcrun stapler validate "$dmg" >&2
    spctl --assess --type open --context context:primary-signature --verbose "$dmg" >&2
fi

(cd build && shasum -a 256 "${dmg#build/}" >"${dmg#build/}.sha256")
echo "$dmg"
