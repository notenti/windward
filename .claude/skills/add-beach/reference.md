# Coast reference (`coasts.json` → `biomes.<id>`)

What each key does and what the engine can already draw. Values in *italics* are the ones the real beaches
use today; others exist in the engine from older generated coasts and work, but check how one looks before
relying on it. When unsure what a key does, `grep -n 'B\["<key>"\]' macos/Windward/Engine/*.swift`.

## Identity

| Key | Meaning |
|---|---|
| `name`, `place` | as in `main.swift`'s `COASTS` |
| `site` | the id in `sites.json`; having one makes it a real (Hawaiian) beach |
| `zoom` | share of the site's width shown across the screen (default 0.5; Waiʻānapanapa 0.42 to come closer) |
| `beachShare` | share of the view that's sea, reef or sand (default 0.67) |

## Ground and water

| Key | Form | Notes |
|---|---|---|
| `sand` | 4 hex: base, shadow, light, dark | white coral `#f4e0b2`…, golden `#ecd4a0`…, black `#2a2826`… |
| `sandTex` | *`fine`*, *`pebbles`* | pebbles for black-stone beaches |
| `water` | 6 hex, shallowest to deepest | greener and lighter over reef/sand, deeper blue on open coasts |
| `depth` | 0.7–1.1 | how fast it deepens |
| `seabed` | `["reef", hex, amount 0–1]` | amount of visible reef |
| `layout`, `shoreY`, `sandFrac`, `headland` | | used by generated coasts; for real beaches keep *`straight`/`cove`*, `[0.44–0.5, +0.02]`, 0.1–0.25, `[0,0]` |
| `rock` | `{"style", "c":[3 hex], "veg":hex}` | *`lava`* (dark basalt), *`ironshore`* (grey limestone reef rock) |
| `veg` | `{"style":"naupaka","c":[3 hex]}` | strand vegetation behind the sand |
| `back` | `{"style", "c":[3 hex]}` | *`urban`* (Waikīkī, Kāʻanapali resorts), *`yards`* (homes), *`scrub`* (dry leeward), *`jungle`* (wet windward) |
| `path` | `null` for real beaches | |

## Trees

`trees.edge` is `[kind, density]` along the back of the sand; `trees.<kind>` can give colours for
`broad`, `bush`, `conifer`. `siteTrees` gives, per map class (`land`, `lawn`, `veg`, `park`, `rock`), a list of
`[kind, weight]`.

Kinds: *`palm`*, *`broad`*, *`bush`*, *`conifer`* (ironwood), *`kiawe`*, *`hala`*, *`banyan`*, *`monkeypod`*,
*`kukui`*, *`wiliwili`*, *`heliotrope`*, *`kamani`*, *`bougainvillea`*; also `upine`, `cypress`, `cactus`.
New kinds go in `SceneTrees.swift` (the `case` list near line 240).

`siteLife`: `traffic`, `parked` (share of parking full), `strollers`, relative to the others (0.3 quiet – 1.5 Waikīkī).

## Things on the sand

`props` (counts unless noted): *`towels`*, *`umbrellas`*, *`chairs`*, *`loungers`*, *`surfboards`*,
*`castles`*, *`tents`*, *`trucks`* (chance), *`rack`* (chance), *`beachedCat`* (chance, a catamaran on the
sand), *`torches`* (on/off), *`hibiscus`*; also `chickens`, `driftwood`, `firepits`, `hammocks`, `huts`, `lido`,
`palapas`, `starfish`, `tracks`, `skydivers`.

`structs`: *`lifeguard`* (chance); also `pier`, `lighthouse`, `bar`, `oceanPool`, `platform`, `station`,
`villas`, `wreck`.

## Life

`boats` (chance each is out): *`canoe`*, *`catamaran`*, *`sup`*, *`kayak`*, *`sailboat`*, *`windsurf`*,
*`kitesurf`*; also `yacht`, `panga` and others in `BOATLEN` (`SceneDraw.swift`).

`animals`:

| Key | Form |
|---|---|
| `whale` | `["humpback", min, max]` (seasonal Dec–Apr handled by the engine) |
| `turtles` | `[min, max]` in the water |
| `basking` | `[min, max]` honu hauled out; `turtleRope` rings with a volunteer |
| `monk` | chance of a monk seal |
| `dolphins` | chance of a pod |
| `rays`, `fish`, `reef` | `[min,max]`, count of schools, count of reef-fish spots |
| `ghostCrabs` | count (default 3; 0 on stony beaches) |
| `bats` | count at dusk (ʻōpeʻapeʻa) |
| `birds`, `birds2`, `birds3`, `birds4` | `[kind, density, {opts}]`; opts `sea:1` over water, `dusk:1` only at dusk, `flock:n`, `swirl:1` (a colony wheeling) |

Bird kinds: *`frigate`*, *`tern`*, *`sootytern`*, *`noddy`*/*`blacknoddy`*, *`shearwater`*, *`albatross`*,
*`tropicbird`* (red-tailed), *`tropicbirdW`* (white-tailed), *`parakeet`*, `pelican`. New kinds:
`SceneBirds.swift` (kind) and the colour `case` list in `SceneDraw.swift` (~line 104).

`fauna` (land animals, weight per beach; seasons in `Scene.inSeason`): *`kolea`* (Aug–Apr), *`myna`*,
*`dove`*, *`pigeon`*, *`cardinal`*, *`egret`*, *`francolin`*, *`heron`*, *`gallinule`*, *`horse`*, *`deer`*,
*`mongoose`*, *`aama`*, *`aamaRed`*. New kinds: `SceneFauna.swift` (`BEAST_MOVES`, where they may stand,
group sizes, drawing).

`people`: `swimmers`, `snorkelers`, `walkers`, `surfers`, `dogs` (chance). Busy Waikīkī is 18/2/14/10;
quiet Waiʻānapanapa 2/0/9/0.

## Sea state and sky

| Key | Range | Notes |
|---|---|---|
| `surf` | 0.6 calm cove – 1.6 big-wave | Waimea, Pipeline, Mākena, Hoʻokipa are high |
| `wx` | weights for `clear`, `clouds`, `overcast`, `rain` (also `fog`, `storm`) | leeward ~7/3/0.4/0.3, windward ~3–4/4/1–1.5/1.2–2 |
| `sky` | `size`, `stretch`, `cover`, `drift` | trade-wind coasts: smaller, stretched, faster clouds |
| `diver` | on/off | a diver's flag and bubbles |
