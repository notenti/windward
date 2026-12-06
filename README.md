# Windward

**Procedurally generated beaches for your desktop.**

<a href="https://github.com/notenti/windward/releases/latest/download/Windward.zip"><b>Download for Mac</b></a> · free · macOS 13 or later · [windward.day](https://windward.day)

![A day at Waikīkī in Windward, from dawn to night](docs/windward.gif)

Windward turns your Mac's wallpaper into a living pixel-art beach, seen from above. It follows your clock: the sun comes up, the beach fills up by lunch, boats come and go, the tide moves, and the lights come on at dusk. It sits behind your desktop icons, on every display and every Space, and lives in the menu bar.

## What to expect

* **Thirteen real beaches** on Oʻahu and Maui, laid out from OpenStreetMap. The people, boats, weather and happenings are generated fresh every day, so no two days look the same. By default you get a new beach every morning.
* **A real day.** Sunrise and sunset match the beach's location and the season. Shadows move with the sun, and nights follow the real moon.
* **Daily weather** that suits the beach: morning fog, afternoon clouds, passing showers, a storm, overcast or clear.
* **Little moments.** A wave steals someone's flip-flops, a turtle hauls out to bask, a lifeguard paddles out. On Friday and Saturday nights there are fireworks.
* **Easy on your battery.** It pauses whenever nobody can see the desktop (a full-screen app, a locked screen, sleeping displays) and slows down in Low Power Mode. You can also make it slow down or pause on battery.
* **It's a wallpaper, not a game.** There's nothing to click on the desktop. Everything is in the menu bar.

## Install

1. [Download **Windward.zip**](https://github.com/notenti/windward/releases/latest/download/Windward.zip) and unzip it.
2. Drag **Windward.app** into your **Applications** folder.
3. Open it. Windward isn't notarized by Apple yet, so the first time, macOS will stop it:
   * **macOS 15 Sequoia and later:** click **Done**, open **System Settings › Privacy & Security**, scroll down and click **Open Anyway** next to Windward.
   * **macOS 13 Ventura and 14 Sonoma:** right-click Windward.app, choose **Open**, then click **Open**.

You only need to do this once. After a few seconds the beach fills your desktop and a note points at the waves icon in the menu bar. Turn on **Open Windward at login** there or in Settings to keep it running.

## Using it

Click the waves icon in the menu bar to:

* **Pick a beach** on a pixel map of the islands, keep **A new beach every day**, or **Shuffle**.
* **Change the weather**, or leave it to suit the beach.
* **Play the day's highlights:** a whole day at this beach in a few minutes.
* **Show conditions on the desktop:** the beach, weather, sunrise and sunset, crowd and tide, in a corner.
* **Pause** it, or open **Settings…** (⌘,) for pixel size, smoothness, what to do on battery, and Open at login.

## Uninstall

If you turned on Open Windward at login, turn it off in Settings first. Then quit Windward from its menu and move Windward.app to the Trash. Your desktop picture comes straight back.

## Build it yourself

You need macOS 13 or later and Apple's command line tools (`xcode-select --install`):

```sh
git clone https://github.com/notenti/windward.git
cd windward
./macos/build.sh
open dist/Windward.app
```

How it works, the beach data and the developer tools are in [docs/DEVELOPING.md](docs/DEVELOPING.md).

## License and credits

Windward is free software under the [MIT License](LICENSE). Beach layouts come from [OpenStreetMap](https://www.openstreetmap.org/copyright), © OpenStreetMap contributors, available under the Open Database License.
