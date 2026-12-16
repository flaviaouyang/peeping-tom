#!/bin/sh
# Runs every local check: the product page's download link, formatting, then a build of all targets and the tests.
set -eu
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)
if ! grep -q "releases/download/v$version/PeepingTom-$version.dmg\"" docs/index.html; then
    echo "docs/index.html: the Download link does not point at the $version disk image" >&2
    exit 1
fi
swift format lint --strict -r Sources Tests Package.swift
# With only the Command Line Tools, incremental test builds lose the Swift Testing
# macro plugin unless its folder is passed explicitly.
plugins=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [ -d "$plugins" ]; then
    swift test --disable-keychain -Xswiftc -plugin-path -Xswiftc "$plugins"
else
    swift test --disable-keychain
fi
