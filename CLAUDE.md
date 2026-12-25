# AiMeter

A macOS menu bar app that shows AI usage limits (Antigravity, Claude Code and
Codex) and Mac CPU/memory pressure, and firmware for a Waveshare
ESP32-C6-Touch-AMOLED-2.16 desk display that shows them, fed over Bluetooth
LE. A Stream Deck plugin shows the limits too. Renamed from AgyMeter on
2026-12-10.

The README is for people installing it. `docs/how-it-works.md` is the full
description: what it shows and where the numbers come from.
`docs/development.md` has building, releasing, the file table, and how to add
a source. `docs/protocol.md` is the
Bluetooth message format; `docs/limits-file.md` is the format of `limits.json`,
which other programs read; `docs/ui-design.md` (with interactive HTML
playgrounds in `docs/mockups/`) is the desk display UI design spec. Read the
part you're changing before changing it.

## Layout

- `mac/`: SwiftPM package. `AiMeterCore` (model, pace math, providers,
  `DevicePayload`; no UI), `AiMeterBLE` (`DisplayLink`), `AiMeter` (the app).
- `firmware/`: PlatformIO, Arduino on ESP-IDF, LVGL 8.4, NimBLE-Arduino.
- `streamdeck/`: the Stream Deck plugin. TypeScript, `@elgato/streamdeck`.
- `web/`: the display's web installer, published by `release.yml`.
- `docs/`, and one `README.md` at the root. Don't add per-folder READMEs.

## Commands

Mac (run from `mac/`):

```sh
./scripts/test.sh                      # Swift Testing; plain `swift test` can't find it
./scripts/build-app.sh --install       # builds, signs ad hoc, installs to ~/Applications, relaunches
build/AiMeter.app/Contents/MacOS/AiMeter --snapshot out.png   # renders the panel with live data
```

Firmware (run from `firmware/`; if `pio` isn't on PATH, it's in
`~/.platformio/penv/bin/`):

```sh
pio test -e native                              # pure-logic tests on this Mac
pio run -e waveshare-c6-amoled-216              # always pass -e
esptool --port <port> flash-id                  # before every flash
pio run -e waveshare-c6-amoled-216 -t upload --upload-port <port>
```

Stream Deck plugin (run from `streamdeck/`, Node 24):

```sh
npm run preview    # every key at http://localhost:4173, redrawn on each edit
npm run check      # type check, build, tests
npm run watch      # rebuilds, and restarts it on the user's own Stream Deck
```

## Rules

- Commit and push only when the user asks, and each request covers only
  that change. Work on `main` (that's how this repo has gone so far).
- Before flashing, run `esptool flash-id` and check it says ESP32-C6. An
  ESP32-S3 board shows up under the same USB name.
- Clawdmeter (github.com/HermannBjorgvin/Clawdmeter) inspired this but has no
  licence. Use facts from it, never its code.
- Claude Code's OAuth token: read only, through `/usr/bin/security`. Never
  refresh, store or log it; send it only to api.anthropic.com. Don't print
  it into the conversation either. Nothing reads it until the user turns
  Claude Code usage on (`ClaudeCodeProvider.optIn`).
- Keep the Mac and the display in step:
  - The pace, tint and formatting rules exist twice: `AiMeterCore`
    (`Usage.swift`, `Format.swift`) and `firmware/src/reading.cpp`.
  - So do the CPU and Memory rules (names, tints, Swap I/O format and
    log scale): `SystemReading.swift` and `firmware/src/system.cpp`.
  - The tint rules also have a copy in the Stream Deck plugin: `limitColor`,
    `THERMAL` and `MEMORY` in `streamdeck/src/view.ts`.
  - The protocol example is tested on both sides; the Mac's
    `DevicePayloadTests` and the firmware's `test_main.cpp` must agree.
  - A protocol change also goes in `docs/protocol.md`.
- `limits.json` is read by `streamdeck/`, whose tests use that page's example,
  and by programs outside this repo. A change to
  `LimitsFile.swift` also goes in `docs/limits-file.md`, whose example is
  tested (`LimitsFileTests`). Raise `LimitsFile.version` only for a change
  that breaks readers, as that page defines it.
- When behaviour changes, update `docs/how-it-works.md` (and the README and
  `docs/protocol.md`, where they mention it) in the same change.
- For UI changes, update and confirm the interactive HTML mockup in
  `docs/mockups/` with the user before implementing in SwiftUI or LVGL.
- After changing the summary, system or Codex mockup, refresh the README's
  display screenshots: `node docs/images/make-screenshots.mjs` (Node 22+,
  Chrome; no npm install). Look at the new `docs/images/display-*.png` before
  committing them. It's repeatable, so a screen that didn't change gives an
  identical file. To add or change a shot, edit the `shots` list at its top
  and the README's table, keeping the captions true to the pictures.
- Stream Deck keys: show the user a change in `npm run preview` before anything
  else, and add an example to `scripts/preview.ts` for anything new a key can
  say. Ask before `npm run link`, which installs the plugin.
- The Stream Deck plugin only reads `limits.json`: no network requests and no
  sign-ins. Keep `view.ts` and `render.ts` free of the SDK, so that the tests
  and the preview can run them.
- Never change a `UUID` in the plugin's manifest once it's released. It breaks
  the keys people have placed.
- `AgyCLI`, `AgyError` and `AGY_PATH` keep their names: they're about
  Antigravity's `agy` command, not the project.

## Gotchas

- Command Line Tools only, no Xcode, so no SwiftUI macros (`@State`,
  `#Preview`). State lives in `@Observable` classes held as plain `let`s.
- The native firmware tests build only the files listed in `platformio.ini`'s
  `build_src_filter`. A new pure-logic file needs adding there. Keep LVGL,
  Arduino and NimBLE out of those files.
- Opening the board's serial port may miss the boot log. To see it, reset
  with `esptool ... chip-id`, then read straight away, using
  `~/.platformio/penv/bin/python` (it has pyserial; the system one doesn't).
  Log lines start with `aimeter:`.
- The IDE's clang errors on firmware files (unknown `-march`, unknown flags)
  are noise. The PlatformIO build is what counts.
- A changed bundle ID or signature makes macOS ask for Bluetooth permission
  again. If the app won't connect after a reinstall, check System Settings ›
  Privacy & Security › Bluetooth before debugging.
- NimBLE-Arduino 2.x doesn't advertise again after a disconnect unless told
  to; `ble.cpp` turns that on. Keep it.
- Stream Deck keys are drawn at 144 x 144 but shown at 72 x 72 (tick "Real
  size" in the preview). Stream Deck's SVG support is basic: plain shapes and
  text attributes, no CSS or filters.
