#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

mkdir -p build
swiftc -parse-as-library -swift-version 5 -o build/amazshot-tests \
    Sources/Core/*.swift \
    Tests/Tests.swift \
    -target arm64-apple-macos14.0

./build/amazshot-tests
