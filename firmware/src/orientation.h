// Which way up the display is, from the accelerometer.
//
// Measured on this board (by Clawdmeter's port to it,
// github.com/HermannBjorgvin/Clawdmeter, boards/waveshare_amoled_216_c6):
// standing upright the QMI8658 reads about +1 g on Y; upside down, -1 g on
// Y; on either side, ±1 g on X.
#pragma once

#include <stdint.h>

namespace aimeter {

enum class Orientation : uint8_t {
  Upright,          // +Y up: the start-up orientation
  UpsideDown,       // -Y up
  ClockwiseTurn,    // +X up: the picture is turned 90° clockwise
  CounterclockwiseTurn,  // -X up: turned 90° counterclockwise
};

// A side must read at least this much of gravity to count (about 30° of
// tilt), and beat the other axis by this factor; otherwise, near a diagonal
// or lying flat, the orientation stays as it is.
constexpr float kTiltThreshold = 0.5f;
constexpr float kAxisMargin = 1.25f;
// A new orientation must hold this long before the display turns.
constexpr uint32_t kSettleMs = 300;

// The orientation `x` and `y` (in g) point to, or `current` when they don't
// point clearly anywhere.
Orientation classifyOrientation(float x, float y, Orientation current);

class OrientationTracker {
 public:
  Orientation current() const { return current_; }

  // Feed a reading. True when the orientation changes, once the new one has
  // held for kSettleMs.
  bool update(float x, float y, uint32_t nowMs);

 private:
  Orientation current_ = Orientation::Upright;
  Orientation candidate_ = Orientation::Upright;
  uint32_t candidateSinceMs_ = 0;
};

}  // namespace aimeter
