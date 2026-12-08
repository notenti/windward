# Developing Windward

Everything here is for working on Windward itself. To just use it, see the [README](../README.md).

## Build it

You need macOS 13 or later and Apple's command line tools (`xcode-select --install`), but not Xcode:

```sh
git clone https://github.com/notenti/windward.git
cd windward
./macos/build.sh
open dist/Windward.app
```

You get one universal app for Apple silicon and Intel Macs, signed ad hoc so it runs on the Mac that built it.

## Releasing

Push a tag like `v1.0.0` (or run the **macOS app** workflow with a version). CI builds the app, stamps the version into it, and publishes a GitHub release with `Windward.zip`, `appcast.xml` (for [updates](#updates)) and the notes in `.github/release-notes.md`. The site's download button always points at the latest release, and installed copies update themselves to it.

[windward.day](https://windward.day) deploys itself (the **Site** workflow) whenever anything it's made from changes on `main`: `site/`, `web/`, the engine and its data. So the beach running live there is `main`'s engine, which can be a little ahead of the latest release. Each release deploys it too, from the release's commit. That needs two more repository secrets:

| Secret | What it is |
|---|---|
| `CLOUDFLARE_API_TOKEN` | a Cloudflare API token (**My Profile › API Tokens**) with **Workers Scripts: Edit** on the account and **Workers Routes: Edit** on the windward.day zone |
| `CLOUDFLARE_ACCOUNT_ID` | the account's ID (the Workers overview shows it) |

To deploy it by hand, run the **Site** workflow from the Actions tab, or `npm run deploy` here (it builds the live beach first, so it needs the WebAssembly toolchain below).

### Signing and notarizing

Releases are signed with a Developer ID and notarized by Apple, so they open without Gatekeeper's warning. CI does it with these repository secrets (**Settings › Secrets and variables › Actions**); every build is signed, and the release job notarizes the one it publishes. Without the secrets, builds are signed ad hoc and nothing is notarized, so people would have to approve the app in **Privacy & Security** the first time they open it.

| Secret | What it is |
|---|---|
| `MACOS_CERT_P12` | your **Developer ID Application** certificate and its private key, exported from Keychain Access as a .p12, then base64-encoded (`base64 -i cert.p12 \| pbcopy`) |
| `MACOS_CERT_PASSWORD` | the password you gave the .p12 |
| `MACOS_SIGN_IDENTITY` | the certificate's name, e.g. `Developer ID Application: Your Name (TEAMID)` |
| `APPSTORE_API_KEY_P8` | an App Store Connect API key's .p8 file, its whole text (**Users and Access › Integrations**, Developer access) |
| `APPSTORE_API_KEY_ID` | that key's ID |
| `APPSTORE_API_ISSUER_ID` | the Issuer ID shown above the keys |

If the certificate or API key is renewed, replace the matching secrets; nothing else changes.

### Updates

Installed copies update themselves with [Sparkle](https://sparkle-project.org). Once a day each one reads `appcast.xml` from the latest GitHub release (`SUFeedURL` in `macos/Info.plist`), and when it lists a newer version, downloads that release's `Windward.zip` in the background and installs it when Windward quits. **Check for Updates…** in the menu checks at once and offers to install and relaunch.

Some updates can't install by themselves (one that needs an administrator's password, say). Sparkle shows those right away only when its alert would be in front of you (just after launch, or when the Mac has been idle), and Windward comes forward with it. Otherwise the update waits at the top of the menu as **Update to Windward …**, rather than an alert opening behind your work: Sparkle's [gentle reminders](https://sparkle-project.org/documentation/gentle-reminders), in `main.swift` under Updates.

An update is only installed if its EdDSA signature checks out against the public key built into the copy that's running, so updates have to be signed with the matching private key. The release job does that: after notarizing, it signs `Windward.zip` with Sparkle's `sign_update`, checks the signature against the key inside the app it's publishing, and publishes `appcast.xml` with the release. Nothing else writes an appcast, so pull request and branch builds are never offered to anyone.

It needs one secret and one variable, set once, in **Settings › Secrets and variables › Actions**:

| | Name | What it is |
|---|---|---|
| Secret | `SPARKLE_PRIVATE_KEY` | the EdDSA private key that signs updates, as `generate_keys -x` exports it (one line of base64) |
| Variable | `SPARKLE_PUBLIC_KEY` | its public key, as `generate_keys` prints it: `build.sh` puts it in the app's `Info.plist` as `SUPublicEDKey` |

To make the key pair, on your Mac:

```sh
"$(./macos/sparkle.sh)/bin/generate_keys"                    # makes the pair in your login keychain and prints the public key
"$(./macos/sparkle.sh)/bin/generate_keys" -x sparkle-key.txt # exports the private key
```

Put the printed public key in the `SPARKLE_PUBLIC_KEY` variable (the **Variables** tab) and the contents of `sparkle-key.txt` in the `SPARKLE_PRIVATE_KEY` secret, then delete `sparkle-key.txt`. The private key stays in your keychain (`generate_keys -p` prints its public key again). Never commit it.

Keep that key pair for good. Every copy out there only accepts updates signed with the key it was built with: if the private key is lost, or the pair is replaced, those copies can't update any more, and people have to download Windward again by hand.

Without the variable, builds (yours, a fork's) run as usual but never check for updates, and **Check for Updates…** is greyed out. Without the secret, releases are still published, just without an appcast, so nobody is offered them. If the secret and the variable aren't from the same pair, the release job stops before publishing anything.

Sparkle comes from `macos/sparkle.sh`, which downloads it at a pinned version and checks its SHA-256 (into `build/sparkle/`). To move to a newer Sparkle, change the version and checksum there. The app is built with Sparkle.framework in `Contents/Frameworks`, without its XPC services, which only sandboxed apps need, and it's signed inside out (Sparkle's helpers, the framework, then the app) with the same identity as the app.

## The beaches' map data

To refresh the map data or add a beach, edit `tools/beaches.json` and run the two scripts. They're [uv](https://docs.astral.sh/uv/) scripts, and the repo pins uv with [Hermit](https://cashapp.github.io/hermit/), so activating the environment is all the setup there is:

```sh
. bin/activate-hermit                 # puts the repo's pinned uv on your PATH (it downloads on first use)
tools/fetch_osm.py osm/               # download OpenStreetMap features around each beach (Overpass API)
tools/build_sites.py osm/             # rebuild macos/Windward/Data/sites.json
```

## Weather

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

## The live beach on the site

windward.day runs the app's own engine. `web/` compiles `macos/Windward/Engine/*.swift` (all but `Engine.swift`, the Metal host) to WebAssembly, and `web/shaders/` has `Windward.metal`'s two kernels in WGSL, for WebGPU. The page shows only the real scene: a sea in the colour of the visitor's hour, then today's beach, running live at their time of day in a Web Worker (`site/live/`), fading in once its first moments are worked out. Where it can't run (no WebGPU, a phone, reduced motion, Save-Data) it shows the stills instead.

It needs the swift.org toolchain and its Swift SDK for WebAssembly, of exactly the same version ([swift.org's guide](https://www.swift.org/documentation/articles/wasm-getting-started.html)). Xcode's Swift can't build for it. Then:

```sh
web/build.sh       # the engine, shaders and data into site/live/ (not committed; npm run deploy runs it first)
web/check.sh       # the web build against the app, pixel for pixel, in a browser with WebGPU
```

The engine files build for both: on WebAssembly they use FoundationEssentials (all of Foundation would bring ICU, most of the download), and `web/Sources/WindwardWeb/` fills in the rest (`Web.swift` stands in for `Engine.swift`). Keep new engine code to what FoundationEssentials has, or CI's web build fails.

**Changing `Windward.metal`?** Make the same change to `web/shaders/`, run `web/check.sh`, then put `Windward.metal`'s new sha256 at the top of `web/shaders/windward.wgsl`. CI (`web/check-port.sh`) fails while the WGSL names an older one, so the site can't drift from the app. The check allows a level or two on things that move (the C library's `sin` and `exp` round a last bit differently from macOS's), and nothing more.

## Repository

| | |
|---|---|
| `macos/Windward/main.swift` | the app: menu bar, settings, the wallpaper windows and the frame timer |
| `macos/Windward/Engine/` | the engine: `Scene*.swift` builds a beach and moves what's in it, `Live.swift` runs its day, `Engine.swift` drives a display and the GPU, and `Windward.metal` draws the pixels |
| `macos/Windward/Data/` | `coasts.json` (the coasts, times of day and weather) and `sites.json` (the real beaches' maps) |
| `macos/build.sh`, `macos/Info.plist`, `macos/AppIcon.iconset` | the build |
| `macos/sparkle.sh` | fetches Sparkle, the updater, at a pinned version |
| `tools/icon/` | draws the app icon and `site/icon.png` from a frame of Lanikai (`tools/icon/run.sh`) |
| `tools/beaches.json`, `tools/fetch_osm.py`, `tools/build_sites.py` | the real beaches' OpenStreetMap data (uv scripts) |
| `bin/` | [Hermit](https://cashapp.github.io/hermit/): the repo's pinned tools (uv) |
| `tools/snapshot/` | renders a frame of a coast to a PNG |
| `tools/physics/` | checks that nothing passes through anything else |
| `docs/` | the README's pictures (`windward.gif`, from `tools/snapshot/`) and this file |
| `tools/islands.py` | draws the islands' coastlines for the beach map, from OpenStreetMap |
| `tools/og/` | draws `site/og.png`, the card a shared link to the site shows (`tools/og/render.sh`) |
| `site/` | [windward.day](https://windward.day): the download page. Its beach pictures (`site/beaches/`) are 480×300 stills from `tools/snapshot` (half past noon, clear, seed 1), rendered again when a beach's look changes. `site/live/` runs the beach live in their place where it can. `site/fonts/` holds the page's two typefaces, served from the site itself. Changes to it on `main`, and each release, deploy it to Cloudflare (`.github/workflows/site.yml`, `cloudflare.config.ts`), as does `npm run deploy` |
| `web/` | the engine for the web: the WebAssembly package (`Package.swift`, `Sources/`), the WGSL kernels (`shaders/`), `build.sh`, and the checks against the app (`check.sh`, `check/`, `check-port.sh`) |
