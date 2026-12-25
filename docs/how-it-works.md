# How AiMeter works

Where each number comes from, when it refreshes, and what the menu bar, the
panel and the desk display do with it. To install it, see the
[README](../README.md); to change it, see [development.md](development.md).

## Where the numbers come from

Each source has its own provider in the Mac app
(`mac/Sources/AiMeterCore/Providers/`), all with the same interface, and
its own screen on the display. A source can be added later without changing
the rest; see [Adding a source](development.md#adding-a-source).

### Antigravity

AiMeter runs the Antigravity CLI's own quota command, `agy usage --json`,
and reads its answer. AiMeter only reads; it never changes anything in
Antigravity, and it never handles your Google sign-in: `agy` does that
itself. The answer lists model groups. Models in a group share their limits:

```text
Gemini Models          Gemini 4 Neon, Gemini 4 Carbon, …
  5-hour limit         95% left, resets 2026-12-09T23:42:34Z
  weekly limit         97% left, resets 2026-12-13T04:31:16Z
Claude and GPT models  Claude Opus 5.5, Claude Sonnet 5.5
  5-hour limit         100% left, no reset time
  weekly limit         100% left, no reset time
```

A limit with no reset time hasn't started its window: nothing has been used
since it last refilled.

AiMeter doesn't call Antigravity's internal language server. Its API needs a
token the app passes privately, so outside tools get turned away.

Without `agy` on the Mac, the section says "Install Antigravity to see its
usage." with a Retry button, and the display hides its Antigravity screen.

### Claude Code

Your Claude plan's own limits, the ones Claude Code's `/usage` shows: the
5-hour session and the weekly limit across models.

It's off until you click **Turn on…** in its section, which first says what
it does and what the risk is (see [Privacy](../README.md#privacy)). While
it's off, AiMeter doesn't touch the keychain or contact Anthropic, the menu
bar number leaves Claude Code out, and the display hides its screen. When it's
on:

1. AiMeter reads the sign-in Claude Code keeps in your login keychain, the
   item "Claude Code-credentials", by running Apple's
   `security find-generic-password`. The keychain permission you give
   belongs to `security`, so it lasts across rebuilds of AiMeter. Choosing
   **Always Allow** also lets any other program running as you read that
   keychain item through `security` without asking.
2. With that token it asks Anthropic's usage endpoint,
   `GET https://api.anthropic.com/api/oauth/usage`, which answers with the
   percentage used and the reset time of each limit.

AiMeter only reads the token. It never refreshes it (Claude Code does that
when you use it), and never stores it, logs it or sends it anywhere but
api.anthropic.com. If Claude Code hasn't been used for a while, its token
may have run out: the section and the display say "Claude Code sign-in
expired" until you use Claude Code again. If Claude Code has never been
signed in on this Mac (no keychain item), the section says "Sign in to
Claude Code (run `claude`) to see its usage." with a Retry button, and the
display hides its Claude Code screen.

Model-scoped weekly limits (such as Opus) and extra usage aren't shown. The
endpoint isn't a documented public API, so it may change. **Turn off**, in the
section's corner, stops it at once. The keychain permission you gave `security`
stays; to take it back, open the item in Keychain Access › Access Control.

### Codex

Your ChatGPT plan's Codex limits, as the Codex CLI reports them. AiMeter
runs the installed CLI's `codex app-server`, which talks JSON-RPC over its
standard input and output (it isn't a network server), sends `initialize`
and `account/rateLimits/read`, takes the answer and ends the process. Codex
makes the request to OpenAI with its own sign-in, so AiMeter never handles
a token, and only reads.

The answer gives each window's share used, length and reset time. Which
windows there are depends on the plan: paid plans have a 5-hour and a
weekly window; a Free plan has one 30-day window. Limits for other models
(such as Spark) aren't shown.

AiMeter uses only an installed CLI, not the copy inside the VS Code
extension. It looks for `codex` in this order: `$CODEX_PATH`,
`/opt/homebrew/bin/codex`, `/usr/local/bin/codex`, `~/.local/bin`,
`~/.npm-global/bin`, `~/.volta/bin`, `~/.bun/bin`, then the inherited
`PATH`. If there's none, the section says "Install the Codex CLI to see
Codex usage." with a Retry button; it looks again on every try, so it
picks up a new install at the next poll or Retry.

When `codex` is there but the read fails, the section shows why, with a
hint to run `codex login status` in a terminal:

| Shows | Means |
| --- | --- |
| Codex's own message (such as "Not signed in") | Codex answered with an error; the hint says to check it's signed in with ChatGPT |
| The last lines Codex printed, or "codex exited with status N" | `codex app-server` stopped without answering |
| "Codex took too long to answer" | No answer within 30 seconds; AiMeter stops the process |
| "Couldn't read Codex's answer: …" | An answer without the limits in it, or not the expected JSON |

If an earlier read worked, the section keeps those numbers instead, under
a "Couldn't refresh: …" banner, as for the other sources.

On the desk display, Codex has its own screen after Claude Code (see
[The desk display](#the-desk-display)). While the CLI is missing, the Mac
tells the display so, and the display hides that screen.

## When it refreshes

Each source refreshes on its own schedule:

| Trigger | Antigravity | Claude Code | Codex |
| --- | --- | --- | --- |
| Regular poll | 60 seconds after the previous poll finishes | 3 minutes after the previous poll finishes | 2 minutes after the previous poll finishes |
| Mac wakes from sleep | Straight away | Straight away, unless the last try was under 2 minutes ago | Straight away |
| You open the panel | Straight away, unless the last try was under 20 seconds ago | Likewise, and not within 2 minutes of the last try | Like Antigravity |
| Refresh button | Straight away | Straight away, unless the last try was under 2 minutes ago | Straight away (so does Retry) |

A run of `agy usage` takes about 3 seconds, so the regular poll brings a new
reading about every 63 seconds. At worst the numbers are about a minute
behind your usage; opening the panel catches them up. Claude's usage
endpoint is rate limited and shared with Claude Code itself, so it's asked
less often and never twice within 2 minutes. If it asks AiMeter to wait,
AiMeter waits as long as it says.

- **Refreshes never overlap.** A trigger that fires while a source's refresh
  is running is skipped for that source, not queued.
- **Failures aren't retried early.** A run still going after 30 seconds is
  stopped. A failed refresh shows `?%`, and the next try is the next poll
  or any other trigger.

To poll more or less often, change a provider's `pollInterval` (in
`mac/Sources/AiMeterCore/Providers/`) and rebuild. Each run is light, so 30
seconds would be fine.

AiMeter is a menu bar app, so it doesn't get your shell's `PATH`. It
looks for `agy` in this order: `$AGY_PATH`, `~/.gemini/bin/agy`,
`/opt/homebrew/bin/agy`, `/usr/local/bin/agy`, then the inherited `PATH`.

## The CPU and Memory bubbles

Under the cards, two bubbles show the Mac itself, as on the display's
summary screen: **CPU** (load, thermal pressure and a 2-minute graph) and
**Memory** (memory pressure, RAM in use, swap I/O, swap used on Warning or
Critical, and a 2-minute swap I/O graph). A bubble's border turns amber or
red when thermal or memory pressure rises. Hover over any value, word or
graph for what it is and what the current reading means. The app samples
once a second from launch, so the graphs are full when you open the panel.

The Memory bubble's title, RAM % and pressure word share one tooltip:
RAM in use, split into app memory, wired (kept by the OS) and compressed,
then free memory, the pressure in a few words, and the five apps using the
most memory, such as `LM Studio — 15.3 GB`. Each app's helper processes
count toward it, as in Activity Monitor (Chrome's helpers count as Chrome).
Only your own processes can be read without admin rights, so system
processes such as WindowServer aren't in the list. The list is read every
5 seconds while the panel is open, and not at all while it's closed.

The panel also has Refresh, Start at login and Quit, and a line saying
whether the desk display is connected.

## The menu bar number

The number is what's left of the 5-hour limit closest to being used up,
rounded down so it never reads more than you have. Only limits shorter
than a day take part, one per source: Gemini's (Antigravity's Claude/GPT
group isn't counted), Claude Code's and Codex's. Weekly limits are in the
panel only. Of those:

1. A limit that's used up wins, showing `0%`.
2. Else the one on course to run out before it resets, soonest first. Its
   rate is the share used so far divided by the time since its window
   started; at that rate it runs out after the share left divided by the
   rate.
3. Else, with nothing on course to run out, the one that resets soonest.
4. Else (no window has started) the first.

With no 5-hour limit anywhere (only Codex on the Free plan), its 30-day
limit takes part instead, by the same rules. A source that isn't set up is
left out; one whose last refresh failed still counts with its last
reading. Ties go to Antigravity, then Claude Code, then Codex.

Hovering over the number says which limit it is and why, such as "Claude
Code · 5-hour: 25% left. On course to run out at 3:00 PM, before it resets
at 5:20 PM.", with a line for any source that couldn't refresh.

| Shows | Means |
| --- | --- |
| `41%` | 41% of the chosen 5-hour limit is left. |
| `…` | The first reading hasn't arrived yet. |
| `?%` | Sources are set up, but none has a reading and a refresh failed. The panel says why. |
| `–` | None of Antigravity, Claude Code and Codex is set up on this Mac (or Claude Code is, but it's off). |

After the number, the Mac's own pressure shows only when it's raised, and
nothing shows while both are normal. It's checked every second, apart from
the usage refresh:

| Shows | Means |
| --- | --- |
| amber thermometer | Thermal pressure is Moderate: the Mac is slowing itself down a little to keep cool. |
| red, fuller thermometer | Thermal pressure is Heavy or worse. |
| amber memory chip | Memory pressure is Warning: macOS is compressing memory and may start swapping. |
| red, filled memory chip | Memory pressure is Critical. |

The panel's CPU and Memory bubbles say more.

Between refreshes, the display still updates every 30 seconds. It fetches
nothing; it re-checks the time:

- The panel's reset countdowns move on.
- A limit whose reset time has passed reads as full and not started, without
  waiting for the next reading.

## Pace

Each bar has a pace marker: a thin vertical line showing where the bar would
be if you'd used quota at an even rate since the window started. One hour
into a 5-hour window, 20% of the window has passed, so the line sits at 80%
left. The line moves left as time passes; the fill moves left as you use
quota.

- **Fill past the line:** you're using quota more slowly than time is
  passing, and on track to have some left when the window resets.
- **Fill short of the line:** you're using it faster than time is passing,
  and at this rate it runs out before the reset. More than 5 points short
  counts as ahead of pace: the bar turns amber and the line under it says
  "Ahead of pace".

For example, with 21 minutes of a 5-hour window left, about 93% of it has
passed, so the line sits at 7% left; a bar at 85% left is far past it.

Hovering over a bar shows the same in words, for that limit: what's left,
where the line is, and whether you're on track. The desk display draws the
same line on its bars.

The bar's colour:

| Colour | When |
| --- | --- |
| Blue (the source's shortest limit: usually 5-hour, or 30-day on Codex's Free plan) or green (its other limits, such as Weekly) | At least 50% left, and not ahead of pace |
| Amber | Under 50% left, or ahead of pace |
| Red | Under 20% left, or used up |

A limit that hasn't started, or is used up, has no marker.

## The limits file

AiMeter also keeps `~/Library/Application Support/AiMeter/limits.json`, so
that other programs on the Mac, such as a Stream Deck plugin, can show the same
numbers: every limit, the one the menu bar shows, and thermal and memory
pressure. It's always on. The app updates it after every refresh, every 30
seconds, and when a pressure level changes; if nothing changed, only its
modified time moves. [limits-file.md](limits-file.md) has the format.

## The desk display

The display has up to five screens—Summary, Mac System, Antigravity,
Claude Code, Codex. An AI source's screen, and its summary card, are there
only while the Mac has that source set up (`agy` installed, Claude Code
turned on and signed in, the Codex CLI installed): until the Mac first says so, and after
it says the source is gone, the buttons and swipes pass over the screen,
and a display showing it steps back to the previous one. The display
remembers which sources were there, so a restart keeps them.
Press + to cycle to the next screen and – to cycle to the previous one (both
wrap around). Touchscreen swipes: left goes to the next screen, right to the
previous; swipe up always opens Summary, swipe down always opens Mac System.
The screen slides the way the finger moved (buttons slide it sideways), and
the display remembers which one you left it on.

The **summary** shows just the 5-hour limits, a card each for Gemini
(Antigravity) and your Claude Code plan, and Codex while its CLI is
installed (its 30-day limit on the Free plan), with the
source's icon on its card. When a source's weekly limit is ahead of pace or
used up, its card also says how much of the week is left ("Week 41%"), in the
colour of the weekly bar on that source's screen. With Codex there, the cards and the CPU and
Memory cards below them are a little shorter, to fit. The CPU card shows
the thermal state as its big word and the CPU % at its top right, like the
Memory card. Its status line is the link's state, or the first
problem with the source's name ("Claude Code · No reading for 12m"), and
is blank when all is well.

Each **source screen** has three parts:

- a header with the source's icon and the time, which the Mac sends with
  each reading in its own 12- or 24-hour format
- two cards, 5-hour (blue) and Weekly (green), each with the percentage
  left, a glowing bar with the pace marker, and when the limit resets. The
  colours and rules are the same as the panel's. The
  Antigravity screen shows Gemini's limits; Claude/GPT stay in the panel.
  The Codex screen shows whichever limits your plan has: 5-hour and Weekly
  on paid plans, or one 30-day card (blue) on the Free plan, in the top
  card's place.
- a status line at the bottom: "Updated 2m ago" in grey, or the problem in
  amber, such as "Mac disconnected" or why that source's last refresh failed

The Mac app and the display talk over Bluetooth LE: the app writes each
reading as a small JSON object to the display's own service. The format,
and what the display shows about the link, are in
[protocol.md](protocol.md).

- The Mac sends a reading after every refresh, failed ones included, and
  each source's newest again as soon as it connects, so a display that was
  out of range catches up on every screen.
- The display counts the reset times down itself, so its countdowns stay
  right between readings.
- When it turns on, the display shows its firmware version for 3 seconds,
  such as "AiMeter 0.2.0". The panel shows it too, after the display's name:
  "Display: AiMeter 169C connected · 0.2.0". Firmware built from source
  between releases says how far past the last release it is, such as
  `0.2.0+3`. The line ends in ⓘ: hover over it for the full version,
  and any old pairings to remove.
- The Mac app finds the display by its service, pairs with it once (see
  [Pairing the display](../README.md#pairing-the-display)), and reconnects by itself when
  the link drops.
- The display has three side buttons, labelled "BOOT/-", "PWR" and "+/KEY".
  PWR, in the middle, steps through four brightness levels, up to 80% of
  the panel's maximum, then "follows Mac", then back to the dimmest. A note
  on the screen says which for a moment. It starts on "follows Mac", and
  remembers the setting you choose. Holding PWR for several seconds powers
  the board off. - and + switch screens (+ when you let go of it); holding +
  for 5 seconds pairs the display, forgetting any Mac it was paired with.
- Following the Mac, the display's brightness tracks the Mac's built-in
  screen, auto-brightness included, fading to each new level over half a
  second. The Mac's level is a slider position, and the light grows
  exponentially along it, so the display's does too: off with the Mac
  dimmed all the way, about 16% with the Mac at half, and 80% at full. macOS has no public way to read
  screen brightness, so the app reads it twice a second through the private
  DisplayServices framework; if a macOS update takes that away, the display
  stays at its middle level. External monitors don't report their
  brightness, so with the lid closed the display keeps the last level it
  was sent.
- The panel turns off 2 minutes after the last message from the Mac —
  whether Bluetooth disconnected (the Mac asleep, shut down, out of range, or
  the app quit) or stayed connected with nothing arriving — or 2 minutes
  after start-up if no message arrives. It comes back on as soon as a message
  arrives (a failed refresh counts, so errors still show). While it's off,
  a button press or touch press lights it for 30 seconds and only wakes it;
  it doesn't perform its normal action. Meanwhile the board keeps advertising
  and taking readings, so it's up to date when it lights.
- The picture turns to match how the display is held: upright, upside down
  or on either side. The motion sensor is read ten times a second, and the
  display turns once a clear tilt has held for 300 ms; lying flat, it keeps
  its last orientation. The panel itself does the rotating, so it costs no
  memory.
