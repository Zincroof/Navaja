#!/bin/bash
# Packs build/Navaja.app for a release. Publishes nothing. Makes in build/release:
#   Navaja-<version>.dmg   the app, a link to Applications, and first-launch help
#   install.sh             the Terminal installer for exactly this DMG
#   navaja.rb              the Homebrew cask for exactly this DMG
#
#   ./scripts/make-dmg.sh [path/to/Navaja.app]
#
# Signs with "Navaja Release" (scripts/make-signing-cert.sh) and falls back to ad hoc.
# Never with an Apple Development certificate: that one carries its owner's email.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-build/Navaja.app}"
VERSION=$(grep -E '^[[:space:]]*MARKETING_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "Unexpected version: $VERSION" >&2; exit 1; }
TAG="${TAG:-v$VERSION}"
[[ "$TAG" =~ ^v[0-9A-Za-z.-]+$ ]] || { echo "Unexpected tag: $TAG" >&2; exit 1; }
BASE_URL="${BASE_URL:-https://github.com/Zincroof/Navaja/releases/download/$TAG}"
OUT=build/release
DMG="$OUT/Navaja-$VERSION.dmg"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT"

# The hardened runtime keeps other programs from loading code into Navaja.
SIGN=(--force --options runtime)
[ -z "${KEYCHAIN:-}" ] || SIGN+=(--keychain "$KEYCHAIN")
CERT=$(security find-certificate -c "Navaja Release" -Z ${KEYCHAIN:+"$KEYCHAIN"} 2>/dev/null | awk '/^SHA-1/{print $NF; exit}' || true)
if [ -n "$CERT" ]; then
    SIGN+=(--sign "$CERT")
else
    echo "warning: no \"Navaja Release\" certificate, signing ad hoc. macOS will ask for" >&2
    echo "         every permission again after each update. See scripts/make-signing-cert.sh" >&2
    SIGN+=(--sign -)
fi

ditto "$APP" "$STAGE/Navaja.app"
INNER="$STAGE/Navaja.app"
plutil -replace CFBundleShortVersionString -string "$VERSION" "$INNER/Contents/Info.plist"
plutil -replace CFBundleVersion -string "$VERSION" "$INNER/Contents/Info.plist"
xattr -cr "$INNER"
codesign "${SIGN[@]}" "$INNER/Contents/Frameworks/NowPlayingHelper.dylib"
codesign "${SIGN[@]}" "$INNER/Contents/MacOS/crispctl"
codesign "${SIGN[@]}" --entitlements Crisp/Crisp.entitlements "$INNER"
codesign --verify --deep --strict "$INNER"
AUTHORITY=$(codesign -dvv "$INNER" 2>&1 | grep '^Authority=' || true)
if [[ "$AUTHORITY" == *@* ]]; then
    echo "The signature contains an email address. Stopped." >&2; exit 1
fi
# Read whole first: with pipefail, a pipe that grep -q closes early counts as a failure.
DETAILS=$(codesign -dvv "$INNER" 2>&1)
grep -q 'flags=.*runtime' <<< "$DETAILS" || { echo "The hardened runtime is off." >&2; exit 1; }
REQUIREMENT=$(codesign -d -r- "$INNER" 2>/dev/null | sed -n 's/^#* *designated => //p')
[ -n "$REQUIREMENT" ] || { echo "No signing requirement found." >&2; exit 1; }
ln -s /Applications "$STAGE/Applications"
cp "packaging/How to Open Navaja.html" "$STAGE/"

rm -f "$DMG"
hdiutil create -quiet -volname Navaja -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG"
hdiutil verify -quiet "$DMG"
SHA=$(shasum -a 256 "$DMG" | cut -d' ' -f1)

fill() {
    V="$VERSION" T="$TAG" U="$BASE_URL" H="$SHA" R="$REQUIREMENT" /usr/bin/perl -pe \
        's/\@VERSION\@/$ENV{V}/g; s/\@TAG\@/$ENV{T}/g; s/\@BASE_URL\@/$ENV{U}/g; s/\@SHA256\@/$ENV{H}/g; s/\@REQUIREMENT\@/$ENV{R}/g' "$1"
}
fill packaging/install.sh.in > "$OUT/install.sh"
fill packaging/navaja.rb.in > "$OUT/navaja.rb"
bash -n "$OUT/install.sh"
echo "==> $OUT: $(basename "$DMG"), install.sh, navaja.rb"
echo "    SHA-256 $SHA"
