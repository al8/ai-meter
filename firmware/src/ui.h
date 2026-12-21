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

// The sources the summary has AI cards for, in order (indexes into
// kSources, at most 3): those set up on the Mac. The layout follows the count
// (docs/mockups/summary-screen.html). With none, `hint` shows a card saying
// the Mac has no AI tools (not before the board knows which it has). Call
// ui_show for them afterwards to fill the cards.
void ui_set_summary_sources(const int* sources, int count, bool hint);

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
// moment. "" takes it away.
void ui_flash(const char* text, uint32_t forMs = 1500);

// The code to type on the Mac, in a box over whatever screen is shown
// (docs/mockups/pairing.html), with the display's name; a negative code
// takes the box away.
void ui_show_pairing_code(const char* name, int32_t code);

// ui_show_screen's slides, named for the way the picture moves. Left and
// right keep the +1/-1 of a step to the next or previous screen.
constexpr int kSlideNone = 0;
constexpr int kSlideLeft = +1;   // the new screen comes in from the right
constexpr int kSlideRight = -1;  // ... from the left
constexpr int kSlideUp = +2;     // ... from the bottom
constexpr int kSlideDown = -2;   // ... from the top

// Shows screen `screen` (one of the k...Screen numbers above): at once for
// kSlideNone, else sliding as `slide` says.
void ui_show_screen(int screen, int slide);
