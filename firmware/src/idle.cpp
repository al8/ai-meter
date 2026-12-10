#include "idle.h"

namespace aimeter {

bool IdleTracker::update(bool connected, uint32_t nowMs) {
  if (connected) {
    lastConnectedMs_ = nowMs;
    on_ = true;
    return on_;
  }
  bool recent = nowMs - lastConnectedMs_ < kOffAfterDisconnectMs;
  // Signed, so it survives millis() wrapping.
  bool woken = woken_ && static_cast<int32_t>(wakeUntilMs_ - nowMs) > 0;
  on_ = recent || woken;
  return on_;
}

bool IdleTracker::press(uint32_t nowMs) {
  bool wasOff = !on_;
  wakeUntilMs_ = nowMs + kWakeForMs;
  woken_ = true;
  on_ = true;
  return wasOff;
}

}  // namespace aimeter
