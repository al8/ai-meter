# AiMeter Desk Display UI Design

Living design reference for the **480×480 Waveshare ESP32-C6-Touch-AMOLED-2.16** display (`firmware/src/ui.cpp`, `firmware/src/main.cpp`). Interactive browser playgrounds live in `docs/mockups/`:
- `docs/mockups/summary-screen.html` — Summary screen (screen 0)
- `docs/mockups/system-screen.html` — Mac System screen (screen 1)

---

## Screen Order

| Index | Constant | Screen |
| :---: | :--- | :--- |
| `0` | `kSummaryScreen` | **Summary** — 2 AI 5-hour cards + CPU & Memory sparkline bubbles |
| `1` | `kSystemScreen` | **System** — Detailed Mac CPU, Thermal Pressure, Memory Pressure, RAM, Swap & Compressed |
| `2+` | `kFirstSourceScreen` | **AI Source screens** — One per configured source (`kSources[]`: Gemini, Claude, …) |

`-` and `+` buttons cycle through screens; the active screen index is persisted in NVS (`aimeter/view`).

---

## Visual System (480×480 AMOLED)

- **Canvas:** Pure black `#000000` (`kBg`), outer horizontal margin `24 px` (`kMargin`), full card width `432 px` (`kCardWidth`).
- **Surfaces:** Card `#161619` (`kCard`, radius `22 px`), track `#2C2C32` (`kTrack`), pill `#242429` (`kPill`).
- **Text hierarchy:** Primary `#FFFFFF` (`kText`), bright value `#E5E5EA` (used for emphasized secondary numbers like RAM `%` and Swap I/O `0 MB/s`), secondary `#8E8E93` (`kSecondary`).
- **Semantic tints:** Blue `#3B82F6` (`kBlue`), Green `#30D158` (`kGreen`), Amber `#FF9F0A` (`kAmber`), Red `#FF453A` (`kRed`).
- **Fonts:** Built-in LVGL Montserrat (`48`, `28`, `20`, `16`).

---

## Screen 0: Summary (`makeSummary`)

Top-to-bottom layout:
1. **Clock:** Centered 48 pt white time at `y = 18`.
2. **Two compact AI cards** (`432×92`, at `y = 80` and `y = 182`, `makeSummaryAiCard`):
   - Keeps the same visual grammar as full AI cards: 28 pt `%` left, real source logo (`kSources[i]->logo`, 48×44) scaled via `lv_img_set_zoom(img, 160)` top-right, full-width `12 px` glowing bar + `3×20 px` pace marker, and 16 pt reset line underneath.
   - **Conditional Weekly warning:** Only surfaced when `weekly.remaining < 0.25f` or `weekly.remaining < fiveHour.remaining`, prepended in amber as `#FF9F0A Week XX%#  •  <resets>`.
   - **Stale dimming:** When a source's reading is > 5 minutes old (`kSummaryAiStaleMs = 5 * 60 * 1000`), the AI card dims to `LV_OPA_40` (returns to `LV_OPA_COVER` when fresh or `--%`).
3. **Two side-by-side System bubbles** (`210×138`, at `y = 286`, `12 px` gap):
   - **Left — CPU (`x = 24`):** `"CPU"` title top-left, thermal pill top-right, 48 pt `%` left, full-bleed `210×96` bottom-aligned 2-minute (120-point) `lv_chart` sparkline backdrop (no `"2m"` label). Colored 2 px border when thermal is above Nominal.
   - **Right — Memory (`x = 246`):** `"MEMORY"` title top-left, bright `#E5E5EA` RAM `%` top-right, 28 pt pressure word (`Normal`/`Warning`/`Critical`), bottom-left Swap I/O (`0 MB/s` in `#E5E5EA`, `#FFFFFF` when active ≥ 1 MB/s), bottom-right conditional `Swap X.XG` shown **only** when `memPressure >= 1` (Warning/Critical), over a full-bleed `210×96` bottom-aligned 2-minute log-scaled Swap I/O sparkline backdrop. Colored 2 px border on Warning/Critical.
4. **Footer (`summary.status`):** Intentionally **blank when healthy** (no `"Updated ..."` footer — stale AI cards dim instead). Only renders in amber for real problems (`Waiting for the Mac`, `Mac disconnected`, or `<Source> • <error>`).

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
- **Flash safety:** Always verify `esptool flash-id` before flashing — AiMeter is the **16 MB ESP32-C6 (QFN40)** (base MAC `d4:05:92:b9:16:9c`), whereas the 8 MB board is `esp32-cpu-monitor`.

---

## Deferred Ideas (Future Iterations)

- **Cross-screen pressure alert:** Subtle indicator on AI screens when Mac Thermal or Memory Pressure reaches Warning/Critical.
- **Mac menu bar popover:** Optional compact CPU/Memory status row inside the macOS menu bar popover.
