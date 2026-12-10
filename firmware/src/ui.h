// The meter screens, one per source (sources.h), each for the first group
// the Mac sends for that source: a header with its logo and the time, a
// card each for the 5-hour and weekly limits, and a status line about the
// link to the Mac.
#pragma once

#include <stdint.h>

#include "reading.h"

// Builds a screen for each source; none is shown until ui_show_screen.
void ui_begin();

// Redraws screen `screen`'s cards from `reading` as it stands at `nowMs`
// (millis()): countdowns run on from when it arrived.
void ui_show(int screen, const agy::Reading& reading, uint32_t nowMs);

// The header's time on every screen, e.g. "3:00 PM"; "" until the Mac has
// sent the time.
void ui_set_clock(const char* text);

// A screen's status line, e.g. "Updated 3m ago" or "Mac disconnected"; a
// problem is drawn in amber.
void ui_set_status(int screen, const char* text, bool problem);

// Shows screen `screen`: at once when `direction` is 0, else sliding in from
// the right (+1, the next screen) or the left (-1, the previous one).
void ui_show_screen(int screen, int direction);
