#!/bin/sh
# Runs every local check: formatting, a build of all targets, and the tests.
set -eu
cd "$(dirname "$0")/.."
swift format lint --strict -r Sources Tests Package.swift
swift build
swift test
