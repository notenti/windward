#!/bin/bash
# Build "Windward.app" (a menu bar live wallpaper) into dist/.
# Needs macOS 13+ and Apple's command line tools:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")/.."
APP="dist/Windward.app"
rm -rf "$APP" build/macos
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Data" build/macos

# universal binary: Apple silicon and Intel
for arch in arm64 x86_64; do
  swiftc -O -wmo -enforce-exclusivity=unchecked -swift-version 5 -parse-as-library -target "$arch-apple-macos13.0" macos/Windward/*.swift macos/Windward/Engine/*.swift -o "build/macos/Windward-$arch" \
    -framework Cocoa -framework QuartzCore -framework Metal -framework ServiceManagement -framework IOKit
done
lipo -create -output "$APP/Contents/MacOS/Windward" build/macos/Windward-arm64 build/macos/Windward-x86_64

cp macos/Info.plist "$APP/Contents/Info.plist"
# version: $VERSION if set (CI passes the release tag), else the latest local v* tag, else what Info.plist says
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)}"
VERSION="${VERSION#v}"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
fi
# the coasts, times of day and weather, the real beaches, and the GPU kernel (compiled at launch)
cp macos/Windward/Data/coasts.json macos/Windward/Data/sites.json "$APP/Contents/Resources/Data/"
# the islands' coastlines, for the Coast menu's map (tools/islands.py draws them)
cp macos/Windward/Data/islands.json "$APP/Contents/Resources/Data/"
cp macos/Windward/Engine/Windward.metal "$APP/Contents/Resources/"
# the little picture of each coast in the menu (tools/previews.sh renders them)
cp -R macos/Previews "$APP/Contents/Resources/Previews"
iconutil -c icns macos/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Signed with $SIGN_IDENTITY when it's set (CI sets a Developer ID for releases, with the hardened runtime that
# notarization needs); otherwise an ad-hoc signature, so macOS will run a locally built app
if [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP"
else
  codesign --force --deep --sign - "$APP"
fi
echo "Built $APP"
echo "Open it with:  open \"$APP\"   (it lives in the menu bar; drag it to /Applications to keep it)"
