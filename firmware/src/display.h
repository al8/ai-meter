// The AMOLED panel and LVGL's link to it.
#pragma once

#include <stdint.h>

#include "orientation.h"

// Starts the panel and LVGL. False when the panel doesn't answer.
bool display_begin();

// Panel brightness, 0..255.
void display_set_brightness(uint8_t level);

// Turns the picture to suit how the board is held. The panel does the
// rotating, so it costs no RAM; the screen is blanked while it redraws.
void display_set_orientation(agy::Orientation orientation);
