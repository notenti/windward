---
name: add-beach
description: Add a new real beach to Windward end to end, from just its name. Finds it on OpenStreetMap, sizes and frames the map like the existing beaches, researches the plants, animals, weather and local character of that exact spot, writes its coast, registers it in the app, map picker and site, renders its previews, and checks it. Use when the user says "add <beach>", "I really like <beach>, put it in", "new beach", or names a beach they want in the app.
---

# Add a beach to Windward

The user names a beach they like; you do everything else. Work through the steps in order on a new branch
(`add-<id>`), show what you're on in the task list, and look at every render yourself before moving on.
Read [reference.md](reference.md) before step 5: it lists every key a coast takes and what the engine can
already draw.

A beach touches these files. Missing one is the most common mistake; `scripts/check_beach.sh <id>` checks them.

| File | What goes there |
|---|---|
| `tools/beaches.json` | id, name, island, lat/lon, OSM radius, framing options |
| `macos/Windward/Data/sites.json` | generated (`scripts/build_one_site.sh`), never edited by hand |
| `macos/Windward/Data/coasts.json` | the beach's look and life, under `biomes` |
| `macos/Windward/main.swift` | `COASTS`: id, name, place (menu order: by island, then around the coast) |
| `macos/Windward/MapPicker.swift` | `MAP_PLACES`: island key and lat/lon for the pin |
| `macos/Windward/Engine/Live.swift` | `Daylight.LAT`: latitude, one decimal |
| `site/index.html` | `BEACHES` list, and the "Thirteen beaches" comment above it |
| `README.md`, `.github/release-notes.md` | the beach count in words ("Thirteen real beaches") |
| `macos/Previews/<id>.png` | menu preview, from `tools/previews.sh <id>` |
| `site/beaches/<id>.png` | site still, 480×300 |

## 1. Pin down the beach

From the user's words, settle:

- **Its proper name**, with ʻokina (ʻ) and kahakō (ā ē ī ō ū) as the existing beaches write them. Check a
  reliable source (Hawaiian place-name dictionaries, the state parks site); don't guess the diacritics.
- **id**: lowercase ASCII, no diacritics, the shortest unambiguous word (`waianapanapa`, `hookipa`).
- **place**: the region label in the existing style: `North Shore · Oʻahu`, `West Maui`, `Hāna Coast · Maui`.
- **Which stretch of sand**, if the name covers several (e.g. Mākena has Big and Little Beach). Ask only if
  it's genuinely ambiguous and the choice changes the map.

**Stop and tell the user before going on** if the beach is:
- on an island other than Oʻahu or Maui: the map picker (`BEACH_ISLES` in `MapPicker.swift`) needs a new
  island entry with its chip position and zoom box, and the site's map may too. `islands.json` already
  has every Hawaiian island's coastline.
- outside Hawaiʻi: real beaches are assumed Hawaiian (`hawaiian` in `SceneHappenings.swift` is
  `site != nil`, which brings outrigger canoes and helicopters), the clock assumes Hawaiʻi time
  (`Daylight.sunTimes` has noon at 12.6), and the README and site say Oʻahu and Maui. That is a bigger
  change than adding a beach; agree the scope first.

## 2. Find it on OpenStreetMap

Find the `natural=beach` way and its centre. Use Nominatim
(`https://nominatim.openstreetmap.org/search?q=<name>&format=json&polygon_geojson=0`) or an Overpass
query such as `way["natural"="beach"]["name"~"<name>",i](around:3000,<lat>,<lon>);out center;`.
Send a generic User-Agent like the repo's scripts do (`windward-site-builder/1.0`), nothing about the user.

Note the beach's length along the shore; it decides the radius. Long beaches are often split into several
`natural=beach` ways (Kailua's 4 km is four): pick the stretch people mean (usually the beach park) and centre
on that.

Overpass is often busy. If `fetch_osm.py` fails all its tries, rerun it in the background and do step 4's
research meanwhile.

## 3. Capture the landscape: size and frame it like the others

Add an entry to `tools/beaches.json`, keeping the column alignment and putting it with its island.

- `radius` (m) is how far around the point OSM is fetched. The existing beaches use 450–700: 450 for a
  small cove (Nāpili), 600–650 for a typical beach, 700 for a long one (Mākena). Pick by comparing the
  beach's length with theirs.
- `frame` (m, default 600) is how wide the map is. Only change it when the beach doesn't fit or is lost
  (Hanauma 800, Waiʻānapanapa 560). The frame must stay inside the fetched radius.
- `shiftX` / `shiftY` (m) move the frame when the interesting part is off-centre.
- `seaBearing` (degrees, compass) overrides which way the sea is when the coastline average is wrong
  (a point, a bay mouth, an offshore island).
- `center: "given"` uses lat/lon exactly instead of the nearest mapped beach.
- `parkAs` sets the class parks are drawn as (`"g"` lawn by default; `"v"` scrub, `"d"` bare land).

Then:

```sh
. bin/activate-hermit
tools/fetch_osm.py osm/ <id>
.claude/skills/add-beach/scripts/build_one_site.sh <id>
```

Don't run `tools/build_sites.py osm/` directly: it writes only the beaches whose downloads are in `osm/`
(gitignored, usually empty), so it would drop every other beach from `sites.json`, and fresh downloads of
the others would change them too. `build_one_site.sh` builds just this one and merges it in, leaving the
rest byte for byte.

The coast needs a `biomes` entry before it renders (step 5). Make a temporary one by copying the most
similar existing beach, then look:

```sh
tools/snapshot/run.sh --coast <id> --seed 1 --weather clear --hour 12.5 --out build/<id>-noon.png
tools/sizes/run.sh --coasts <id>,<a similar beach>
```

Always render through `tools/snapshot/run.sh` after changing `Data/`: calling `build/snapshot/snapshot`
directly reads a copy of the data that only `run.sh` refreshes (or `cp macos/Windward/Data/*.json
build/snapshot/resources/Data/` first).

Read the PNG. The ocean should be at the top, the sand a clear band across the frame, the beach the
subject rather than a sliver at the edge, and roads, parking and buildings where they really are. Compare
`sizes` against similar beaches: sand area and peak crowd should be in the same range for a beach of the
same kind. Adjust `frame`, `shift*`, `seaBearing`, rebuild, render again until it reads as that place. A stream mouth
or channel through the middle splits the beach in two: move the centre along the shore (`center: "given"`
with new lat/lon) until it sits at an edge.

The view is only about 300 m across (the coast's `zoom`, 0.5 of the frame). An offshore islet more than
~150 m out won't be in view, and zooming out makes the people huge. Show it the way Makapuʻu shows Rabbit
Island: its seabirds wheeling over the sea (`{"sea":1,"swirl":1}`).
Compare against a satellite view of the beach when you can.

## 4. Research what makes this beach itself

Research the specific beach, not Hawaiʻi in general. Search for, and note sources for:

- **Sand and rock**: colour (white coral, golden, black, salt-and-pepper, pebbles), lava vs. reef rock,
  tide pools, sea arches, offshore islets.
- **Water**: reef or sand bottom, how clear, snorkel spots, how deep near shore.
- **Surf and use**: big-wave winter surf, beginner surf, shorebreak, swimming, snorkelling, windsurf or
  kitesurf, canoe clubs, boat tours, how crowded and by whom.
- **Plants**: what really grows behind the sand: naupaka, hala, kiawe, ironwood, milo, kamani, heliotrope,
  coconut palms, resort landscaping.
- **Animals**: honu basking, monk seals, spinner dolphins, humpbacks (Dec–Apr), seabird colonies, shorebirds
  (kōlea), wetland birds, introduced birds, axis deer, chickens, feral cats.
- **Built things**: lifeguard towers, piers, resorts, homes, parks, campgrounds, parking.
- **Weather**: windward (wetter, trade-wind cloud) or leeward (dry, clear); seasonal patterns.
- **One or two signature details** a local would recognise: Waikīkī's banyan, Makapuʻu's tern swirl over
  Rabbit Island, Laniākea's turtle ropes. Every beach in the app has some.

Then map each finding onto what the engine already draws ([reference.md](reference.md)). For a signature
species or thing the engine can't draw yet, tell the user what it is and offer to add it (a new tree kind
in `SceneTrees.swift`, a bird in `SceneBirds.swift` + colours in `SceneDraw.swift`, a land animal in
`SceneFauna.swift`, following commit `bc2c18a`); don't silently substitute something that looks wrong.

## 5. Write its coast

Replace the temporary entry in `coasts.json` with the real one, placed after the other beaches of its
island (before `"tods"`). Keep the file's formatting: one key per line, compact arrays and objects.

- Start from the closest existing beach and change everything the research says differs. Don't leave a
  copied value you can't justify.
- `name`, `place`, `site` (= id).
- Colours: sand, water (6 shades shallow to deep), rock, veg, back, from photos of the beach.
- Life: `siteTrees`, `animals`, `fauna`, `props`, `boats`, `people`, `structs` from step 4, with counts in
  proportion to how busy the beach is compared with the others.
- `surf`, `wx`, `sky` from the surf and weather research.

## 6. Register it everywhere

Add the beach to each file in the table above, then run `.claude/skills/add-beach/scripts/check_beach.sh <id>`
until it passes. Update the beach count in words wherever it appears (`git grep -n -i thirteen`); `.github/release-notes.md`
also lists the beaches by name.

## 7. Render and check

```sh
tools/previews.sh <id>                                            # macos/Previews/<id>.png
tools/snapshot/run.sh --coast <id> --seed 1 --weather clear --hour 12.5 --size 480x300 --out site/beaches/<id>.png
```

Look at both. Then look at the beach at a few moments and seeds, and read each image:

```sh
tools/snapshot/run.sh --coast <id> --hours 7:19:3 --out build/<id>-day/
tools/snapshot/run.sh --coast <id> --seed 5 --weather rain --hour 15 --out build/<id>-rain.png
tools/snapshot/run.sh --coast <id> --hour 21 --out build/<id>-night.png
```

Check that the signature details from step 4 actually appear. Seasonal ones (shearwaters Mar–Nov, kōlea
Aug–Apr, albatross Nov–Jul, humpbacks Dec–Apr) only show in season, so render a date when they're here:
`--date 2027-06-15 --hour 19.4`. Then:

```sh
tools/physics/run.sh --coasts <id> --seeds 1-4
./macos/build.sh
```

Every beach shows a few brief overlaps (people walking past swimmers, sandcastles, birds), so judge against
a baseline: run the same seeds on two or three similar existing beaches and compare the kinds and sizes.
Fix only what's new or clearly bigger (fewer tents, chairs or people; a different framing). Any change to
props reshuffles the whole layout, so rerun all the seeds after each change. Rare large
beachgoers × beachgoers crossings (100–400 px) also happen on existing beaches: report them, don't chase
them. The app must build.

## 8. Hand it over

Show the user the noon render and one other moment, list what makes this beach its own (with the sources
behind it), and say what you couldn't draw or couldn't confirm. Commit on the branch only when they ask.
