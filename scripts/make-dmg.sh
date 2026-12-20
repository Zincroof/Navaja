#!/bin/bash
# Packs build/Navaja.app into build/Navaja-<version>.dmg for a release.
# The copy inside is signed ad hoc: a development certificate carries its owner's email.
#
#   ./scripts/make-dmg.sh [path/to/Navaja.app]
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-build/Navaja.app}"
VERSION=$(grep -E '^[[:space:]]*MARKETING_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
DMG="build/Navaja-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT

ditto "$APP" "$STAGE/Navaja.app"
INNER="$STAGE/Navaja.app"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$INNER/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$INNER/Contents/Info.plist"
xattr -cr "$INNER"
codesign --force --sign - "$INNER/Contents/Frameworks/NowPlayingHelper.dylib"
codesign --force --sign - "$INNER/Contents/MacOS/crispctl"
codesign --force --sign - --entitlements Crisp/Crisp.entitlements "$INNER"
codesign --verify --deep --strict "$INNER"
ln -s /Applications "$STAGE/Applications"

rm -f "$DMG"
hdiutil create -quiet -volname Navaja -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
echo "==> $DMG"
shasum -a 256 "$DMG"
