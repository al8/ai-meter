// The meter screen: the first group (Gemini) in detail, with its 5-hour and
// weekly bars, then one line for each other group, then a status line.
#pragma once

#include <stdint.h>

#include "reading.h"

void ui_begin();

// Redraws from `reading` as it stands at `nowMs` (millis()): countdowns run
// on from when it arrived.
void ui_show(const agy::Reading& reading, uint32_t nowMs);

// The bottom line, e.g. "Waiting for the Mac".
void ui_set_status(const char* text);
