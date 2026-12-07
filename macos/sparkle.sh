#!/bin/bash
# Fetch Sparkle (https://sparkle-project.org), the app's updater, at a pinned version, check it against its
# known SHA-256, and print the folder it's in: Sparkle.framework for the build, and bin/sign_update and
# bin/generate_keys for releasing. It's kept in build/sparkle/, so it downloads only once.
set -euo pipefail
cd "$(dirname "$0")/.."
SPARKLE_VERSION=2.10.1
SPARKLE_SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27

dir="build/sparkle/$SPARKLE_VERSION"
if [ ! -d "$dir/Sparkle.framework" ]; then
  rm -rf "$dir"; mkdir -p "$dir"
  archive="$dir.tar.xz"
  curl -fsSL --retry 3 -o "$archive" \
    "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  if ! echo "$SPARKLE_SHA256  $archive" | shasum -a 256 -c - >/dev/null; then
    echo "Sparkle-$SPARKLE_VERSION.tar.xz isn't the file it should be (SHA-256 mismatch)." >&2
    rm -rf "$archive" "$dir"; exit 1
  fi
  tar -xJf "$archive" -C "$dir" Sparkle.framework bin
  rm "$archive"
fi
echo "$PWD/$dir"
