// The meter's screens. First a summary: the 5-hour limit of the first two
// sources, a card each with the source's logo. Then a screen per source
// (sources.h), each for the first group the Mac sends for that source: a
// header with its logo and the time, a card each for the 5-hour and weekly
// limits, and a status line about the link to the Mac.
#pragma once

#include <stdint.h>

#include "reading.h"
#include "system.h"

// ui_show_screen's numbering: Summary (0), Mac System (1), then source i at 2 + i.
constexpr int kSummaryScreen = 0;
constexpr int kSystemScreen = 1;
constexpr int kFirstSourceScreen = 2;

// Builds every screen; none is shown until ui_show_screen.
void ui_begin();

// How many screens there are: the summary and one per source.
int ui_screen_count();

// Redraws source `source`'s cards, on its screen and the summary, from
// `reading` as it stands at `nowMs` (millis()): countdowns run on from when
// it arrived.
void ui_show(int source, const aimeter::Reading& reading, uint32_t nowMs);

// Redraws the Mac System screen (CPU, thermal, memory pressure, Swap I/O, and
// 2-minute sparklines). Pass nullptr for `metrics` when no reading has arrived.
void ui_show_system(const aimeter::SystemMetrics* metrics, const aimeter::SystemHistory& history);

// Dims the Summary screen's CPU & Memory bubbles and shows ?/Unknown when Mac
// system metrics are missing or stale (> 10 s), restoring full opacity when fresh.
void ui_set_summary_system_stale(bool stale);

// The header's time on every screen, e.g. "3:00 PM"; "" until the Mac has
// sent the time.
void ui_set_clock(const char* text);

// A source screen's status line, e.g. "Updated 3m ago" or "Mac
// disconnected"; a problem is drawn in amber.
void ui_set_status(int source, const char* text, bool problem);

// The summary's status line, the same way.
void ui_set_summary_status(const char* text, bool problem);

// The Mac System screen's status line, the same way.
void ui_set_system_status(const char* text, bool problem);

// A note over whatever screen is shown, e.g. "Brightness 2 of 4", for a
// moment.
void ui_flash(const char* text);

// Shows screen `screen` (kSummaryScreen, or a source's index + 1): at once
// when `direction` is 0, else sliding in from the right (+1, the next
// screen) or the left (-1, the previous one).
void ui_show_screen(int screen, int direction);
