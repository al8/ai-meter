# The limits file

AiMeter writes your current AI limits to a JSON file, so that other programs
on the same Mac, such as AiMeter's [Stream Deck
plugin](../README.md#set-up-a-stream-deck), can show them without asking
Antigravity, Anthropic or OpenAI themselves. The file also says which limit
the menu bar is showing, and the Mac's thermal and memory pressure.

```text
~/Library/Application Support/AiMeter/limits.json
```

It's always on and has no setting. The file is output only: AiMeter never
reads it, and any change you make to it is lost the next time the contents
change. It holds what's left of each
limit, never a sign-in or token.

## Reading it in short

1. Every few seconds, look at the file's modified time. If it's more than
   **2 minutes** old, or there's no file, show "AiMeter isn't running" and no
   numbers.
2. Otherwise read the whole file and check that `version` is `1`.
3. Find the source you want by `id`, and act on its [`status`](#status).
4. Find the limit you want in `groups`
   ([Picking one limit](#picking-one-limit)), and show its
   `remaining_percent`, `resets_at` and `pace` as they are.

To show the same as AiMeter's menu bar instead, see
[Matching the menu bar](#matching-the-menu-bar).

There's nothing else to work out. AiMeter handles resets and pace, and
rewrites the file when they change.

## Example

Made-up numbers. Antigravity and Claude Code are fine; Codex's latest refresh
failed, so its limits are from an earlier one. The menu bar shows Claude
Code's 5-hour limit, because it's used up. The Mac is slightly warm.

```json
{
  "version": 1,
  "menu_bar": {
    "text": "0%",
    "source": "claude",
    "group": "Plan",
    "window_minutes": 300
  },
  "mac": {
    "thermal_pressure": "moderate",
    "memory_pressure": "normal"
  },
  "sources": [
    {
      "id": "antigravity",
      "name": "Antigravity",
      "status": "ok",
      "error": null,
      "groups": [
        {
          "name": "Gemini",
          "models": ["Gemini 4 Neon", "Gemini 4 Carbon"],
          "limits": [
            {
              "label": "5-hour",
              "window_minutes": 300,
              "remaining_percent": 57.5,
              "resets_at": 1798173600,
              "pace": "on_pace"
            },
            {
              "label": "Weekly",
              "window_minutes": 10080,
              "remaining_percent": 29,
              "resets_at": 1798425600,
              "pace": "ahead"
            }
          ]
        },
        {
          "name": "Claude/GPT",
          "models": ["Claude Opus 5.5", "Claude Sonnet 5.5"],
          "limits": [
            {
              "label": "5-hour",
              "window_minutes": 300,
              "remaining_percent": 100,
              "resets_at": null,
              "pace": "not_started"
            },
            {
              "label": "Weekly",
              "window_minutes": 10080,
              "remaining_percent": 100,
              "resets_at": null,
              "pace": "not_started"
            }
          ]
        }
      ]
    },
    {
      "id": "claude",
      "name": "Claude Code",
      "status": "ok",
      "error": null,
      "groups": [
        {
          "name": "Plan",
          "models": [],
          "limits": [
            {
              "label": "5-hour",
              "window_minutes": 300,
              "remaining_percent": 0,
              "resets_at": 1798170000,
              "pace": "exhausted"
            },
            {
              "label": "Weekly",
              "window_minutes": 10080,
              "remaining_percent": 64,
              "resets_at": 1798425600,
              "pace": "on_pace"
            }
          ]
        }
      ]
    },
    {
      "id": "codex",
      "name": "Codex",
      "status": "error",
      "error": {
        "message": "Codex took too long to answer",
        "hint": "Run `codex login status` in a terminal to check that Codex works.",
        "last_good_at": 1798165200
      },
      "groups": [
        {
          "name": "Plan",
          "models": [],
          "limits": [
            {
              "label": "30-day",
              "window_minutes": 43200,
              "remaining_percent": 89,
              "resets_at": 1799894400,
              "pace": "on_pace"
            }
          ]
        }
      ]
    }
  ]
}
```

## Fields

Every field below is always present. One with no value is `null`, or `[]` for
a list. The file is UTF-8. Times are whole seconds since 1970 (UTC), so
multiply by 1000 for a JavaScript `Date`. Don't rely on the order of keys
or on the spacing.

### Top level

| Field | Type | Values |
| --- | --- | --- |
| `version` | integer | `1`. See [Later versions](#later-versions). |
| `menu_bar` | object | What AiMeter's menu bar shows. See [`menu_bar`](#menu_bar). |
| `mac` | object | The Mac's thermal and memory pressure. See [`mac`](#mac). |
| `sources` | list | Always all three sources, in the panel's order: Antigravity, Claude Code, Codex. One that's off or not set up is still listed. |

### `menu_bar`

The limit AiMeter picked for its menu bar number: roughly, the 5-hour limit
closest to being used up.
[The menu bar number](how-it-works.md#the-menu-bar-number) has the exact rules.
Ignore this object if you don't need to match the menu bar.

| Field | Type | Values |
| --- | --- | --- |
| `text` | string | Exactly what the menu bar shows: a whole percentage from `0%` to `100%`, or `…`, `?%` or `–`. |
| `source` | string or `null` | The chosen limit's source `id`. |
| `group` | string or `null` | The chosen limit's group `name`. |
| `window_minutes` | integer or `null` | The chosen limit's `window_minutes`. |

`source`, `group` and `window_minutes` are all set when `text` is a
percentage, and all `null` when it isn't:

| `text` | Means |
| --- | --- |
| `…` | A source is being read for the first time, and there's nothing else to show. |
| `?%` | A source is set up, but a refresh failed and there's no reading to show. |
| `–` | No source is set up and turned on. |

### `mac`

| Field | Value | Means | Menu bar shows |
| --- | --- | --- | --- |
| `thermal_pressure` | `nominal` | Not slowed by heat | Nothing |
| | `moderate` | Slowing down a little to keep cool | Amber thermometer |
| | `heavy` | Slowed a lot by heat | Red thermometer |
| | `trapping` | Hotter still | Red thermometer |
| | `sleeping` | The highest level | Red thermometer |
| `memory_pressure` | `normal` | Enough memory | Nothing |
| | `warning` | macOS is compressing memory and may start swapping | Amber memory chip |
| | `critical` | Very short of memory | Red memory chip |

Both are strings and never `null`. They're levels macOS reports for the whole
Mac, not a temperature or a percentage. If macOS doesn't give a level,
AiMeter reports `nominal` or `normal`, as its panel does.

### Each source

| Field | Type | Values |
| --- | --- | --- |
| `id` | string | `antigravity`, `claude` or `codex`. Doesn't change; use it to find a source. |
| `name` | string | `Antigravity`, `Claude Code` or `Codex`, for showing. |
| `status` | string | `ok`, `loading`, `error`, `off` or `not_set_up`. See [Status](#status). |
| `error` | object or `null` | What went wrong. An object when `status` is `error` or `not_set_up`, otherwise `null`. |
| `groups` | list | The limits, by group. Can hold groups when `status` is `ok` or `error`; always `[]` for the others. |

### `error`

| Field | Type | Values |
| --- | --- | --- |
| `message` | string | What went wrong, in English. |
| `hint` | string or `null` | What to do about it, in English. `null` when there's nothing to add. |
| `last_good_at` | integer or `null` | When the limits in `groups` were read. `null` if this source hasn't been read since AiMeter started, and then `groups` is `[]`. |

`message` and `hint` are for people to read. Some come straight from `agy` or
`codex`, so they can be long, have several lines, and change with any update.
Shorten them to fit, and decide what to do from `status`, never from the
wording.

### Each group

Models in a group share its limits.

| Field | Type | Values |
| --- | --- | --- |
| `name` | string | For Antigravity, the name `agy` gives, shortened as in the panel: at present `Gemini` and `Claude/GPT`. For Claude Code and Codex, always `Plan`, their only group. Unique within its source. |
| `models` | list of strings | The names of the models in the group. Only Antigravity gives them, so it's `[]` for Claude Code and Codex. |
| `limits` | list | Shortest window first, with any of unknown length last. Could be `[]` if the source gave none. |

### Each limit

| Field | Type | Values |
| --- | --- | --- |
| `label` | string | The window's name, for showing. `5-hour` or `Weekly`; for other lengths `30-day`, `12-hour` or `90-minute` style; if the length is unknown, the source's own word for it, or `Limit`. |
| `window_minutes` | integer or `null` | The window's length: `300` for 5-hour, `10080` for weekly, `43200` for Codex's 30-day one on the Free plan. Any other positive number is possible. `null` if unknown. |
| `remaining_percent` | number | What's **left**, not what's used: `0` to `100`, rounded down to at most one decimal, such as `57.5` or `29`. |
| `resets_at` | integer or `null` | When the limit refills in full, rounded to the nearest minute. `null` if the window hasn't started or the source gave no time; `pace` says which. |
| `pace` | string | `not_started`, `on_pace`, `ahead`, `exhausted` or `unknown`. See [Pace](#pace). |

Which limits there are depends on the source and the plan:

| Source | Limits |
| --- | --- |
| Antigravity | 5-hour and weekly in each group |
| Claude Code | 5-hour and weekly |
| Codex, paid plans | 5-hour and weekly |
| Codex, Free plan | One 30-day limit |

## Status

| `status` | Means | `error` | `groups` | A key could show |
| --- | --- | --- | --- | --- |
| `ok` | The latest refresh worked. | `null` | Current limits | The number |
| `loading` | Turned on, but not read yet. Happens after turning on Claude Code. Usually seconds, a few minutes at most. | `null` | `[]` | `…` |
| `error` | The latest refresh failed. AiMeter keeps trying. | Object | The last good limits, or `[]` if there are none since AiMeter started | The number, dimmed or with a warning mark; `?` if `groups` is `[]` |
| `off` | The user hasn't turned this source on in AiMeter, or has turned it off. Only Claude Code can be off. | `null` | `[]` | "Off" |
| `not_set_up` | Something the source needs isn't on this Mac, and it hasn't been read since AiMeter started. | Object; its `hint` says what to install or sign in to | `[]` | "Not set up" |

What leads to `not_set_up` and `error`:

| Source | `not_set_up` | `error`, for example |
| --- | --- | --- |
| Antigravity | `agy` isn't installed | Signed out, no answer in 30 seconds, an answer AiMeter can't read |
| Claude Code | Claude Code has never signed in on this Mac | Sign-in expired or refused, keychain access denied, no network, Anthropic asked AiMeter to wait |
| Codex | The Codex CLI isn't installed | Signed out, no answer in 30 seconds, an answer AiMeter can't read |

If a tool goes missing after it has been read, the status is `error`, not
`not_set_up`, and the last good limits stay.

During an `error`, AiMeter still applies resets and pace to the last good
limits, but it can't see new usage. The real number may be lower. Use
`last_good_at` to say how old it is, or to stop showing it after a time you
choose.

## Pace

Pace compares the share used with the share of the window that has passed.

| `pace` | Means | `remaining_percent` | `resets_at` |
| --- | --- | --- | --- |
| `not_started` | Nothing used since the last reset. The window starts with the next use. | `100` | `null`, except possibly when `window_minutes` is `null` |
| `on_pace` | Used no faster than time is passing, or at most 5 points faster. | Any | A time |
| `ahead` | Used more than 5 points faster than time is passing. At this rate it runs out before the reset. | Below 95 | A time |
| `exhausted` | Used up until the reset. | `0` | A time, or `null` if the source gave none |
| `unknown` | Partly used, but the source gave no reset time or window length. | Any | A time or `null` |

Two edge cases:

- `100` doesn't always mean `not_started`. A window that has started with
  almost nothing used is `on_pace`.
- `0` doesn't always mean `exhausted`. Under 0.1% left is rounded down to `0`.
  Check `pace` to know if it's used up.

To match the panel's colours, use the first row that fits:

| Colour | When |
| --- | --- |
| Red | `pace` is `exhausted`, or `remaining_percent` is under 20 |
| Amber | `pace` is `ahead`, or `remaining_percent` is under 50 |
| Blue | It's the first in its group's `limits`, so the shortest: usually 5-hour, or 30-day on Codex's Free plan |
| Green | Any other limit |

To match the panel's numbers, round `remaining_percent` down to a whole number.

## Matching the menu bar

Show `menu_bar.text` as it is. For the reset time or colour of that limit,
look it up in `sources` by `menu_bar`'s `source`, `group` and
`window_minutes`; it's always there when they aren't `null`. Do this each time
you read the file, because the chosen limit can change at any update.

The menu bar adds a thermometer when `thermal_pressure` isn't `nominal`, and a
memory chip when `memory_pressure` isn't `normal`, in the colours listed under
[`mac`](#mac).

## Picking one limit

Limits have no `id`. To remember which one a user picked, save three values
and look for all of them each time:

1. the source's `id`
2. the group's `name`
3. the limit's `window_minutes`

Don't save a position in a list. Limits come and go: changing Codex plans,
for example, replaces the 30-day limit with 5-hour and weekly ones. If the
saved limit isn't there while `status` is `ok`, say so and let the user pick
again. While `status` is anything else, keep the user's choice, because the
limit may come back.

## When the file changes

AiMeter compares the new contents with the last ones it wrote:

- **Different:** it writes a new file and swaps it in for the old one.
- **The same:** it leaves the contents alone and only sets the modified time
  to now.

It does this at these times:

| When | What can change |
| --- | --- |
| Every 30 seconds | A limit whose reset time has passed becomes `100`, `null` and `not_started`, even if its source is failing. `pace` and `menu_bar` are worked out again. |
| After every refresh, whether it worked or failed | Anything in that source, and `menu_bar` |
| When Claude Code is turned on or off | Its `status`, `error` and `groups`, and `menu_bar` |
| Within about a second of a pressure level changing | `mac` |

A refresh runs about every minute for Antigravity, 2 minutes for Codex and
3 minutes for Claude Code, and also when the Mac wakes or the panel is opened.
[When it refreshes](how-it-works.md#when-it-refreshes) has the details.

**At launch,** nothing is written until every source that's on has answered
or failed once. That's usually a few seconds, but can take over a minute, for
example while macOS asks about the keychain. Until then the file from last
time stays, with its old modified time. AiMeter doesn't keep readings when it
quits, so a source whose first refresh fails then has `[]` in `groups`.

**Around a reset,** the new numbers can come up to about a minute after
`resets_at`: up to 30 seconds from rounding, and up to 30 until the next
regular update. If a countdown reaches zero, show "<1m" or "now" until the
file changes. Don't set the limit to 100 yourself.

## What the modified time tells you

The modified time says **AiMeter is running**. It doesn't say that the numbers
are new: it moves every 30 seconds even when nothing changed or a source is
failing. For that, look at `status` and `last_good_at`.

A modified time over 2 minutes old means one of these:

- AiMeter has quit or crashed. It doesn't delete the file or mark it when it
  quits.
- The Mac was asleep. AiMeter updates the file soon after waking.
- AiMeter is starting (see above).
- AiMeter can't write the file, because the disk is full, for example. It
  logs the problem, leaves the modified time alone, and tries again at the
  next update.

The file can't tell these apart. In each case, don't show its numbers as
current: resets are no longer being applied.

If there's no file, AiMeter hasn't run on this Mac since this feature was
added, or hasn't finished its first refreshes.

## Reading it safely

- **Writes are atomic.** AiMeter writes a temporary file in the same folder and
  renames it over the old one, so you get the whole old file or the whole new
  one, never half of each. Open only `limits.json`, and ignore
  any other file there.
- **Open it again each time.** After a rename, a file you kept open is the old
  one. For the same reason a watch on the file itself can go quiet, so watch
  the folder, or check on a timer.
- **You need a timer in any case.** When AiMeter stops, nothing changes, so no
  watch will tell you.
- **If reading or parsing fails,** keep what you had and try again at the next
  check. If it keeps failing, show an error.

This reads it in Node.js, with nothing to install:

```js
import { readFile, stat } from "node:fs/promises";
import { homedir } from "node:os";
import { join } from "node:path";

const FILE = join(homedir(), "Library/Application Support/AiMeter/limits.json");
const STALE_MS = 2 * 60 * 1000;

// Returns { state, limit?, error? }. `state` is a source's status, or
// "not_running", "wrong_version" or "limit_not_found".
export async function readLimit({ source, group, windowMinutes }, file = FILE) {
  let info;
  try {
    info = await stat(file);
  } catch (e) {
    if (e.code === "ENOENT") return { state: "not_running" };
    throw e;
  }
  if (Date.now() - info.mtimeMs > STALE_MS) return { state: "not_running" };

  const data = JSON.parse(await readFile(file, "utf8"));
  if (data.version !== 1) return { state: "wrong_version" };

  const s = data.sources.find((x) => x.id === source);
  if (!s) return { state: "limit_not_found" };
  const limit = s.groups
    .find((g) => g.name === group)
    ?.limits.find((l) => l.window_minutes === windowMinutes);
  if (s.status === "ok" && !limit) return { state: "limit_not_found" };
  return { state: s.status, limit, error: s.error };
}

// Every 5 seconds, for Gemini's 5-hour limit:
// await readLimit({ source: "antigravity", group: "Gemini", windowMinutes: 300 })
```

## Later versions

`version` goes up only for a change that could break a program written from
this page: a field removed or renamed, a new meaning, or a new value for
`status`, `pace`, `thermal_pressure` or `memory_pressure`. If it isn't a version you know, don't guess: say that the
plugin needs an update.

These can happen without a new version, so allow for them:

- new fields, which you can ignore
- new sources, with an `id` not listed here
- new groups, models, labels and window lengths
