// The board's three side buttons, read from loop(). Left to right they're
// labelled "BOOT/-", "PWR" and "+/KEY".
#pragma once

#include <stdint.h>

enum class Button { None, Minus, Power, Plus };

void buttons_begin();

// The button pressed since the last call, if any: one event per press, once
// it has been down for the debounce time. Call it every loop.
Button buttons_poll(uint32_t nowMs);

const char* button_name(Button b);
