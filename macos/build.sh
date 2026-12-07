#!/bin/bash
# Build "Windward.app" (a menu bar live wallpaper) into dist/.
# Needs macOS 13+ and Apple's command line tools:  xcode-select --install
set -euo pipefail
cd "$(dirname "$0")/.."
APP="dist/Windward.app"
rm -rf "$APP" build/macos
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Data" "$APP/Contents/Frameworks" build/macos

# Sparkle, the updater (macos/sparkle.sh fetches it at a pinned version)
SPARKLE="$(macos/sparkle.sh)"

# universal binary: Apple silicon and Intel
for arch in arm64 x86_64; do
  swiftc -O -wmo -enforce-exclusivity=unchecked -swift-version 5 -parse-as-library -target "$arch-apple-macos13.0" macos/Windward/*.swift macos/Windward/Engine/*.swift -o "build/macos/Windward-$arch" \
    -framework Cocoa -framework QuartzCore -framework Metal -framework ServiceManagement -framework IOKit \
    -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks
done
lipo -create -output "$APP/Contents/MacOS/Windward" build/macos/Windward-arm64 build/macos/Windward-x86_64

cp macos/Info.plist "$APP/Contents/Info.plist"
# version: $VERSION if set (CI passes the release tag), else the latest local v* tag, else what Info.plist says
VERSION="${VERSION:-$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)}"
VERSION="${VERSION#v}"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
  # Sparkle compares CFBundleVersion with the appcast's sparkle:version to tell which is newer
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
# The EdDSA public key that updates must be signed with (CI passes the SPARKLE_PUBLIC_KEY repository variable; see
# docs/DEVELOPING.md). Without it the app still runs, but never checks for updates: Sparkle won't trust an unsigned one.
if [ -n "${SPARKLE_PUBLIC_KEY:-}" ]; then
  /usr/libexec/PlistBuddy -c "Add :SUPublicEDKey string $SPARKLE_PUBLIC_KEY" "$APP/Contents/Info.plist"
fi

# Sparkle.framework, without its XPC services: those are only for sandboxed apps, and Windward isn't sandboxed
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"
# the coasts, times of day and weather, the real beaches, and the GPU kernel (compiled at launch)
cp macos/Windward/Data/coasts.json macos/Windward/Data/sites.json "$APP/Contents/Resources/Data/"
# the islands' coastlines, for the Coast menu's map (tools/islands.py draws them)
cp macos/Windward/Data/islands.json "$APP/Contents/Resources/Data/"
cp macos/Windward/Engine/Windward.metal "$APP/Contents/Resources/"
# the little picture of each coast in the menu (tools/previews.sh renders them)
cp -R macos/Previews "$APP/Contents/Resources/Previews"
iconutil -c icns macos/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

# Signed with $SIGN_IDENTITY when it's set (CI sets a Developer ID for releases, with the hardened runtime that
# notarization needs); otherwise an ad-hoc signature, so macOS will run a locally built app.
# Inside out: Sparkle's helpers, then the framework, then the app, each sealing what's inside it.
if [ -n "${SIGN_IDENTITY:-}" ]; then
  sign=(codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY")
else
  sign=(codesign --force --sign -)
fi
fw="$APP/Contents/Frameworks/Sparkle.framework"
"${sign[@]}" "$fw/Versions/B/Autoupdate"
"${sign[@]}" "$fw/Versions/B/Updater.app"
"${sign[@]}" "$fw"
"${sign[@]}" "$APP"
echo "Built $APP"
echo "Open it with:  open \"$APP\"   (it lives in the menu bar; drag it to /Applications to keep it)"
