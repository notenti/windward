#!/bin/bash
# Build one beach's site from osm/<id>.json and merge it into sites.json, leaving every other beach byte for byte
# as it is. tools/build_sites.py on its own only writes the beaches whose downloads are in osm/, so with a fresh
# osm/ it would drop the rest.
#   .claude/skills/add-beach/scripts/build_one_site.sh <id>
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
id="${1:?usage: build_one_site.sh <id>}"
[ -f "osm/$id.json" ] || { echo "no osm/$id.json: run tools/fetch_osm.py osm/ $id first"; exit 1; }
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/osm"
cp "osm/$id.json" "$tmp/osm/"
. bin/activate-hermit >/dev/null 2>&1 || true
tools/build_sites.py "$tmp/osm" "$tmp/one.json"
python3 - "$id" "$tmp/one.json" <<'PY'
import json, sys
i, one = sys.argv[1], json.load(open(sys.argv[2]))
if i not in one: sys.exit(f"build_sites.py made no site for {i} (no coastline in the download?)")
path = "macos/Windward/Data/sites.json"
cur = json.load(open(path))
order = [b["id"] for b in json.load(open("tools/beaches.json"))]
cur[i] = one[i]
out = {k: cur[k] for k in order if k in cur} | {k: v for k, v in cur.items() if k not in order}
open(path, "w").write(json.dumps(out, ensure_ascii=False, separators=(",", ":")) + "\n")
s = one[i]
print(f"merged {i}: {s['w']}x{s['h']} m frame, {len(out)} sites in sites.json")
PY
