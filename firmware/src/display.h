// The AMOLED panel and LVGL's link to it.
#pragma once

#include <stdint.h>

#include "orientation.h"

// Starts the panel and LVGL. False when the panel doesn't answer.
bool display_begin();

// Panel brightness, 0..255. While the panel is off it applies when it
// turns back on.
void display_set_brightness(uint8_t level);

// Turns the panel off (brightness 0) or back on at its brightness. LVGL
// keeps drawing either way, so it comes back up to date.
void display_set_on(bool on);

// Turns the picture to suit how the board is held. The panel does the
// rotating, so it costs no RAM; the screen is blanked while it redraws.
void display_set_orientation(aimeter::Orientation orientation);
