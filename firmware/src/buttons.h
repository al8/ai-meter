// The board's three side buttons, read from loop(). Left to right they're
// labelled "BOOT/-", "PWR" and "+/KEY".
#pragma once

#include <stdint.h>

// + can be held too (press.h): PlusHolding after a second, then PlusHeld at
// five, or PlusLetGo if it's let go before that.
enum class Button { None, Minus, Power, Plus, PlusHolding, PlusHeld, PlusLetGo };

void buttons_begin();

// The button pressed since the last call, if any: one event per press, once
// it has been down for the debounce time (+: when it's let go). Call it every loop.
Button buttons_poll(uint32_t nowMs);

const char* button_name(Button b);
