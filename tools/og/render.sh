#!/bin/bash
# Draw site/og.png, the picture a shared link to windward.day shows, from tools/og/card.html.
set -euo pipefail
cd "$(dirname "$0")/../.."
CHROME="${CHROME:-/Applications/Google Chrome.app/Contents/MacOS/Google Chrome}"
"$CHROME" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor=1 --allow-file-access-from-files \
  --window-size=1200,630 --virtual-time-budget=8000 --screenshot="$PWD/site/og.png" "file://$PWD/tools/og/card.html" 2>/dev/null
sips -g pixelWidth -g pixelHeight site/og.png | tail -2
