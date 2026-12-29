# Developing AiMeter

Building, testing and flashing AiMeter from source, and where things are.
What it does and why is in [how-it-works.md](how-it-works.md).

## Build and run

The Mac app is a Swift package in `mac/`. Build and test from there:

```sh
cd mac
./scripts/build-app.sh            # builds mac/build/AiMeter.app
./scripts/build-app.sh --install  # also copies it to ~/Applications and opens it
./scripts/test.sh                 # runs the tests
```

`swift run AiMeter` (in `mac/`) also works for a quick debug run, without
Start at login.

To render the panel with live data to an image, for a screenshot:

```sh
build/AiMeter.app/Contents/MacOS/AiMeter --snapshot panel.png
```

The renderer can't draw buttons or checkboxes, so they show as placeholders
in the image.

### Firmware

The firmware is for the Waveshare ESP32-C6-Touch-AMOLED-2.16: a 480×480
AMOLED on an ESP32-C6, which has no PSRAM, so the screen is drawn in strips
from internal RAM. It's a PlatformIO project, with the platform and library
versions pinned in `firmware/platformio.ini`. It shows `--` and "Waiting
for Mac" until the Mac app connects and sends a reading.

Its version comes from git when it's built (`firmware/tools/version.py`): the
latest `v*` tag, plus how many commits past it. Fetch the tags, or a clone
without them builds as `dev`.

```sh
cd firmware
pio run -e waveshare-c6-amoled-216              # build
pio run -e waveshare-c6-amoled-216 -t upload    # build and flash the board over USB
pio test -e native                              # the parser and reading rules, on this computer
pio device monitor                              # its serial log
```

If `pio` isn't on your `PATH`, it's at `~/.platformio/penv/bin/pio`.

#### Backing up and restoring the factory demo

Flashing AiMeter replaces Waveshare's factory demo, and Waveshare doesn't
publish an image of it. Back up the board's whole 16 MB flash before the first
flash, and check the copy against the board:

```sh
esptool --port <port> read-flash 0 0x1000000 waveshare-c6-amoled-216-factory.bin
esptool --port <port> verify-flash 0 waveshare-c6-amoled-216-factory.bin
```

To put the factory demo back:

```sh
esptool --port <port> write-flash 0 waveshare-c6-amoled-216-factory.bin
```

`esptool` comes with PlatformIO: run it as
`~/.platformio/penv/bin/python -m esptool`. `<port>` is the board's USB port;
`ls /dev/cu.usbmodem*` lists the candidates. The ESP32-S3 and ESP32-C6
both show up as the same "USB JTAG/serial debug unit", so check the chip with
`esptool --port <port> flash-id` before writing, `pio run -t upload` included.

### Stream Deck plugin

The plugin is TypeScript, in `streamdeck/`, and needs Node.js 24. It only reads
[`limits.json`](limits-file.md).

```sh
cd streamdeck
npm install
npm run preview   # every key at http://localhost:4173, redrawn as you edit
npm run check     # type check, build and tests
npm run link      # once, after a build: adds this folder to Stream Deck as a plugin
npm run watch     # rebuilds and restarts the plugin when a file changes
npm run pack      # makes the installer in dist/
```

The preview needs neither Stream Deck nor the plugin installed. It shows your
own limits, if AiMeter is running, and an example of everything a key can say.
Its keys do nothing when clicked. Stream Deck draws SVG more simply than a
browser does, so check a new design on a real key too.

If you installed the plugin from a release, uninstall that copy before
`npm run link`. Its logs are in `io.github.al8.ai-meter.sdPlugin/logs/`.

## Releasing

1. Set the version in `mac/Resources/Info.plist` (`CFBundleShortVersionString`,
   and raise `CFBundleVersion`), and push it to `main`.
2. Tag it: `git tag v0.2.0 && git push origin v0.2.0`.

`release.yml` then runs the tests, builds the firmware, attaches it to a GitHub
release with checksums, adds the Stream Deck plugin's installer, and publishes
the web installer. The plugin gets its version from the tag; the `0.0.0.1` in
its manifest only marks a copy built from source.

To try the installer before that, with the board plugged in:

```sh
(cd firmware && pio run -e waveshare-c6-amoled-216)
web/build-site.sh test /tmp/aimeter-site
python3 -m http.server -d /tmp/aimeter-site   # then open http://localhost:8000 in Chrome
```

## Adding a source

Another AI company takes, on the Mac, a folder in
`mac/Sources/AiMeterCore/Providers/` with a type conforming to
`UsageProvider` (`UsageProvider.swift` says what it must give), and a line
in `UsageStore.defaultProviders()`. A provider whose readings shouldn't go
to the display sets `showsOnDisplay` to false. On the display, it takes a file in
`firmware/src/sources/` defining its `SourceInfo`, its icon (made with
`firmware/tools/make_logo.swift`), and a line in `kSources`
(`firmware/src/sources.cpp`). The provider's `deviceSource` and the
`SourceInfo`'s `key` must match: they're the messages' `s` key.
The summary screen has room for three cards, one per source set up on the
Mac. A provider whose tool may be missing reports that with an error that
offers Retry: the Mac then sends the display a "source absent" message
([protocol.md](protocol.md)), which hides the source's screen and card.
A provider that needs the user's agreement first gives an `optIn`, and stays
off until they turn it on. Every provider is also in `limits.json`, by its
`id`: add it to [limits-file.md](limits-file.md), and don't change it later.
To give it a Stream Deck key, add a class in `streamdeck/src/actions.ts`,
register it in `plugin.ts`, and list it in the plugin's `manifest.json`.

## Layout

| Path | What |
| --- | --- |
| `mac/` | The macOS menu bar app, a Swift package. |
| `mac/Sources/AiMeterCore/` | The usage model and pace math, the CPU and Memory rules (`SystemReading`) and sampler, the display's messages (`DevicePayload`), the file for other programs (`LimitsFile`, `LimitsFileWriter`), which display to connect to (`DisplayChoice`), and its leftover entries in macOS (`OldPairings`). No UI, no Bluetooth. |
| `mac/Sources/AiMeterCore/Providers/` | `UsageProvider`, the interface each source implements, and a folder per source: `Antigravity/` (runs `agy usage` and parses it), `ClaudeCode/` (reads Claude Code's sign-in and asks the usage endpoint) and `Codex/` (runs `codex app-server` and parses its rate limits). |
| `mac/Sources/AiMeterBLE/` | `DisplayLink`: finds the display, pairs with it, keeps the connection, and writes messages to it. |
| `mac/Sources/AiMeter/` | The app: `UsageStore` (polling each provider, and sending each result to the display), `BrightnessFollower` (the built-in screen's brightness, for the display), `SystemMonitor` (CPU and memory once a second, for the panel) and `SystemFollower` (sends those samples to the display), `LimitsFollower` (keeps `limits.json` current), `LoginItem`, `Snapshot`, and `Views/` with one file per view. |
| `mac/Tests/AiMeterCoreTests/` | Swift Testing tests, with a recorded `agy usage --json` answer. |
| `mac/scripts/` | `build-app.sh` and `test.sh`. |
| `mac/Resources/Info.plist` | The app bundle's Info.plist. |
| `firmware/` | Firmware for the Waveshare ESP32-C6-Touch-AMOLED-2.16, a PlatformIO project. |
| `firmware/src/board.h` | The board's pins, from Waveshare's examples. |
| `firmware/src/display.cpp` | Starts the panel and links it to LVGL. |
| `firmware/src/power.cpp` | The AXP2101 power chip: supply rails and the panel's reset. |
| `firmware/src/buttons.cpp` | The three side buttons (GPIO 9, 18 and 10). `press.h` debounces them and times holding +. |
| `firmware/src/touch.cpp` | The CST9217 touch controller, polled for swipes. |
| `firmware/src/imu.cpp` | The QMI8658 motion sensor's accelerometer. |
| `firmware/src/orientation.cpp` | Which way up the display is, from the accelerometer. |
| `firmware/src/idle.cpp` | When the panel turns off and wakes. |
| `firmware/src/brightness.cpp` | The four brightness levels, saved on the board. |
| `firmware/src/ui.cpp` | The meter screens: the summary, then one per source. |
| `firmware/src/sources.cpp` | The sources the display has a screen for, in order. |
| `firmware/src/sources/` | One file per source with its `SourceInfo`, and its icon as an LVGL image, generated by `firmware/tools/make_logo.swift` from the press kits of [Antigravity](https://antigravity.google/press/) and [Anthropic](https://www.anthropic.com/press-kit), and OpenAI's Blossom from [openai.com/brand](https://openai.com/brand/) (made white for the black screen). |
| `firmware/src/reading.cpp` | Pace, colour and formatting rules, the same as the Mac app's. |
| `firmware/src/ble.cpp` | The Bluetooth LE service the Mac writes to, and pairing. |
| `firmware/src/protocol.cpp` | Parses the Mac's messages. |
| `firmware/src/main.cpp` | Takes messages, redraws, switches screens, and keeps the clock and the status lines current. |
| `firmware/test/` | Tests for the parser, reading rules, brightness, orientation, screen switching, button holds and the panel's idle rule, run on this computer. |
| `firmware/lib/esp_lcd_sh8601/` | Espressif's panel driver (Apache-2.0), copied from Waveshare's examples. |
| `case/` | The display's case, as a Bambu Studio 3MF project (see the README). |
| `web/` | The [web installer](https://al8.github.io/ai-meter/) for the display: its page, and `build-site.sh`, which adds [ESP Web Tools](https://github.com/esphome/esp-web-tools), the built firmware, and the [UI mockups](https://al8.github.io/ai-meter/mockups/), each marked with the commit it's from. |
| `streamdeck/src/` | The Stream Deck plugin: `limits.ts` (reads and checks `limits.json`), `view.ts` (what a key or the Neo's infobar says), `render.ts` (draws it as SVG), `actions.ts` (the keys, the infobar and their timer) and `plugin.ts` (starts it). |
| `streamdeck/io.github.al8.ai-meter.sdPlugin/` | What Stream Deck installs: the manifest, icons (`icon.png` is drawn from `scripts/icon.svg`), the infobar's layout, and the settings pages. `bin/` is built. |
| `streamdeck/scripts/preview.ts` | The preview of the keys and the infobar, and its examples. |
| `streamdeck/test/` | Tests for the reader and the views, using the example in `limits-file.md`, and one that runs the built plugin against a stand-in for Stream Deck. |
| `docs/` | `how-it-works.md`, this page, `images/` (the README's pictures; `make-screenshots.mjs` remakes the display ones from the mockups), `limits-file.md` (the format of `limits.json`), `protocol.md` (the Bluetooth message format), `ui-design.md` and its interactive `mockups/`. |
| `.github/workflows/` | `ci.yml` runs the tests and builds every part on pushes to main and on pull requests; `release.yml` publishes a release. |

## Notes for building with only the Command Line Tools

- SwiftUI's macros (`@State` and the like) ship only with Xcode, so the app
  doesn't use them: it keeps its state in `@Observable` models instead.
- Swift Testing's macro plugin is in a folder SwiftPM doesn't search;
  `mac/scripts/test.sh` passes its path to the compiler.
- A `MenuBarExtra` label must stay a plain `Text` (or `Image`). Anything richer,
  such as a `TimelineView`, leaves no menu bar item at all.
