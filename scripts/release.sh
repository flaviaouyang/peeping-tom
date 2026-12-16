#!/bin/sh
# Builds the release disk image build/PeepingTom-<version>.dmg and its SHA-256 file, with the version from
# Resources/Info.plist and a universal app. Signs the app and the image with the keychain's Developer ID
# Application certificate (or the identity in PEEPING_TOM_SIGN_IDENTITY), then notarizes and staples the image
# with the notarytool keychain profile named in PEEPING_TOM_NOTARY_PROFILE (default: peeping-tom). Last, writes the
# version's section of CHANGELOG.md to build/PeepingTom-<version>.md and the feed the app reads to update itself to
# build/appcast.xml, signed with the keychain's Sparkle key for the account peeping-tom.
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

    notes=build/PeepingTom-$version.md
    mkdir -p build
    awk -v heading="## $version " 'index($0, heading) == 1 { found = 1; next } /^## / { found = 0 } found' \
        CHANGELOG.md | sed '/./,$!d' >"$notes"
    if [ ! -s "$notes" ]; then
        echo "CHANGELOG.md has no section for $version." >&2
        exit 1
    fi
    swift package --disable-keychain resolve >&2
    sparkle=.build/artifacts/sparkle/Sparkle/bin
    key=$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' Resources/Info.plist 2>/dev/null || true)
    if [ -z "$key" ] || [ "$("$sparkle/generate_keys" --account peeping-tom -p)" != "$key" ]; then
        echo "The keychain's Sparkle key for the account peeping-tom is missing, or isn't the one in" >&2
        echo "Resources/Info.plist (SUPublicEDKey). Installed copies read only a feed signed with that one." >&2
        exit 1
    fi
fi
# A failed run must not leave a new image beside an older checksum or feed.
rm -f "$dmg" "$dmg.sha256"
$unsigned || rm -f build/appcast.xml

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

    # After stapling, which changes the image and so its signature. The notes share the image's name, which is how
    # generate_appcast finds them.
    feed=$stage/feed
    mkdir "$feed"
    cp "$dmg" "$notes" "$feed/"
    "$sparkle/generate_appcast" --account peeping-tom --embed-release-notes --maximum-deltas 0 \
        --download-url-prefix "https://github.com/flaviaouyang/peeping-tom/releases/download/v$version/" "$feed" >&2
    if ! grep -q 'sparkle:edSignature=' "$feed/appcast.xml" || ! grep -q 'sparkle-signatures:' "$feed/appcast.xml"; then
        echo "generate_appcast did not sign the update and its feed." >&2
        exit 1
    fi
    cp "$feed/appcast.xml" build/
fi

(cd build && shasum -a 256 "${dmg#build/}" >"${dmg#build/}.sha256")
echo "$dmg"
