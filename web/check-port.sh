#!/bin/bash
# Fails when Windward.metal has changed since web/shaders/ were last brought in line with it: the WGSL names
# the sha256 of the Windward.metal it was ported from. After porting a change (and checking it with
# web/check.sh), put the new hash there:  shasum -a 256 macos/Windward/Engine/Windward.metal
set -euo pipefail
cd "$(dirname "$0")/.."
now=$( (sha256sum macos/Windward/Engine/Windward.metal 2>/dev/null || shasum -a 256 macos/Windward/Engine/Windward.metal) | cut -d' ' -f1)
for f in web/shaders/windward.wgsl; do
  was=$(sed -n 's/.*ported-from Windward.metal sha256 \([0-9a-f]*\).*/\1/p' "$f")
  if [ "$was" != "$now" ]; then
    echo "Windward.metal has changed since $f was ported from it ($was, now $now)."
    echo "Make the same change to web/shaders/, check it with web/check.sh, then set the hash in $f."
    exit 1
  fi
done
echo "web/shaders/ match Windward.metal ($now)"
