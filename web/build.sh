#!/bin/bash
# Build the live beach for windward.day: the app's engine as WebAssembly, its WGSL shaders and its data, into
# site/live/ (made fresh each time, never committed; npm run deploy runs this first).
#
# Needs the swift.org toolchain and its WebAssembly SDK, of the same version (see docs/DEVELOPING.md):
#   swift sdk list   → swift-6.4.2-RELEASE_wasm
# SWIFT and WASM_SDK pick others.
set -euo pipefail
cd "$(dirname "$0")/.."

SDK="${WASM_SDK:-$( (swift sdk list 2>/dev/null || true) | grep -E '_wasm$' | head -1)}"
[ -n "$SDK" ] || { echo "No WebAssembly Swift SDK (swift sdk list). See docs/DEVELOPING.md."; exit 1; }
# the SDK's own toolchain: Xcode's Swift can't build for it
VER="${SDK%_wasm}"
if [ -z "${SWIFT:-}" ]; then
  for d in "$HOME/Library/Developer/Toolchains/$VER.xctoolchain" "/Library/Developer/Toolchains/$VER.xctoolchain"; do
    [ -x "$d/usr/bin/swift" ] && SWIFT="$d/usr/bin/swift" && break
  done
fi
SWIFT="${SWIFT:-swift}"
# the toolchain's own bin (for llvm-objcopy), wherever swift itself is a shim (swiftly)
BIN="$("$SWIFT" -print-target-info | sed -n 's/.*"runtimeResourcePath": "\(.*\)\/lib\/swift".*/\1/p' | head -1)/bin"

"$SWIFT" build --package-path web -c release --swift-sdk "$SDK"
OUT=site/live
mkdir -p "$OUT"
# without debug info and names: 14 MB, about 3 MB as the browser downloads it (brotli)
"$BIN/llvm-objcopy" --strip-all web/.build/release/WindwardWeb.wasm "$OUT/engine.wasm"
cp web/shaders/windward.wgsl web/shaders/rain.wgsl macos/Windward/Data/coasts.json macos/Windward/Data/sites.json "$OUT/"
echo "Built $OUT ($(du -h "$OUT/engine.wasm" | cut -f1) engine)"
