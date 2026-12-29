# AiMeter

See how much of your AI usage limits is left, in the macOS menu bar, on a
small desk display and on a Stream Deck. It covers Google Antigravity, Claude Code and OpenAI
Codex.

![The desk display in its case in front of a MacBook, showing three AI limits and the Mac's CPU and memory, with the AiMeter panel open on screen](docs/images/desk.jpg)

- **Menu bar:** what's left of the 5-hour limit closest to being used up,
  such as `41%`. Hover over it to see which one, and why.
- **Panel:** click the number for every limit, when it resets, and whether
  you're using it faster than time is passing. It also shows the Mac's CPU and
  memory pressure.
- **Desk display (optional):** a Waveshare ESP32-C6-Touch-AMOLED-2.16 that
  shows the same, over encrypted Bluetooth.
- **Stream Deck (optional):** a plugin with a key for each source, and a
  clock with your limits for Stream Deck Neo's infobar.
- **Limits file:** AiMeter also writes your limits to a JSON file, for the
  Stream Deck plugin or your own scripts. It includes the menu bar's number
  and the Mac's thermal and memory pressure. The format is in
  [docs/limits-file.md](docs/limits-file.md).

<img src="docs/images/panel.png" width="336" alt="The AiMeter panel: Antigravity, Claude Code and Codex limits with reset times, CPU and memory bubbles, and the display's connection">

What the desk display shows, as drawn in its mockups. Press + or −, or swipe,
to change screens; [docs/ui-design.md](docs/ui-design.md) describes every
screen, and the [interactive mockups](https://al8.github.io/ai-meter/mockups/)
let you try them.

<table>
<tr><td align="center"><img src="docs/images/display-summary-healthy.png" width="240" alt="Summary screen: three AI 5-hour limits in blue, and calm CPU and memory"><br>Summary, all healthy</td><td align="center"><img src="docs/images/display-summary-ahead-warm.png" width="240" alt="Summary screen: limits in amber and red, the weekly limit shown, CPU Moderate and memory Warning"><br>Summary, ahead of pace and warm</td></tr>
<tr><td align="center"><img src="docs/images/display-system-calm.png" width="240" alt="Mac system screen: low CPU, nominal thermal state, normal memory pressure"><br>Mac system, calm</td><td align="center"><img src="docs/images/display-system-busy-swapping.png" width="240" alt="Mac system screen: 82% CPU, moderate thermal state, memory Warning with swapping"><br>Mac system, busy, warm and swapping</td></tr>
<tr><td align="center"><img src="docs/images/display-codex-paid.png" width="240" alt="Codex screen: 5-hour and weekly limits on pace"><br>Codex, paid plan on pace</td><td align="center"><img src="docs/images/display-codex-free.png" width="240" alt="Codex screen: one 30-day limit, ahead of pace"><br>Codex, Free plan’s 30-day limit</td></tr>
</table>

AiMeter is a personal project. It isn't affiliated with or endorsed by Google,
Anthropic, OpenAI, Waveshare, Elgato, SolidCraft or Bambu Lab. Their names and logos belong to them.

## What you need

- macOS 14 or later, and Swift 6 to build the app: install Xcode, or run
  `xcode-select --install`.
- At least one of these, signed in on the same Mac:

| Source | Needs | Check it with |
| --- | --- | --- |
| Antigravity | Its `agy` command, at `~/.gemini/bin/agy` | `agy usage` |
| Claude Code | A Claude plan. **Off until you turn it on**; read [Privacy](#privacy) first | `claude`, then `/usage` |
| Codex | The Codex CLI, signed in with ChatGPT | `codex login status` |

A source you don't have just says what to install.

## Install the Mac app

There's no ready-made download; you build it yourself. A download would
need Apple's notarization, which needs a paid Apple Developer account. macOS
blocks apps from the internet that aren't notarized, and getting past that
means telling people to override a security warning. An app you build on your
own Mac isn't blocked, and you can read the code before you run it, including
the part that reads Claude Code's sign-in. Building takes a minute or two:

```sh
git clone https://github.com/al8/ai-meter.git
cd ai-meter/mac
./scripts/build-app.sh --install
```

That builds AiMeter, puts it in `~/Applications` and opens it. Look for a
percentage in the menu bar. macOS asks to allow Bluetooth, which is only for
the desk display.

To update, run `git pull` and the last command again. macOS may ask about
Bluetooth again. To remove it, quit AiMeter and delete
`~/Applications/AiMeter.app` and `~/Library/Application Support/AiMeter`.

## Set up a desk display

Get a **Waveshare ESP32-C6-Touch-AMOLED-2.16**. The ESP32-S3 version looks the
same but won't work.

### Install the firmware

The board comes with a factory demo. You replace it with AiMeter's firmware
from a web page, over USB; there's nothing to download or build.

1. Plug the board into your computer with a USB data cable. Many cables only
   charge.
2. Open **[al8.github.io/ai-meter](https://al8.github.io/ai-meter/)** in Chrome
   or Edge. Safari and Firefox can't do this. **Set up a display…** in
   AiMeter's panel opens the same page.
3. Tick the box to confirm it's the right board, and click **Install AiMeter**.
   To keep the factory demo,
   [back it up first](docs/development.md#backing-up-and-restoring-the-factory-demo).
4. Pick "USB JTAG/serial debug unit" from the browser's list, and follow the
   prompts.
5. When the display restarts, [pair it with your Mac](#pairing-the-display).

If it doesn't work, the page lists the usual fixes. To build the firmware
yourself instead, see [docs/development.md](docs/development.md#firmware).

**To update the firmware,** do the same again. If it asks whether to erase the
device, leave that unticked to keep the pairing. Updating the Mac app doesn't
update the display.

### Use it

Once paired, the display needs only power. Press + and − or swipe to change
screens, and PWR to change the brightness.
[How it works](docs/how-it-works.md#the-desk-display) has the rest.

### A case to print

[case/ai-meter-case.3mf](case/ai-meter-case.3mf) is the green case in the
photo: a body and a cover. It was designed in
SolidCraft, driven by Google Antigravity through
SolidCraft's Assistant, which can use Antigravity as its agent. It was printed
on a Bambu Lab P2S with the file's default settings: 0.20 mm Standard, generic
PLA, 0.4 mm nozzle, textured PEI plate. Other printers need it re-sliced.

## Pairing the display

The display works with one Mac, which you pair it with once. After that the
Bluetooth link is encrypted, and the two find each other by themselves.

**The first time**

1. Turn the display on. It says "Waiting for Mac • hold + to pair".
2. Open AiMeter on the Mac, and allow Bluetooth if macOS asks. A box with a
   6-digit code appears on the display. If it doesn't, hold + on the display
   for 5 seconds.
3. Type the code into the dialog macOS shows. The AiMeter panel then says
   "Display: AiMeter 169C connected", with your display's own name.

**With several displays nearby,** AiMeter connects to the only one that isn't
paired yet. If there are more, either hold + for 5 seconds on the one you
want, or open the panel and click Connect beside its name. The name is also
in the box with the code. Displays paired with other Macs aren't listed.

**To move a display to another Mac, or start over**

1. To move it, quit AiMeter on the old Mac first. Otherwise that Mac, being
   nearby, may be the one that asks for the code.
2. Hold + on the display for 5 seconds. It forgets the old Mac, your numbers,
   the graphs and the time go from its screens, and it says "Looking for a
   Mac".
3. Type the code into the dialog on the Mac you want. If none appears, click
   **Pair again** in that Mac's panel.

If the old Mac was off or away, its panel keeps waiting for the display. To
use the display with that Mac again, click **Pair again** there.

The old Mac may still list the display in System Settings › Bluetooth. That
entry does nothing now, and you can remove it. When there are any, hovering over
the panel's "Display: … connected" line, marked ⓘ, says so.

**If it won't pair**

| The panel says | Do this |
| --- | --- |
| "… isn't paired" | The code was wrong, or the dialog was cancelled or timed out. Click **Pair again** for a new code. |
| "… no longer knows this Mac" | macOS has an old pairing that the display doesn't. Remove it in System Settings › Bluetooth, then click **Pair again**. |
| "… is paired to another Mac" | Clear that pairing first: hold + on the display for 5 seconds, and pair it here. |

**What pairing protects.** Someone nearby with a Bluetooth sniffer can't read
your numbers, and no other computer can send any to your display. They can
still see that an AiMeter is there and in use. Anyone who can touch the
display can read it, or clear its pairing. When you pair, check that the code
is on *your* display: if AiMeter ever says it's connected to a new display
without having asked for a code, it isn't a real one.

## Set up a Stream Deck

![Stream Deck keys: Claude Code with its 5-hour and weekly limits, Codex, Antigravity's Gemini group, a used-up limit in red, and a dimmed reading that is an hour old](docs/images/streamdeck-keys.png)

You need Stream Deck 7.6 or later, and [the Mac app](#install-the-mac-app)
installed and running, because the plugin gets its numbers from it. Download
the `.streamDeckPlugin` file from the latest
[release](https://github.com/al8/ai-meter/releases) and double-click it. Then
drag keys from **AiMeter** in Stream Deck's list of actions:

| Key | Shows |
| --- | --- |
| Claude Code, Codex | Every limit you have there, or one that you pick in the key's settings |
| Antigravity | The same for one model group. Add a key for each group you use |
| Menu Bar Limit | The limit AiMeter's menu bar is showing, and the Mac's thermal and memory pressure |

The bottom line says when limits reset. With two limits it swaps between them
every 4 seconds; with one, between the time left and the time it resets.

Press a key to open its app: Claude, ChatGPT (for Codex) or Antigravity. Menu
Bar Limit opens the app of the limit it's showing. If AiMeter isn't running, a
press opens that instead.

The colours are the panel's. A dimmed key shows the last good reading of a
source that AiMeter can't refresh, with its age, such as `1h old`. Menu Bar
Limit is dimmed too, but has no room for the age.

![Stream Deck Neo's infobar, four ways: Claude's 5-hour limit on black, the date with the thermometer in amber, Antigravity's 5-hour limit on white with the memory chip in amber, and a 24-hour clock with the chip in red](docs/images/streamdeck-neo-infobar.png)

On a Stream Deck Neo, drag **Clock and Limits** onto the infobar, the small
screen between the two touch buttons. It shows the time, with a thermometer on
the left for the Mac's thermal pressure and a memory chip on the right for its
memory pressure. They fill up and turn green, amber or red, and the touch button
on each side lights up to match.

The date takes turns every 2 seconds with your limits: the shortest one for each
AI, if it's shorter than a day and you've used some of it. For Antigravity
that's Gemini's. A dimmed limit is the last good reading. The settings have a
black or white background, and a 12-hour or 24-hour clock. The clock and date
work without AiMeter running.

To update the plugin, download the file from a newer release and double-click
it. Updating the Mac app doesn't update the plugin. To remove it, open Stream
Deck's preferences, go to **Plugins**, right-click AiMeter and choose
**Uninstall**.

## Privacy

AiMeter has no server, account or analytics. On your Mac it keeps its
settings and one file with your current limits and the Mac's thermal and
memory pressure.

- **Antigravity and Codex:** AiMeter runs their own commands and reads the
  answer. It never sees your sign-in.
- **Claude Code:** off until you turn it on. AiMeter then reads the sign-in
  Claude Code keeps in your keychain through macOS's `security` tool, and uses
  it to ask Anthropic for your limits. It doesn't store, log or change the
  sign-in, and sends it only to api.anthropic.com. Choosing **Always Allow**
  for `security` also lets other programs running under your user read that
  keychain item without prompting. **Anthropic doesn't document this, and
  [its terms](https://code.claude.com/docs/en/legal-and-compliance) restrict
  other apps from using plan sign-ins.** It could stop working, or affect your
  account.
- **Desk display:** it gets your limits, the time, and CPU and memory figures,
  never a sign-in.
- **Limits file:** `~/Library/Application Support/AiMeter/limits.json` holds
  what's left of each limit, reset times, model names, any error message, and
  the Mac's thermal and memory pressure, never a sign-in. Other programs
  running under your user can read it, which is what it's for. AiMeter doesn't
  send it anywhere.
- **Stream Deck:** the plugin only reads the limits file. It never goes online.

## Known limits

- The Claude Code usage address and the way AiMeter reads the screen's
  brightness aren't public interfaces, so an update could break either one.
- The display works with one Mac at a time, and only that Waveshare board is
  supported.
- The display's firmware can't be updated over Bluetooth, only
  [by USB](#install-the-firmware).

## Other docs

| Doc | What's in it |
| --- | --- |
| [docs/how-it-works.md](docs/how-it-works.md) | Where the numbers come from, when they refresh, and what each colour and marker means |
| [docs/limits-file.md](docs/limits-file.md) | The format of `limits.json`, the file other programs can read: every field, status and error |
| [docs/development.md](docs/development.md) | Building, testing, flashing from source, releasing, and adding a source |
| [docs/protocol.md](docs/protocol.md) | The Bluetooth messages between the Mac and the display, and pairing |
| [docs/ui-design.md](docs/ui-design.md) | The desk display's screens and design rules |
| [docs/mockups/](docs/mockups/) | Interactive mockups of the display, panel and menu bar ([open them in a browser](https://al8.github.io/ai-meter/mockups/)) |
| [CONTRIBUTING.md](CONTRIBUTING.md) | Reporting bugs and changing code |
| [SECURITY.md](SECURITY.md) | Reporting a security problem privately |
| [CLAUDE.md](CLAUDE.md) | Project rules and commands for Claude Code |

## Licence

[MIT](LICENSE). The panel driver in `firmware/lib/esp_lcd_sh8601/` is
Espressif's, under [Apache-2.0](firmware/lib/esp_lcd_sh8601/LICENSE). The
licence doesn't cover the companies' logos.

Inspired by [Clawdmeter](https://github.com/HermannBjorgvin/Clawdmeter); no
code is shared with it. How to read Claude Code's usage (the keychain item
and the endpoint) was learned from it.
