# AgyMeter Bluetooth protocol

How the Mac app sends quota readings to the display. The Mac app is the
Bluetooth LE central; the display is the peripheral. Version 1.

## Finding the display

The display advertises with the name `AgyMeter` and this service:

| | UUID |
| --- | --- |
| Service | `6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701` |
| Reading characteristic (write) | `6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701` |

The Mac app scans for the service UUID, not the name, connects to the first
display it finds, and remembers it. There's no pairing: a reading isn't
secret, and anyone close enough could only change what one display shows.

## Sending a reading

The Mac writes one complete JSON object to the reading characteristic per
write, with a response. A write is at most 240 bytes; the display ignores
anything longer, and anything that isn't a version 1 reading.

The Mac sends a reading:

- after each refresh of `agy usage`, about once a minute, whether it
  succeeded or not
- as soon as it connects, so a display that was out of range catches up

### A reading

The Mac sorts the keys; the display doesn't depend on their order.

```json
{"g":[{"b":[{"r":912,"t":192,"w":300},{"r":951,"t":4800,"w":10080}],"n":"Gemini"},{"b":[{"r":1000,"t":-1,"w":300},{"r":1000,"t":-1,"w":10080}],"n":"Claude/GPT"}],"v":1}
```

| Key | Meaning |
| --- | --- |
| `v` | Protocol version, `1`. |
| `g` | The model groups, in the order `agy usage` lists them, at most 4. The display shows the first in detail and a line for each of the next two. |
| `n` | Group name, as the Mac app shortens it (`Gemini`, `Claude/GPT`), at most 23 bytes of UTF-8. |
| `b` | The group's limits, at most 2. |
| `w` | The limit's window in minutes: `300` (5 hours) or `10080` (a week). The display tells the limits apart by this. |
| `r` | Share left, in thousandths: `0` to `1000`. |
| `t` | Whole minutes until the limit resets, as the Mac sends it; `-1` when the window hasn't started. |

The display counts `t` down from when the reading arrives, so its
countdowns stay right between readings. A limit whose countdown reaches 0
shows as full and not started until the next reading.

### A failed refresh

When `agy usage` fails, the Mac says so instead of resending old numbers:

```json
{"e":"agy usage timed out","v":1}
```

| Key | Meaning |
| --- | --- |
| `e` | Why the refresh failed, at most 60 bytes, for the display's status line. |

The display then shows `?%` and the message.

## What the display shows about the link

| State | Status line |
| --- | --- |
| No Mac connected yet | `Waiting for the Mac` |
| Connected, reading received | `Updated 2m ago` |
| Connected, last refresh failed | the `e` message |
| Connection lost | `Mac disconnected` (the last reading stays, its countdowns running) |
| No reading for over 5 minutes while connected | `No reading for 6m` |
