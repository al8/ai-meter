// The meter screen, for the first group the Mac sends (Gemini): a header
// with the time, a card each for the 5-hour and weekly limits, and a
// footer that shows a problem with the link to the Mac, if there is one.
#pragma once

#include <stdint.h>

#include "reading.h"

void ui_begin();

// Redraws the cards from `reading` as it stands at `nowMs` (millis()):
// countdowns run on from when it arrived.
void ui_show(const agy::Reading& reading, uint32_t nowMs);

// The header's time, e.g. "3:00 PM"; "" until the Mac has sent the time.
void ui_set_clock(const char* text);

// The footer's link status, e.g. "Updated 3m ago" or "Mac disconnected";
// a problem is drawn in amber.
void ui_set_status(const char* text, bool problem);
