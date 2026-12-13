#!/bin/sh
# Runs every local check: formatting, then a build of all targets and the tests.
set -eu
cd "$(dirname "$0")/.."
swift format lint --strict -r Sources Tests Package.swift
# With only the Command Line Tools, incremental test builds lose the Swift Testing
# macro plugin unless its folder is passed explicitly.
plugins=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
if [ -d "$plugins" ]; then
    swift test -Xswiftc -plugin-path -Xswiftc "$plugins"
else
    swift test
fi
