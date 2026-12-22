# AiMeter Bluetooth protocol

How the Mac app sends usage readings to the display. The Mac app is the
Bluetooth LE central; the display is the peripheral. Version 1.

## Finding the display

The display advertises this service:

| | UUID |
| --- | --- |
| Service | `6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701` |
| Reading characteristic (write) | `6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701` |
| Version characteristic (read) | `6a7c0003-5b1e-4d2a-9c3f-a6e1d0b4c701` |

Its name is `AiMeter` and the last two bytes of the board's address, such as
`AiMeter 169C`, in the scan response. The advertisement also has 3 bytes of
manufacturer data: `FF FF` (no registered company), then the pairing state:

| State | Meaning |
| --- | --- |
| `0` | Not paired. |
| `1` | Paired with a Mac. Others leave it alone. |
| `2` | Not paired, and asking to be: someone held + for 5 seconds. Lasts a minute, or until a Mac connects. |

The Mac app scans for the service UUID, not the name. It connects at once to
a display that's asking; otherwise, after listening for 3 seconds, to the
only one not paired, or it lists them if there are several. Once paired it
goes back to that display and no other.

## Pairing

The display takes writes only over an encrypted link from a Mac that was
paired with a code. A write on any other link is refused with "insufficient
authentication", which makes macOS start pairing:

1. The display shows a new random 6-digit code, and the user types it into
   macOS's dialog (passkey entry, the display as "display only").
2. Both keep the keys, and use them to encrypt every later connection.

- Only LE Secure Connections is accepted, not the older method, whose code
  can be worked out from a recording of the pairing.
- A paired display refuses to pair with another Mac, and shows no code.
- A link that isn't encrypted within 60 seconds is dropped, so it can't keep
  the paired Mac out.
- The Mac writes one message first and the rest once that one is accepted.
  After a refusal it stops, until the user asks or the display does.
- Holding + for 5 seconds on a paired display deletes its keys, hangs up,
  gives it a new random Bluetooth address (its name stays), and clears
  every reading, the system history and the time from its screens. It then
  asks to pair (state `2`).

The new address is because macOS keeps its half of a pairing, and an app
can't remove it: at the old address, macOS would insist on the old keys and
fail. A display that starts up unpaired takes a new one too. The display
hangs up on its own Mac only when it's unpaired, so the Mac app takes that as
being forgotten, and a link that times out as the display being away.

The display enforces this; macOS gives an app no way to insist on it. A fake
display that never asks for a code could be sent readings, but only by a Mac
that isn't paired yet.

## The firmware's version

The version characteristic holds the firmware's version as UTF-8 text:
`0.2.0` for a release, `0.2.0+3 (a1b2c3d)` for firmware built 3 commits after
it, `dev (a1b2c3d)` before any release. Anyone may read it, paired or not. The
Mac reads it once a connection is trusted. Firmware from before
the version was added doesn't have it, and the Mac then shows no version.

## Sending a reading

The Mac writes one complete JSON object to the reading characteristic per
write, with a response. A write is at most 240 bytes; the display ignores
anything longer, and anything that isn't a version 1 reading.

Each message is for one source, and the display has a screen for each:

| Source | `s` | The Mac sends |
| --- | --- | --- |
| Antigravity | left out | after each refresh of `agy usage`, about once a minute |
| Claude Code | `"claude"` | after each refresh of Claude's usage, about every 3 minutes |
| Codex | `"codex"` | after each refresh of Codex's usage, about every 2 minutes; while the Codex CLI isn't installed, a [source absent](#a-source-thats-not-installed) message instead |

It sends a message after each refresh, whether it succeeded or not, and
again as soon as it connects: the newest of each source, one write each,
so a display that was out of range catches up on every screen. The display
keeps up to 4 writes that arrive before it has read them; past that it drops
the oldest.

### A reading

The Mac sorts the keys; the display doesn't depend on their order.

```json
{"c":54000,"g":[{"b":[{"r":912,"t":192,"w":300},{"r":951,"t":4800,"w":10080}],"n":"Gemini"},{"b":[{"r":1000,"t":-1,"w":300},{"r":1000,"t":-1,"w":10080}],"n":"Claude/GPT"}],"h":12,"v":1}
```

| Key | Meaning |
| --- | --- |
| `v` | Protocol version, `1`. |
| `s` | Optional. The source the message is for: `"claude"` for Claude Code, `"codex"` for Codex. Left out for Antigravity, the display's first screen. The display ignores a message for a source it has no screen for. |
| `g` | The groups, at most 4. For Antigravity, in the order `agy usage` lists them with Gemini first; Claude Code and Codex have one, `Plan`. The display shows only the first group of each source. |
| `n` | Group name, as the Mac app shortens it (`Gemini`, `Claude/GPT`, `Plan`), at most 23 bytes of UTF-8. |
| `b` | The group's limits, at most 2. |
| `w` | The limit's window in minutes: `300` (5 hours), `10080` (a week), or another length, such as Codex's Free plan's `43200` (30 days). The display tells the limits apart by this, and names a card by it: "5-hour", "Weekly", else whole days ("30-day"), hours or minutes. It shows the 5-hour and weekly limits when the group has either, and otherwise the first limit of another length, alone. |
| `r` | Share left, in thousandths: `0` to `1000`. |
| `t` | Whole minutes until the limit resets, as the Mac sends it; `-1` when the window hasn't started. |
| `c` | Optional. The Mac's local time, in seconds since midnight: `0` to `86399`. |
| `h` | Optional, sent with `c`. `12` for a 12-hour clock ("3:00 PM"), `24` for a 24-hour one ("15:00"); the Mac follows its own region settings. Anything but `12` means 24. |

The display counts `t` down from when the reading arrives, so its
countdowns stay right between readings. A limit whose countdown reaches 0
shows as full and not started until the next reading.

A Claude Code reading:

```json
{"c":54000,"g":[{"b":[{"r":650,"t":30,"w":300},{"r":795,"t":5640,"w":10080}],"n":"Plan"}],"h":12,"s":"claude","v":1}
```

A Codex reading on the Free plan, with its one 30-day limit (paid plans
send a 5-hour and a weekly limit, like Claude Code):

```json
{"c":54000,"g":[{"b":[{"r":890,"t":41940,"w":43200}],"n":"Plan"}],"h":12,"s":"codex","v":1}
```

### A failed refresh

When a refresh fails (`agy usage`, or Claude's usage endpoint), the Mac says
so instead of resending old numbers:

```json
{"c":54000,"e":"agy usage timed out","h":12,"v":1}
```

| Key | Meaning |
| --- | --- |
| `e` | Why the refresh failed, at most 60 bytes, for the display's status line. |
| `c`, `h`, `s` | Optional, as in a reading. |

The display then shows `--` on both cards of that source's screen and the
message in its status line.

### A source that's not installed

Not every Mac has every source: Antigravity needs `agy`, Claude Code needs
its sign-in in the keychain, and Codex needs the Codex CLI. While a source
is missing, the Mac sends this after each refresh instead of a failure:

```json
{"c":54000,"h":12,"s":"codex","v":1,"x":1}
```

For Antigravity, `s` is left out, as in its readings: `{"v":1,"x":1}`.

| Key | Meaning |
| --- | --- |
| `x` | `1`: the source isn't set up on the Mac. |
| `s` | The source, as in a reading; left out for Antigravity. |
| `c`, `h` | Optional, as in a reading. |

The display hides that source's screen and its summary card: `-`, `+`
and swipes skip the screen, and if it was showing, the display steps back
to the previous screen. Every source's screen is also hidden until the
first message for it arrives. Any reading or failure for the source shows
it again. The display remembers whether it last saw each source, so a
restart doesn't hide a screen the Mac still feeds. With no source set up,
the summary says "No AI tools on the Mac" (once the Mac has said so for
every source). A display with older firmware ignores this message.

### Screen brightness

For the display's "follows Mac" brightness setting, the Mac sends its
built-in screen's brightness whenever it changes by 1.5% or more, and again
when the link comes back:

```json
{"l":562,"v":1}
```

| Key | Meaning |
| --- | --- |
| `l` | The Mac's built-in screen brightness, in thousandths: `0` to `1000`. |

The display maps it onto its own range on an exponential curve, `0` being
off, and ignores it while set to a fixed level. The Mac always sends `0`
and `1000`, however small the change to them. A display with older firmware ignores the message.

### System metrics

For the display's Mac system screen (CPU, thermal pressure, memory pressure,
and swap activity), the Mac sends one message per second while connected:

```json
{"c":54000,"h":12,"m":{"cp":26,"cpu":82,"io":142,"mp":1,"pct":86,"sw":54,"th":1,"tot":360,"u":308},"v":1}
```

| Key | Meaning |
| --- | --- |
| `m` | System metrics object. |
| `cpu` | Total CPU utilization, `0` to `100` (percent). |
| `th` | macOS thermal pressure level: `0` nominal, `1` moderate, `2` heavy, `3` trapping, `4` sleeping. |
| `mp` | macOS memory pressure level: `0` normal, `1` warning, `2` critical. |
| `io` | Combined swap I/O rate (`swapins + swapouts`), in tenths of a MB/s (`142` = `14.2 MB/s`). |
| `u` | RAM used, in tenths of a GB (`308` = `30.8 GB`). |
| `tot` | Total physical RAM, in tenths of a GB (`360` = `36.0 GB`). |
| `pct` | RAM used percentage, `0` to `100`. |
| `sw` | Swap used, in tenths of a GB (`54` = `5.4 GB`). |
| `cp` | Compressed memory as a percentage of total RAM, `0` to `100`. |
| `c`, `h` | Optional, as in a reading. |

The display keeps a 2-minute (120-sample) rolling history of `cpu` and `io`
for its sparklines. A display with older firmware ignores the message.

### The time

The display has no clock of its own worth trusting, so the Mac sends its
local time with every message. The display counts on from the last time it
was sent, and shows nothing in the header until the first one arrives. A
display with older firmware ignores `c` and `h`.

## What the display shows about the link

Each screen's status line is at the bottom: grey when all is well, amber
when something's wrong. The link is shared; a failed refresh or a missing
reading is that source's own. The summary screen shows the link's state, or
else the first problem among its sources with the source's name before it,
or else the older reading's "Updated" line.

| State | Status line |
| --- | --- |
| Not paired | `Waiting for Mac  •  hold + to pair` |
| Paired, not connected since start-up | `Waiting for Mac` |
| Connected, reading received | `Updated 2m ago` |
| Connected, last refresh failed | the `e` message |
| Connection lost | `Mac disconnected` (the last reading stays, its countdowns running) |
| No reading for over 5 minutes (Antigravity) or 10 minutes (Claude Code) while connected | `No reading for 6m` |

With no messages for 2 minutes, after the last one or since start-up —
whether or not Bluetooth is connected — the panel turns off until a message
arrives; a button lights it for 30 seconds.
