#include "idle.h"

namespace aimeter {

bool IdleTracker::update(uint32_t nowMs) {
  // Signed, so it survives millis() wrapping.
  if (on_ && static_cast<int32_t>(onUntilMs_ - nowMs) <= 0) {
    on_ = false;
  }
  return on_;
}

void IdleTracker::keepOnUntil(uint32_t untilMs) {
  if (!on_ || static_cast<int32_t>(untilMs - onUntilMs_) > 0) {
    onUntilMs_ = untilMs;
  }
  on_ = true;
}

void IdleTracker::message(uint32_t nowMs) {
  update(nowMs);
  keepOnUntil(nowMs + kOffAfterQuietMs);
}

bool IdleTracker::press(uint32_t nowMs) {
  update(nowMs);
  bool wasOff = !on_;
  keepOnUntil(nowMs + kWakeForMs);
  return wasOff;
}

}  // namespace aimeter
