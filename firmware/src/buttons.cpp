#include "buttons.h"

#include <Arduino.h>

#include "board.h"
#include "press.h"

namespace {

struct Key {
  Button button;
  int pin;
  bool activeHigh;
  aimeter::PressTracker press;
};

// From the schematic's KEYS block.
Key keys[] = {
    {Button::Minus, PIN_BUTTON_MINUS, false, aimeter::PressTracker(false)},
    {Button::Power, PIN_BUTTON_POWER, true, aimeter::PressTracker(false)},
    {Button::Plus, PIN_BUTTON_PLUS, false, aimeter::PressTracker(true)},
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
    switch (k.press.update(down, now)) {
      case aimeter::PressEvent::None: break;
      case aimeter::PressEvent::Press: return k.button;
      // Only + can be held.
      case aimeter::PressEvent::Holding: return Button::PlusHolding;
      case aimeter::PressEvent::Held: return Button::PlusHeld;
      case aimeter::PressEvent::LetGo: return Button::PlusLetGo;
    }
  }
  return Button::None;
}

const char* button_name(Button b) {
  switch (b) {
    case Button::Minus: return "BOOT/-";
    case Button::Power: return "PWR";
    case Button::Plus:
    case Button::PlusHolding:
    case Button::PlusHeld:
    case Button::PlusLetGo: return "+/KEY";
    default: return "none";
  }
}
