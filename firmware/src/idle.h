// When the panel turns off: a while after the last message from the Mac, so
// a display with nothing new to show doesn't light the room or wear in its
// picture.
#pragma once

#include <stdint.h>

namespace aimeter {

// The panel turns off this long after the last message, or after start-up
// if none arrives — whether or not Bluetooth is connected.
constexpr uint32_t kOffAfterQuietMs = 2 * 60 * 1000;
// A button press while off lights the panel for this long.
constexpr uint32_t kWakeForMs = 30 * 1000;

class IdleTracker {
 public:
  // Start-up gives the Mac kOffAfterQuietMs to send a first message.
  explicit IdleTracker(uint32_t nowMs)
      : onUntilMs_(nowMs + kOffAfterQuietMs) {}

  // Whether the panel should be on now.
  bool update(uint32_t nowMs);

  // A valid message arrived from the Mac. Keeps the panel on (or wakes it)
  // for kOffAfterQuietMs from now.
  void message(uint32_t nowMs);

  // A button press. Keeps the panel on for at least kWakeForMs from now.
  // True when it was off: the press only woke it and should do nothing else.
  bool press(uint32_t nowMs);

  bool on() const { return on_; }

 private:
  void keepOnUntil(uint32_t untilMs);

  uint32_t onUntilMs_;
  bool on_ = true;
};

}  // namespace aimeter
