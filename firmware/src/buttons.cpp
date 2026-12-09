#include "buttons.h"

#include <Arduino.h>

#include "board.h"

namespace {

// A press counts once the pin has read "down" this long.
constexpr uint32_t kDebounceMs = 30;

struct Key {
  Button button;
  int pin;
  bool activeHigh;
  bool down;
  bool reported;
  uint32_t changedMs;
};

// From the schematic's KEYS block.
Key keys[] = {
    {Button::Minus, PIN_BUTTON_MINUS, false, false, false, 0},
    {Button::Power, PIN_BUTTON_POWER, true, false, false, 0},
    {Button::Plus, PIN_BUTTON_PLUS, false, false, false, 0},
};

}  // namespace

void buttons_begin() {
  // Each has its own 10 kΩ pull-up on the board, so no internal pull is
  // needed; the pins are only ever read.
  for (Key& k : keys) pinMode(k.pin, INPUT);
}

Button buttons_poll(uint32_t now) {
  for (Key& k : keys) {
    bool down = (digitalRead(k.pin) == HIGH) == k.activeHigh;
    if (down != k.down) {
      k.down = down;
      k.changedMs = now;
      if (!down) k.reported = false;
    }
    if (k.down && !k.reported && now - k.changedMs >= kDebounceMs) {
      k.reported = true;
      return k.button;
    }
  }
  return Button::None;
}

const char* button_name(Button b) {
  switch (b) {
    case Button::Minus: return "BOOT/-";
    case Button::Power: return "PWR";
    case Button::Plus: return "+/KEY";
    default: return "none";
  }
}
