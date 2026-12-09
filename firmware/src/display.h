// The AMOLED panel and LVGL's link to it.
#pragma once

#include <stdint.h>

// Starts the panel and LVGL. False when the panel doesn't answer.
bool display_begin();

// Panel brightness, 0..255.
void display_set_brightness(uint8_t level);
