#!/bin/bash
# Runs CrispTests. With Xcode, through xcodebuild; without it, against a small XCTest
# stand-in (scripts/test-shim), since the Command Line Tools ship no XCTest.
set -euo pipefail
cd "$(dirname "$0")/.."
if [ -d /Applications/Xcode.app ] && command -v xcodegen >/dev/null; then
    xcodegen generate
    exec xcodebuild -quiet test -project Crisp.xcodeproj -scheme Crisp \
        -destination 'platform=macOS' CODE_SIGNING_ALLOWED=NO SWIFT_TREAT_WARNINGS_AS_ERRORS=YES
fi
OUT=build/tests; mkdir -p "$OUT"
# The model sources are the ones project.yml lists for CrispTests.
SOURCES=$(awk '/^  CrispTests:/{t=1} /^schemes:/{t=0} t && /path: Crisp\//{print $3}' project.yml)
TARGET=arm64-apple-macos14.0
# Static, in one executable: the shim finds test classes by image.
swiftc -swift-version 5 -parse-as-library -target "$TARGET" -module-name XCTest -emit-module \
    -emit-module-path "$OUT/XCTest.swiftmodule" -emit-object -o "$OUT/XCTest.o" scripts/test-shim/XCTest.swift
echo 'import XCTest
runAllTests()' > "$OUT/main.swift"
# shellcheck disable=SC2086 # SOURCES is a list of files
swiftc -swift-version 6 -suppress-warnings -target "$TARGET" -I "$OUT" -module-name CrispTests \
    "$OUT/main.swift" CrispTests/*.swift $SOURCES "$OUT/XCTest.o" -o "$OUT/run"
"$OUT/run"
