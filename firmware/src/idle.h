// When the panel turns off: a while after the Mac goes away, so a display
// with nothing new to show doesn't light the room or wear in its picture.
#pragma once

#include <stdint.h>

namespace aimeter {

// The panel turns off this long after the Mac disconnects, or after start-up
// if it never connects.
constexpr uint32_t kOffAfterDisconnectMs = 2 * 60 * 1000;
// A button press while off lights the panel for this long.
constexpr uint32_t kWakeForMs = 30 * 1000;

class IdleTracker {
 public:
  // Start-up counts as the moment the Mac went away.
  explicit IdleTracker(uint32_t nowMs) : lastConnectedMs_(nowMs) {}

  // Whether the panel should be on now. Always on while the Mac is connected.
  bool update(bool connected, uint32_t nowMs);

  // A button press. Keeps the panel on for kWakeForMs from now. True when it
  // was off: the press only woke it and should do nothing else.
  bool press(uint32_t nowMs);

  bool on() const { return on_; }

 private:
  uint32_t lastConnectedMs_;
  uint32_t wakeUntilMs_ = 0;
  bool woken_ = false;  // wakeUntilMs_ applies
  bool on_ = true;
};

}  // namespace aimeter
