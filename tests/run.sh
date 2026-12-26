#!/bin/zsh
# Runs the extraction engine against real archives.
set -e
cd "$(dirname "$0")/.."
mkdir -p build
swiftc -swift-version 5 -target arm64-apple-macos14.0 Sources/Engine.swift tests/main.swift -o build/tests
build/tests "$PWD"
