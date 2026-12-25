# AiMeter Desk Display UI Design

Living design reference for the **480×480 Waveshare ESP32-C6-Touch-AMOLED-2.16** display (`firmware/src/ui.cpp`, `firmware/src/main.cpp`). Interactive browser playgrounds live in `docs/mockups/`; each release also publishes them at [al8.github.io/ai-meter/mockups](https://al8.github.io/ai-meter/mockups/), marked with the commit they're from:
- `docs/mockups/summary-screen.html` — Summary screen (screen 0)
- `docs/mockups/system-screen.html` — Mac System screen (screen 1)
- `docs/mockups/codex-screen.html` — Codex screen: paid (5-hour + Weekly) and Free (one 30-day card) states, white OpenAI Blossom, hidden when the Codex CLI is missing
- `docs/mockups/pairing.html` — pairing: the code box, holding +, and the Mac panel's display line
- `docs/mockups/first-run.html` — Claude Code usage off, the warning before turning it on, and setting up a display with the web installer
- `docs/mockups/version.html` — the firmware version: a 3-second note at start-up, and after the display's name in the Mac panel
- `docs/mockups/touchscreen.html` — swipe navigation playground; screen designs and values are illustrative, not accurate firmware reproductions
- `docs/mockups/menubar-popover.html` — macOS menu bar popover (Option C1, 4 consumption states, Antigravity, Claude Code & Codex cards, CPU & Memory bubbles)
- `docs/mockups/menubar-label.html` — macOS menu bar label: options A–F for adding thermal & memory pressure beside the %; **B chosen** (icons only when raised)

---

## Screen Order

| Index | Constant | Screen |
| :---: | :--- | :--- |
| `0` | `kSummaryScreen` | **Summary** — an AI 5-hour card per source set up on the Mac (0–3) + CPU & Memory sparkline bubbles |
| `1` | `kSystemScreen` | **System** — Detailed Mac CPU, Thermal Pressure, Memory Pressure, RAM, Swap & Compressed |
| `2+` | `kFirstSourceScreen` | **AI Source screens** — One per configured source (`kSources[]`: Antigravity, Claude Code, Codex). Each is hidden until the Mac first reports it, and while the Mac says it isn't set up there |

`-` and `+` buttons, as well as left/right swipes, cycle horizontally through
screens; swipe up always opens Summary; swipe down always opens Mac System.
Each change slides the way the finger moved: sideways for left/right (and
the buttons), vertically for up/down, over 220 ms.
The active screen index is persisted in NVS (`aimeter/view`).

---

## Visual System (480×480 AMOLED)

- **Canvas:** Pure black `#000000` (`kBg`), outer horizontal margin `24 px` (`kMargin`), full card width `432 px` (`kCardWidth`).
- **Surfaces:** Card `#161619` (`kCard`, radius `22 px`), track `#2C2C32` (`kTrack`), pill `#242429` (`kPill`).
- **Text hierarchy:** Primary `#FFFFFF` (`kText`), bright value `#E5E5EA` (used for emphasized secondary numbers like RAM `%` and Swap I/O `0 MB/s`), secondary `#8E8E93` (`kSecondary`).
- **Semantic tints:** Blue `#3B82F6` (`kBlue`), Green `#30D158` (`kGreen`), Amber `#FF9F0A` (`kAmber`), Red `#FF453A` (`kRed`).
- **Fonts:** Built-in LVGL Montserrat (`48`, `36`, `28`, `22`, `20`, `16`).

---

## Screen 0: Summary (`makeSummary`)

Top-to-bottom layout:
1. **Clock:** Centered 48 pt white time at `y = 18`.
2. **Compact AI cards** (`makeSummaryAiCard`, laid out by `layoutSummary`), one per source set up on the Mac, in `kSources` order (`ui_set_summary_sources` maps cards to sources and sets their logos): three → `432×80` cards at `y = 74`, `162` and `250` (`%` at `y = 10`, text at `18`, bar at `58`); two → `432×92` cards at `y = 80` and `182`; one → a `432×92` card at `y = 80`; none → a dim hint card there, "No AI tools on the Mac / Antigravity, Claude Code or Codex", shown only once the Mac has reported every source (or the board remembers it). Codex's card shows its 5-hour limit, or on the Free plan its 30-day limit, unlabelled (the days in the reset text tell them apart).
   - Clean 2-row layout: `36 pt %` left (`x = 24`), `22 pt` bright `#C7C7CC` reset / conditional `Week XX% •` text right beside it (`x = 126`, `244 px` wide), real source logo (`kSources[i]->logo`, 48×44, `zoom = 160`) top-right, over a slim full-width `8 px` glowing bar + `3×16 px` pace marker, hidden when used up (`y = 66`).
   - **Conditional Weekly warning:** Only surfaced when the weekly limit is ahead of pace or used up, prepended as `Week XX% • <dur>` in the weekly bar's colour (`barColor`: amber, or red when `< 20%` or used up).
   - **Stale dimming:** When a source's reading is > 5 minutes old (`kSummaryAiStaleMs = 5 * 60 * 1000`), the AI card dims to `LV_OPA_40` (returns to `LV_OPA_COVER` when fresh).
3. **Two side-by-side System bubbles** (`210×100` at `y = 340` with three AI cards, `210×138` at `y = 286` with two, `210×240` at `y = 184` with one or none; `12 px` gap; sparkline height is the bubble's minus 42):
   - **Left — CPU (`x = 24`):** laid out like Memory: `"CPU"` title top-left, bright `#E5E5EA` CPU `%` (16 pt) top-right, 28 pt thermal state word (`Nominal`/`Moderate`/`Heavy`…, tinted like the old pill's text), over a full-bleed bottom-aligned 2-minute (120-point) `lv_chart` sparkline backdrop (no `"2m"` label). Colored 2 px border when thermal is above Nominal.
   - **Right — Memory (`x = 246`):** `"MEMORY"` title top-left, bright `#E5E5EA` RAM `%` top-right, 28 pt pressure word (`Normal`/`Warning`/`Critical`), bottom-left Swap I/O (`0 MB/s` in `#E5E5EA`, `#FFFFFF` when active ≥ 1 MB/s), bottom-right conditional `Swap X.XG` shown **only** when `memPressure >= 1` (Warning/Critical), over a full-bleed `210×96` bottom-aligned 2-minute log-scaled Swap I/O sparkline backdrop. Colored 2 px border on Warning/Critical.
   - **Stale / missing Mac stats (`> 10 s` or disconnected):** Both CPU & Memory bubbles dim to `LV_OPA_40`, clear warning borders, and display `?%`, `Unknown` (thermal & pressure), and `? MB/s`.
4. **Footer (`summary.status`):** Intentionally **blank when healthy** (no `"Updated ..."` footer). Renders in amber in priority order: `Waiting for Mac  •  hold + to pair` (not paired) → `Waiting for Mac` → `Mac disconnected` → `Syncing with Mac...` → `No data from Mac` → `Mac stats stale` → `<Source>  •  <error>` → `AI usage stale` / `<Source> stale`.

---

## Pairing (`ui_show_pairing_code`, over any screen)

- **Code box:** `432×252`, centred, `kCard` with a 1 px border, on `lv_layer_top()` over a 70% black shade: "Pair with your Mac" (28 pt), the display's name (22 pt), the code as `482 913` (48 pt, 4 px letter spacing), "Type this code on the Mac" (20 pt grey). It keeps the panel on, and goes when pairing ends either way.
- **Holding +** (`ui_flash` notes): after 1 s "Keep holding to pair", or "Keep holding to re-pair" on a paired display, whose pairing is then cleared first; at 5 s "Looking for a Mac", which stays until the code appears or, after a minute, "No Mac found". Letting go in between cancels. A short press acts on release.
- **Unpairing empties every screen** (`clearData`): `--` for each limit, `Unknown` and `?` for CPU and Memory, no sparklines, no clock. The cards for the sources last seen stay, dimmed.
- **"hold + to pair"** shows only while unpaired: on a paired display the hold would clear a good pairing.

---

## Screen 1: System (`makeSystemScreen`)

Two stacked full-width cards (`432 px` wide) under the header (`"System"` + clock):
1. **CPU Card:**
   - Big CPU `%`, Thermal Pressure pill (`Nominal`, `Moderate`, `Heavy`, `Trapping`, `Sleeping` — all states above Nominal may throttle, so labels name the state without implying only Heavy throttles).
   - 2-minute (120-sample, 1 Hz) sparkline right-aligned so earliest and latest timestamps align vertically with the Memory sparkline below.
2. **Memory Card:**
   - Memory Pressure word (`Normal`, `Warning`, `Critical`) + 2-minute log-scaled Swap I/O (`swapins + swapouts` MB/s, bundled rather than split I/O) sparkline.
   - RAM line flips brightness so totals are dimmer (`kSecondary`) and percentage is brighter (`#E5E5EA`): `used/total GB  •  XX%`.
   - Swap I/O line uses brighter `#E5E5EA` even at `0 MB/s` (`#FFFFFF` when active).
   - Bottom row: `Swap X.X GB` (GB, not %) and `Compressed XX%` (% of total RAM, full word `"Compressed"`).
3. **Footer:** `"Updated just now"` when fresh (< 10 s), amber `"No update for ..."` or BLE link status on problem.

---

## LVGL & Hardware Constraints

- **Bullet glyph (`•` vs `·`):** `lv_font_montserrat_16` only compiles `0x20-0x7F, 0xB0, 0x2022`. Always use **`•` (`U+2022`)**, never `·` (`U+00B7`) which renders as a missing-glyph rectangle on the AMOLED.
- **Logos:** Real brand logos are compiled C bitmaps in `firmware/src/sources.h` (`kSources[i]->logo`, 48×44). Reuse and scale them with `lv_img_set_zoom` rather than drawing placeholder text/icons.
- **Flash safety:** Always verify `esptool flash-id` before flashing — it must say **ESP32-C6** with 16 MB of flash. Other Espressif boards show up under the same USB name.

---

## macOS Menu Bar Popover (Option C1 — `mac/Sources/AiMeter/Views/`)

Compact `340 px` wide popover (~55% shorter than the original ~700 px layout), previewed across 4 consumption states in `docs/mockups/menubar-popover.html`:
- **Two unified provider cards:** One **Antigravity** card (grouping **Gemini** and **Claude/GPT**) and one **Claude Code** card (dropping the redundant `"Plan"` sub-header).
- **Segmented Antigravity switcher with inactive-tab alerts:** Native segmented tabs (`.subheadline`, `Gemini 75%` | `Claude/GPT 100%`) expand one pool at a time; any tab whose 5-hour or Weekly bucket is amber or red shows a `7 px` colored alert dot + tinted `%` so low quotas stay visible even when that tab is inactive.
- **Side-by-side 5-hour & Weekly bars:** Two equal columns (`8 px` bar height + pace marker, hidden when used up, `.caption` labels & details, `.subheadline` `%`) inside each card, using exact `AiMeterCore` tint rules (red when exhausted or `< 20%`, amber when ahead of pace or `< 50%`, else blue for the source's shortest limit and green for the rest).
- **CPU & Memory bubbles (Option A, below the cards — `SystemBubbles.swift`):** Two equal `90 pt` bubbles mirroring the display's Summary screen. CPU: `CPU` title, thermal pill (plain text colour at Nominal, tinted above), `22 pt` bold `%`. Memory: `MEMORY` title, RAM `%`, `16 pt` pressure word (tinted on Warning/Critical), Swap I/O, and `Swap X.XG` only on Warning/Critical. Each has a 2-minute sparkline (CPU %, log-scaled Swap I/O) in its own `22 pt` band along the bottom, so it never crosses the text; history is right-aligned, so a short one fills only the right part. Border tints (60%) on thermal above Nominal / pressure above Normal. Same rules as the firmware (`SystemReading.swift` ↔ `firmware/src/system.cpp`). The `MEMORY` title, RAM % and pressure word share one short tooltip (`SystemTips.memory`): RAM in use %, GB of installed; App memory, Wired (OS), Compressed (GB and % of RAM), Free (installed − in use, GB and %); `Pressure: <level>` with a few words; then `Top user apps:` (`AppMemory`: physical footprint summed by responsible app, own-user processes only; read every 5 s off the main thread while the panel is open) as `Name — 15.3 GB` lines. Every value, word and sparkline has its own `.help()` tooltip (50 ms delay app-wide) saying what it is and what the current reading means. `SystemMonitor` samples once a second from launch and also feeds the display, so there's one sampler. Option B (a compact chip strip) stays in the mockup for reference.
- **Compact copy & instant hover details:** Short 2-column detail strings (`Ahead · 2h 54m`, `Used up · 1h 42m`, `Not started`, or `2h 55m`, tinted on amber/red) with full explanations on bar hover; truncated model lists moved to an instant (`0.12s` fade) `.onHover` `.regularMaterial` overlay pill on `(i)`; compact `Format.age` timestamps (`just now`, `16s ago`, `2m ago`).

- **Menu bar label (Option B — `Views/MenuBarLabel.swift`):** The % (unchanged logic), then a thermometer from Moderate thermal pressure (`thermometer.medium`, `thermometer.high` from Heavy) and a memory chip from Warning memory pressure (`memorychip`, `memorychip.fill` at Critical), tinted amber then red with `SystemReading`'s rules. Nothing extra while both are normal, so it stays the plain `Text` it was; when raised it's drawn as a non-template `NSImage` (the menu bar would draw a `Text`'s symbols in one colour) whose text colour resolves at draw time, so it follows the menu bar's appearance. `SystemMonitor.pressure` changes only when a level does, so the label isn't redrawn every second. Rules in `AiMeterCore/MenuBarPressure.swift`.

---

## Deferred Ideas (Future Iterations)

- **Cross-screen pressure alert:** Subtle indicator on AI screens when Mac Thermal or Memory Pressure reaches Warning/Critical.
