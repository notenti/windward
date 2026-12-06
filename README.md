# Windward

**Living pixel-art coastlines for your Mac desktop.**

**[windward.day](https://windward.day)**

[![macOS app](https://github.com/notenti/windward/actions/workflows/macos-app.yml/badge.svg)](https://github.com/notenti/windward/actions/workflows/macos-app.yml)

![Thirteen Hawaiian beaches drawn from their real OpenStreetMap layouts](docs/hawaii.png)

Windward draws a seaside from above, one pixel at a time, and keeps it alive on your desktop. The tide comes in, boats head out at dawn, the beach fills up by lunch, fog burns off, lights come on at dusk, and some Friday nights there are fireworks. Every beach is a real one: thirteen on Oʻahu and Maui, drawn from their OpenStreetMap layouts, with a different one every day if you like. Each beach gets new crowds, boats and props every morning, and keeps them all day.

## At a glance

| | |
|---|---|
| **Runs on** | macOS 13 Ventura or later, Apple silicon and Intel (one universal app) |
| **Install** | a download is coming soon at [windward.day](https://windward.day); for now, [build it](#get-it) in a minute |
| **Battery** | pauses whenever nobody can see the desktop and drops to 6 frames a second in Low Power Mode. Settings → On battery can slow it to 4 frames a second or pause it |

## The Mac app

**Windward.app** lives in the menu bar and runs the scene as your wallpaper, behind your desktop icons, on every display and every Space.

### Through the day

* **Light** follows your clock and blends smoothly through blue hour, a pink-gold sunrise, the day, golden hour, sunset and blue hour again. Sunrise and sunset follow the beach's real latitude and today's date.
* **Shadows move with the sun.** Every palm, tree, hut and building casts a shadow from its height, so shadows swing round and stretch out all afternoon. Each is a darker shade of whatever it falls on, soft at its edge and paler toward its far end, and they fade under grey skies. Palm shadows sway with the fronds, and birds, kites, parasails and the helicopter cast theirs as far off as they fly high. A low sun puts a warm edge on roofs and treetops, gilds the clouds, and lays a rippling golden path across the sea.
* **People** arrive through the morning, crowd the sand after lunch and drift home toward sunset; by dark the beach is empty. Surfers paddle out at dawn and late afternoon, and walkers come out early and at sunset.
* **Boats keep schedules.** Fishing boats run at dawn and again in the afternoon, tour boats and seaplanes run during the day, and trawlers work through the night with their lights on.
* **Nothing passes through anything.** Boats steer around piers, villas, rocks, moored boats and swimmers; whales, dolphins and turtles keep to their own water; beach walkers step around towels and seals; and on the real beaches, cars and people on the footpaths take turns at junctions and crossings.
* **The sea moves:** a 12.4-hour tide moves the waterline up and down the beach, and an afternoon sea breeze adds whitecaps.
* **Each day has its own weather** suited to the coast: morning fog that burns off by eleven, afternoon cloud, passing showers, an afternoon thunderstorm, overcast, or clear.
* **After dark**, windows, lanterns, street lamps, torches, lighthouse beams, boat lights and bonfires come on. They throw warm pools of light on the ground (fires flicker) and leave rippling reflections on the water. Nights follow the real moon: dark at new moon, and silvery with a moonlit path at full moon.
* **Nobody just appears.** Everyone on the beach got there: a car pulls over at the kerb and a family gets out, walks down to the sand, rolls out a towel and swims out to join the swimmers; later they swim back in, pack up and drive off into the traffic. Where there's no road, people walk in off the edge of the scene. Swimmers and snorkelers wade in from their towels and surfers paddle out with their boards, and come back the same way. Beach walkers and surfers riding the waves come and go off the edges of the scene, strollers at the ends of their footpaths, and campers, the food-truck queue and the turtle watchers walk in and out too. They come a few at a time, staggered, so the beach fills over the morning and empties over the evening.
* **Now and then, something happens:** a bigger wave runs up the sand and carries off someone's flip-flops; the wind takes an empty towel down the beach and its owner runs out of the sea after it; a shower blows through; a green sea turtle hauls out at the water's edge to bask; a child digs a sandcastle until the tide takes it; a lifeguard paddles out to a swimmer in trouble; a crew launches an outrigger canoe; someone wades the shallows casting a throw net at dawn or dusk; a tour helicopter flies over. None of them comes round on a schedule, and the beach walkers step around whatever's been put down.
* **Events:** fireworks over the water on Friday and Saturday nights at nine, and at midnight on New Year's Eve. At Waimea Bay and Kāʻanapali, a cliff diver jumps off the rock at sunset.

### Get it

**A download is coming soon** at [windward.day](https://windward.day) (macOS 13 or later). Until then, you can build it yourself.

**Build it** on your Mac. It needs macOS 13 or later and Apple's command line tools (`xcode-select --install`), but not Xcode:

```sh
git clone https://github.com/notenti/windward.git
cd windward
./macos/build.sh
open dist/Windward.app
```

You get one universal app for Apple silicon and Intel Macs. To keep it, drag `dist/Windward.app` into Applications and turn on **Open at Login** in its Settings.

### The menu

The first time a shore is on your desktop, a note points at the water-waves icon in the menu bar. Click it to see where you are and the weather now, and to choose:

| | |
|---|---|
| **Beach** | today's beach; click it for a pixel map of the islands. Every beach is listed beside the map: pick one there or by its pin, and pointing at either shows it on the other. ↑ and ↓ step through the beaches and Return picks one. Pinch or scroll to zoom and drag to look around. Under the map: **A new beach every day**, and **Shuffle** to jump to another beach now |
| **Weather** | suits the coast, or pin clear, clouds, morning fog, overcast, showers or storm |
| **Play the day's happenings** | one day's happenings, the quiet stretches between them skipped |
| **Show conditions on the desktop** | the beach, light, weather, sunrise and sunset, crowd and tide in a corner of the desktop (and the scene's clock while a day plays) |
| **Pause**, **Quit** | |

**Settings…** (⌘,) holds the set-once options:

| | |
|---|---|
| **Pixel size** | chunky, standard or fine |
| **Smoothness** | 4, 6, 10 or 15 frames per second (10 by default) |
| **On battery** | keep running (the default), slow down to 4 frames a second, or pause |
| **Open at Login** | |

Each display runs its own scene.

macOS has no public API for animated third-party wallpapers. Like other live-wallpaper apps, Windward puts a click-through window just above the desktop picture and below your icons.

## Thirteen Hawaiian beaches

Windward draws thirteen real beaches on Oʻahu and Maui. Their coastline, sand, reef, roads, parking lots, buildings, pools and footpaths come from [OpenStreetMap](https://www.openstreetmap.org/copyright) (© OpenStreetMap contributors, ODbL), turned so the ocean is at the top. Cars drive the real roads with their headlights on after dark. Building windows light up at dusk, and towers throw shadows as long as they are tall.

| id | beach | what's there |
|---|---|---|
| `waikiki` | Waikīkī Beach · Honolulu | hotels and Kalākaua Ave traffic, surf lessons, outrigger canoes, catamarans, board racks, tiki torches, manu-o-kū (white terns) |
| `hanauma` | Hanauma Bay · SE Oʻahu | crater bay, reef flats full of snorkelers, honu, no boats |
| `lanikai` | Lanikai Beach · Windward Oʻahu | beach houses, kayaks heading for the Mokuluas, paddleboards |
| `makapuu` | Makapuʻu Beach · East Oʻahu | heavy shorebreak with bodysurfers, humpbacks, ʻiwa (frigatebirds) |
| `waimea` | Waimea Bay · North Shore | river lagoon, Kam Hwy, family pop-up tents, a jumper off the rock at sunset |
| `pipeline` | ʻEhukai · Pipeline | big surf packed with surfers, beach houses, ironwoods, chickens |
| `laniakea` | Laniākea · North Shore | honu basking on the sand with onlookers, food trucks, highway traffic, sometimes a monk seal |
| `mokuleia` | Mokulēʻia · North Shore | quiet ironwood shore, kitesurfers, skydivers drifting down, monk seals behind rope rings |
| `kaanapali` | Kāʻanapali Beach · West Maui | resorts, golf, Black Rock cliff diver at sunset, catamarans, humpbacks |
| `napili` | Nāpili Bay · West Maui | sheltered bay with condos and pools, lots of honu and snorkelers |
| `makena` | Mākena · Big Beach | wide sand, kiawe scrub, shorebreak, food trucks by the lot |
| `hookipa` | Hoʻokipa · North Shore Maui | windsurfers, surfers, dozens of honu hauled out on the sand |
| `waianapanapa` | Waiʻānapanapa · Hāna Coast | black-sand cove, lava cliffs, jungle trails |

"A new beach every day" picks from all thirteen.

To refresh the map data or add a beach, edit `tools/beaches.json` and run the two scripts. They're [uv](https://docs.astral.sh/uv/) scripts, and the repo pins uv with [Hermit](https://cashapp.github.io/hermit/), so activating the environment is all the setup there is:

```sh
. bin/activate-hermit                 # puts the repo's pinned uv on your PATH (it downloads on first use)
tools/fetch_osm.py osm/               # download OpenStreetMap features around each beach (Overpass API)
tools/build_sites.py osm/             # rebuild macos/Windward/Data/sites.json
```

## Weather

Each day has its own weather plan, picked from the weathers that suit the coast, and it unfolds through the day:

* **Morning fog:** banks of fog over the water and thinner on land, burning off by late morning and drifting back in at night.
* **Afternoon clouds:** clouds build after lunch, and their shadows drift over land and water.
* **Passing showers:** a few bursts of rain through the day, with streaks, rings on the water, greyer light and an emptier beach.
* **Afternoon storm:** darker light, heavy rain, a stiff wind with whitecaps, and the beach all but empty.
* **Overcast** or **clear.**

Weather is drawn before the time-of-day light, so fog turns orange at sunset, and lighthouse beams and windows glow through it at night. You can also pin a weather from the menu.

## How it works

* **A seed is a beach.** The shoreline, rocks, villages, trees, props, boats and wildlife all come from one seeded random sequence, kept separate from the light and weather, so a beach looks the same at every hour and in every weather. The generator keeps to exact arithmetic (`Engine/Numbers.swift`), so a seed gives the same beach on every Mac.
* **Sharp pixels at any size.** Art is drawn on a grid of screen ÷ pixel-size pixels and enlarged by a whole number, centred. Rocks, water depth and surf grow with the canvas, while people and boats keep their pixel size, so a bigger screen shows more coast rather than bigger blocks.
* **Everything has its own space.** Whatever stays put or wanders a little (a moored boat, a swimmer, a turtle, a seal) gets a spot where everything it can reach is clear. Whatever crosses the whole scene (a boat under way, a whale and her calf, a dolphin pod, a beach walker) gets a course of its own, worked out once for the beach, that swings out around everything already there and every course before it, so courses never cross, whatever the speeds (`Engine/SceneSpace.swift`). Cars and strollers move on the real roads and footpaths, and only one at a time goes through any place where two of them could touch (`Engine/SceneTraffic.swift`).
* **Seven times of day, blended.** Each time of day (blue hour, sunrise, morning, midday, golden hour, sunset, night) has its own light for the sun and for the shade. As the hours pass the wallpaper blends between them, and builds the next one in the background before it's needed. Everything that casts a shadow is recorded with its height, so the shadows are redrawn for wherever the sun is, a few milliseconds each time it moves.

To see a beach without running the app, `tools/snapshot/run.sh` renders a frame of any coast with the app's own engine:

```sh
tools/snapshot/run.sh --coast waikiki --hour 16.5 --out waikiki.png
tools/snapshot/run.sh --coast pipeline --seed 12 --weather storm --hour 15 --scale 2 --out storm.png
tools/snapshot/run.sh --coast hanauma --hours 15:19:0.25 --out frames/      # a run of hours, one PNG each
tools/snapshot/run.sh --coast kaanapali --date 2026-12-24 --hour 22 --out moon.png # another day (a full moon)
```

`tools/physics/run.sh` checks that nothing solid ever passes through anything else: it builds every coast, runs ten minutes of each while the beach fills and empties, and reports any pixel where two things were drawn over each other (or one over a pier, the land, or something on the sand), and anyone stuck in traffic. With `--hours` it runs part of a real day at the real pace and also counts anyone who appeared or vanished on the spot instead of walking:

```sh
tools/physics/run.sh                                            # every coast, seeds 1–3
tools/physics/run.sh --coasts waikiki,napili --seeds 1-8 --size 432x280
tools/physics/run.sh --coasts waikiki --hours 7-12 --step 0.5           # a real morning: the beach filling up
```

## Repository

| | |
|---|---|
| `macos/Windward/main.swift` | the app: menu bar, settings, the wallpaper windows and the frame timer |
| `macos/Windward/Engine/` | the engine: `Scene*.swift` builds a beach and moves what's in it, `Live.swift` runs its day, `Engine.swift` drives a display and the GPU, and `Windward.metal` draws the pixels |
| `macos/Windward/Data/` | `coasts.json` (the coasts, times of day and weather) and `sites.json` (the real beaches' maps) |
| `macos/build.sh`, `macos/Info.plist`, `macos/AppIcon.iconset` | the build |
| `tools/beaches.json`, `tools/fetch_osm.py`, `tools/build_sites.py` | the real beaches' OpenStreetMap data (uv scripts) |
| `bin/` | [Hermit](https://cashapp.github.io/hermit/): the repo's pinned tools (uv) |
| `tools/snapshot/` | renders a frame of a coast to a PNG |
| `tools/physics/` | checks that nothing passes through anything else |
| `docs/` | the images and videos in this README |
| `tools/islands.py` | draws the islands' coastlines for the Coast menu's map, from OpenStreetMap |
| `tools/og/` | draws `site/og.png`, the card a shared link to the site shows (`tools/og/render.sh`) |
| `site/` | [windward.day](https://windward.day): the download page. Its beach pictures (`site/beaches/`) are cut from `docs/hawaii.png`; `npm run deploy` (`cloudflare.config.ts`) puts it on Cloudflare |
