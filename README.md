# AgyMeter

A macOS menu bar meter for your Google Antigravity quota.

The menu bar shows how much Gemini quota is left, such as `91%`: the lower
of its 5-hour and weekly limits. It shows `?%` when a refresh fails; the
panel says why. Click it to open a panel with a card for
each model group (Gemini, Claude/GPT). Each card shows:

- the 5-hour and weekly limits, each as a bar of what's left
- a pace marker where the bar would be if usage kept pace with the window's
  elapsed time; the bar turns amber when you're ahead of it
- when each limit resets

The panel also has Refresh, Start at login and Quit.

Usage is read with the Antigravity CLI's own `agy usage --json` once a minute,
on wake, and when the panel opens. AgyMeter only reads; it never changes
anything in Antigravity.

## Requirements

- macOS 14 or later
- Antigravity, with its CLI at `~/.gemini/bin/agy` and you signed in. Check
  with `agy usage`. If the CLI is somewhere else, set `AGY_PATH`.
- Swift 6 (Xcode or the Command Line Tools) to build

## Build and run

```sh
./scripts/build-app.sh            # builds build/AgyMeter.app
./scripts/build-app.sh --install  # also copies it to ~/Applications and opens it
./scripts/test.sh                 # runs the tests
```

`swift run AgyMeter` also works for a quick debug run (without Start at login).

To render the panel with live data to an image, for a screenshot:

```sh
build/AgyMeter.app/Contents/MacOS/AgyMeter --snapshot panel.png
```

The renderer can't draw buttons or checkboxes, so they show as placeholders
in the image.

## Layout

| Path | What |
| --- | --- |
| `Sources/AgyMeterCore` | Finds and runs `agy`, parses its answer, does the pace math. No UI. |
| `Sources/AgyMeter` | The SwiftUI menu bar app. |
| `Tests/AgyMeterCoreTests` | Swift Testing tests, with a recorded `agy usage --json` answer. |

## Notes for building with only the Command Line Tools

- SwiftUI's macros (`@State` and the like) ship only with Xcode, so the app
  doesn't use them: it keeps its state in `@Observable` models instead.
- Swift Testing's macro plugin is in a folder SwiftPM doesn't search;
  `scripts/test.sh` passes its path to the compiler.
- A `MenuBarExtra` label must stay a plain `Text` (or `Image`). Anything richer,
  such as a `TimelineView`, leaves no menu bar item at all.

## Roadmap

A desk display on a Waveshare ESP32-S3-Touch-AMOLED-2.16, fed over Bluetooth
LE by a bridge built on `AgyMeterCore`.

Inspired by [Clawdmeter](https://github.com/HermannBjorgvin/Clawdmeter); no
code is shared with it.
