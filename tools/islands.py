# /// script
# requires-python = ">=3.11"
# ///
"""The Coast menu's map: the Hawaiian islands' coastlines from OpenStreetMap, joined into rings and simplified to
macos/Windward/Data/islands.json (each ring is lon/lat × 10⁴, delta-encoded).

    uv run tools/islands.py            fetch (cached in build/islands/coast.json) and write the rings
"""

import json
import math
import time
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "build/islands/coast.json"
OUT = ROOT / "macos/Windward/Data/islands.json"
QUERY = '[out:json][timeout:150];way["natural"="coastline"](18.8,-160.6,22.4,-154.7);out geom;'
ENDPOINTS = ["https://overpass-api.de/api/interpreter", "https://overpass.kumi.systems/api/interpreter"]
TOLERANCE = 0.0006   # degrees, about 60 m: finer than a pixel at the closest the map goes before a beach opens
MIN_AREA = 2e-6      # square degrees, about 0.02 km²: keeps Molokini and the Mokuluas, drops rocks


def fetch() -> dict:
    if CACHE.exists():
        return json.loads(CACHE.read_text())
    for attempt in range(8):
        ep = ENDPOINTS[attempt % len(ENDPOINTS)]
        req = urllib.request.Request(ep, data=urllib.parse.urlencode({"data": QUERY}).encode(),
                                     headers={"User-Agent": "windward-site-builder/1.0"})
        try:
            with urllib.request.urlopen(req, timeout=240) as res:
                txt = res.read().decode()
            if txt.startswith("{"):
                CACHE.parent.mkdir(parents=True, exist_ok=True)
                CACHE.write_text(txt)
                return json.loads(txt)
        except Exception as e:  # noqa: BLE001 - Overpass mirrors fail in many ways; just try the next
            print("attempt", attempt, ep, type(e).__name__)
        time.sleep(10 * (attempt + 1))
    raise SystemExit("couldn't reach Overpass")


def join(ways: list[dict]) -> list[list[tuple[float, float]]]:
    """Coastline ways meet end to end; chain them into closed rings."""
    pieces = {}
    for w in ways:
        pts = [(g["lon"], g["lat"]) for g in w["geometry"]]
        pieces[w["id"]] = (w["nodes"][0], w["nodes"][-1], pts)
    by_start = {}
    for k, (a, _, _) in pieces.items():
        by_start.setdefault(a, []).append(k)
    rings, used = [], set()
    for k in pieces:
        if k in used:
            continue
        used.add(k)
        start, end, pts = pieces[k]
        pts = list(pts)
        while end != start:
            nxt = next((n for n in by_start.get(end, []) if n not in used), None)
            if nxt is None:
                break  # open at the edge of the box; close it straight
            used.add(nxt)
            _, end, more = pieces[nxt]
            pts += more[1:]
        rings.append(pts)
    return rings


def simplify(pts, tol):
    if len(pts) < 4:
        return pts
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    k = math.cos(math.radians(20.6))
    while stack:
        a, b = stack.pop()
        (x1, y1), (x2, y2) = pts[a], pts[b]
        dx, dy = (x2 - x1) * k, y2 - y1
        n = math.hypot(dx, dy) or 1e-12
        best, idx = 0.0, -1
        for i in range(a + 1, b):
            x, y = pts[i]
            d = abs((x - x1) * k * dy - (y - y1) * dx) / n if n > 1e-12 else math.hypot((x - x1) * k, y - y1)
            if d > best:
                best, idx = d, i
        if best > tol:
            keep[idx] = True
            stack += [(a, idx), (idx, b)]
    return [p for p, f in zip(pts, keep) if f]


def area(pts):
    return abs(sum(x1 * y2 - x2 * y1 for (x1, y1), (x2, y2) in zip(pts, pts[1:] + pts[:1]))) / 2


def main():
    data = fetch()
    ways = [e for e in data["elements"] if e["type"] == "way" and "geometry" in e]
    out, total = [], 0
    for ring in join(ways):
        if area(ring) < MIN_AREA:
            continue
        s = simplify(ring, TOLERANCE)
        if len(s) < 4:
            continue
        flat, plon, plat = [], 0, 0
        for lon, lat in s:
            ilon, ilat = round(lon * 1e4), round(lat * 1e4)
            flat += [ilon - plon, ilat - plat]
            plon, plat = ilon, ilat
        out.append(flat)
        total += len(s)
    out.sort(key=len, reverse=True)
    OUT.write_text(json.dumps({"source": "© OpenStreetMap contributors, ODbL", "rings": out}, separators=(",", ":")))
    print(f"{OUT.relative_to(ROOT)}: {len(out)} rings, {total} points, {OUT.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
