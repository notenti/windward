#!/bin/bash
# Check that a beach id is registered everywhere Windward needs it.
#   .claude/skills/add-beach/scripts/check_beach.sh <id>
set -uo pipefail
cd "$(git rev-parse --show-toplevel)"
id="${1:?usage: check_beach.sh <id>}"
fail=0
ok()  { printf '  ok   %s\n' "$1"; }
bad() { printf '  MISSING  %s\n' "$1"; fail=1; }
has() { grep -q -- "$2" "$1" && ok "$1 ($3)" || bad "$1 ($3)"; }

has tools/beaches.json                 "\"id\": *\"$id\""      "beaches.json entry"
has macos/Windward/main.swift          "(\"$id\","             "COASTS"
has macos/Windward/MapPicker.swift     "\"$id\": *("           "MAP_PLACES"
has macos/Windward/Engine/Live.swift   "\"$id\": *[0-9]"       "Daylight.LAT"
has site/index.html                    "\[\"$id\","            "site BEACHES"

python3 - "$id" <<'PY' || fail=1
import json, sys
i = sys.argv[1]; bad = 0
coasts = json.load(open("macos/Windward/Data/coasts.json"))["biomes"]
sites = json.load(open("macos/Windward/Data/sites.json"))
if i in coasts and coasts[i].get("site") == i: print(f"  ok   coasts.json biome (site={i})")
else: print("  MISSING  coasts.json biome with \"site\": id"); bad = 1
if i in sites: print("  ok   sites.json (built from OSM)")
else: print("  MISSING  sites.json: run tools/fetch_osm.py osm/ <id> and tools/build_sites.py osm/"); bad = 1
# the same beaches, in the same order, in the app's menu and the site
import re
menu = re.findall(r'^\s+\("([a-z]+)", "', open("macos/Windward/main.swift").read().split("let WEATHERS")[0], re.M)
site = re.findall(r'\["([a-z]+)", "', open("site/index.html").read())
if menu != site: print(f"  MISMATCH  menu order {menu}\n            site order {site}"); bad = 1
n = len(menu)
words = "zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split()
if n < len(words):
    w = words[n]
    for f in ["README.md", ".github/release-notes.md", "site/index.html"]:
        if not re.search(w, open(f).read(), re.I):
            print(f"  CHECK  {f}: doesn't say \"{w}\" beaches ({n} in the menu)"); bad = 1
sys.exit(bad)
PY

for f in "macos/Previews/$id.png" "site/beaches/$id.png"; do
  [ -f "$f" ] && ok "$f" || bad "$f"
done
[ $fail -eq 0 ] && echo "all registered" || { echo "fix the above"; exit 1; }
