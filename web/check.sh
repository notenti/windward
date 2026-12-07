#!/bin/bash
# Check the web build against the app, pixel for pixel: renders a few frames with the app's own engine and Metal
# kernel (tools/snapshot), builds the web engine, and serves web/check/, which draws the same frames with the
# web engine and WGSL kernel in the browser and compares them. Open the address it prints in a browser with
# WebGPU (Chrome, Safari 26 or later); Ctrl-C when done.
#
# Run it whenever Windward.metal or web/shaders/ change, before setting the hash web/check-port.sh looks for.
set -euo pipefail
cd "$(dirname "$0")/.."
OUT=build/webcheck
mkdir -p "$OUT"
# name coast hour date weather: at 480×300 (the site's size), seed 1, as web/check/index.html asks for them
while read -r name coast hour date weather; do
  tools/snapshot/run.sh --coast "$coast" --seed 1 --hour "$hour" --date "$date" --weather "$weather" --size 480x300 --out "$OUT/$name.png" | tail -1
done <<'EOF'
midday   waikiki    13   2026-12-07 auto
night    pipeline   19.5 2026-12-07 auto
storm    hanauma    15   2026-12-07 storm
fog      lanikai    7.2  2026-12-07 marine
showers  makapuu    11   2026-12-07 showers
saturday kaanapali  20.6 2026-12-05 auto
EOF
./web/build.sh
PORT="${PORT:-8768}"
echo
echo "Open http://localhost:$PORT/web/check/ to compare (Ctrl-C to stop)."
# served uncached, so a rebuild is always what's checked
exec python3 -c '
import http.server, sys
class H(http.server.SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store")
        super().end_headers()
http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
' "$PORT"
