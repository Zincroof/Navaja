#!/bin/bash
# Builds a runnable .app from scratch with the Command Line Tools only (no Xcode,
# no network). Output: build/<name>.app. Installs and launches nothing.
#
#   ./scripts/build-app.sh
#   SIGN_ID="Apple Development" ./scripts/build-app.sh   # stable signature, so the
#                                                        # Accessibility grant survives rebuilds
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${APP_NAME:-Navaja}"
BUNDLE_ID="${BUNDLE_ID:-com.navajaapp.navaja}"
EXE=Navaja
VERSION=$(grep -E '^[[:space:]]*MARKETING_VERSION:' project.yml | head -1 | sed -E 's/.*"([^"]+)".*/\1/')
# Explicit: on macOS 27 swiftc without -target stamps a deployment target above the
# running system and LaunchServices refuses to open the bundle.
TARGET=arm64-apple-macos14.0
APP="build/$NAME.app"

# SwiftUI in the macOS 27 SDK is built on macros whose compiler plugin ships only
# with full Xcode. Without Xcode, use the macOS 26 SDK the Command Line Tools also
# carry and leave out the few macOS 27-only calls (SDK26).
SDK_FLAGS=()
CLT_SDK26=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
case "$(xcode-select -p)" in
    */CommandLineTools) SDK_FLAGS=(-sdk "$CLT_SDK26" -D SDK26) ;;
esac
SIGN_ID="${SIGN_ID:--}"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources" build/obj

echo "==> Compiling app and crispctl ($TARGET)"
clang -c -O2 -fobjc-arc -Wall -Werror -target "$TARGET" Crisp/Services/KeyboardLightBridge.m -o build/obj/KeyboardLightBridge.o
# Loaded by perl, not by the app: see the file.
clang -dynamiclib -O2 -fobjc-arc -fvisibility=hidden -Wall -Werror -arch arm64 -arch arm64e -mmacosx-version-min=14.0 \
    -framework Foundation Sources/NowPlayingHelper/NowPlayingHelper.m -o "$APP/Contents/Frameworks/NowPlayingHelper.dylib"
swiftc -O -swift-version 6 -parse-as-library -target "$TARGET" ${SDK_FLAGS[@]+"${SDK_FLAGS[@]}"} \
    -import-objc-header Crisp/Crisp-Bridging-Header.h \
    -framework AppKit -framework SwiftUI -framework IOKit -framework CoreAudio \
    -Xlinker -undefined -Xlinker dynamic_lookup \
    Crisp/App/*.swift Crisp/Models/*.swift Crisp/Services/*.swift \
    Crisp/Views/*.swift Crisp/Utilities/*.swift build/obj/KeyboardLightBridge.o \
    -o "$APP/Contents/MacOS/$EXE" & app_pid=$!
swiftc -O -swift-version 6 -target "$TARGET" ${SDK_FLAGS[@]+"${SDK_FLAGS[@]}"} \
    Sources/crispctl/*.swift Crisp/Models/CrispControlModel.swift Crisp/Models/BrightnessKeySteps.swift \
    -o "$APP/Contents/MacOS/crispctl" & ctl_pid=$!
wait "$app_pid"; wait "$ctl_pid"

ICONS=Crisp/Assets.xcassets/AppIcon.appiconset
SET=build/obj/AppIcon.iconset; rm -rf "$SET"; mkdir -p "$SET"
for s in 16 32 128 256 512; do
    cp "$ICONS/icon_$s.png" "$SET/icon_${s}x${s}.png"
    cp "$ICONS/icon_$((s * 2)).png" "$SET/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"
# The light and dark icon for macOS 26, compiled from Crisp/AppIcon.icon on GitHub
# (.github/workflows/icon.yml) because that needs Xcode. Older systems use the icns.
cp Crisp/Resources/Assets.car "$APP/Contents/Resources/"

python3 scripts/check-languages.py
LOC=""
for l in $(python3 scripts/xcstrings-compile.py Crisp/Resources/Localizable.xcstrings "$APP/Contents/Resources"); do
    LOC="$LOC<string>$l</string>"
done
# The texts macOS shows when it asks for a permission.
python3 scripts/xcstrings-compile.py Crisp/Resources/InfoPlist.xcstrings "$APP/Contents/Resources" >/dev/null
cp LICENSE ACKNOWLEDGMENTS.md Crisp/Resources/HeadphoneProfiles.bin "$APP/Contents/Resources/"

printf 'APPL????' > "$APP/Contents/PkgInfo"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>$NAME</string>
	<key>CFBundleDisplayName</key><string>$NAME</string>
	<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
	<key>CFBundleExecutable</key><string>$EXE</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundleIconName</key><string>AppIcon</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
	<key>CFBundleDevelopmentRegion</key><string>en</string>
	<key>CFBundleLocalizations</key><array>$LOC</array>
	<key>CFBundleShortVersionString</key><string>$VERSION</string>
	<key>CFBundleVersion</key><string>$VERSION</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSUIElement</key><true/>
	<key>NSLocationWhenInUseUsageDescription</key><string>Used for sunrise and sunset times, only when you click Use My Location.</string>
	<key>NSLocationUsageDescription</key><string>Used for sunrise and sunset times, only when you click Use My Location.</string>
	<key>NSAudioCaptureUsageDescription</key><string>Used to change the volume and sound of apps, and to move the bars at the notch to the music. Nothing is recorded or sent.</string>
	<key>NSBluetoothAlwaysUsageDescription</key><string>Used only to turn Bluetooth off while your Mac sleeps, if you switch that on.</string>
	<key>NSCalendarsFullAccessUsageDescription</key><string>Used only to show today and tomorrow in the notch, if you switch that on. Events are never changed or sent.</string>
	<key>NSMicrophoneUsageDescription</key><string>Used only while you record the screen with the microphone switched on. The recording stays on this Mac.</string>
	<key>NSCameraUsageDescription</key><string>Used only while Camera Mirror is open, to show you yourself. Nothing is recorded or sent.</string>
	<key>NSCameraUseContinuityCameraDeviceType</key><true/>
	<key>NSAppleEventsUsageDescription</key><string>Used to switch Dark Mode with the system's animated transition.</string>
	<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key><string>ca.navaja.configure</string>
			<key>CFBundleURLSchemes</key><array><string>navaja</string></array>
		</dict>
	</array>
</dict>
</plist>
PLIST
plutil -lint -s "$APP/Contents/Info.plist"

xattr -cr "$APP"
# The hardened runtime keeps other programs from loading code into Navaja and using its permissions.
codesign --force --options runtime --sign "$SIGN_ID" "$APP/Contents/Frameworks/NowPlayingHelper.dylib"
codesign --force --options runtime --sign "$SIGN_ID" "$APP/Contents/MacOS/crispctl"
codesign --force --options runtime --sign "$SIGN_ID" --entitlements Crisp/Crisp.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "==> Built $APP ($VERSION)"
