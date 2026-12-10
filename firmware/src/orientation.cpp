#include "orientation.h"

#include <math.h>

namespace aimeter {

Orientation classifyOrientation(float x, float y, Orientation current) {
  float ax = fabsf(x), ay = fabsf(y);
  if (ay >= kTiltThreshold && ay > ax * kAxisMargin) {
    return y > 0 ? Orientation::Upright : Orientation::UpsideDown;
  }
  if (ax >= kTiltThreshold && ax > ay * kAxisMargin) {
    return x > 0 ? Orientation::ClockwiseTurn : Orientation::CounterclockwiseTurn;
  }
  return current;
}

bool OrientationTracker::update(float x, float y, uint32_t now) {
  Orientation seen = classifyOrientation(x, y, current_);
  if (seen == current_) {
    candidate_ = current_;
    return false;
  }
  if (seen != candidate_) {
    candidate_ = seen;
    candidateSinceMs_ = now;
    return false;
  }
  if (now - candidateSinceMs_ < kSettleMs) return false;
  current_ = seen;
  return true;
}

}  // namespace aimeter
