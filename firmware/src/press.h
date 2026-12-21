// One button's presses, from its raw up/down reading: debounced, and for a
// button that can be held, telling a short press from a long hold.
#pragma once

#include <stdint.h>

namespace aimeter {

enum class PressEvent {
  None,
  Press,    // pressed; for a button that can be held, pressed and let go
  Holding,  // held for kHoldingMs: say what holding on will do
  Held,     // held for kHeldMs: do it
  LetGo,    // let go between the two: don't
};

// A press counts once the button has read "down" this long.
constexpr uint32_t kDebounceMs = 30;
constexpr uint32_t kHoldingMs = 1000;
constexpr uint32_t kHeldMs = 5000;

class PressTracker {
 public:
  // A button that can be held reports its press on release, so that a hold
  // isn't also a press.
  explicit PressTracker(bool canHold) : canHold_(canHold) {}

  PressEvent update(bool down, uint32_t nowMs) {
    if (down != down_) {
      down_ = down;
      if (down) {
        downSinceMs_ = nowMs;
        return PressEvent::None;
      }
      PressEvent last = reported_;
      reported_ = PressEvent::None;
      if (!canHold_ || nowMs - downSinceMs_ < kDebounceMs) return PressEvent::None;
      if (last == PressEvent::None) return PressEvent::Press;
      return last == PressEvent::Holding ? PressEvent::LetGo : PressEvent::None;
    }
    if (!down) return PressEvent::None;
    uint32_t held = nowMs - downSinceMs_;
    PressEvent reached = PressEvent::None;
    if (!canHold_) {
      if (held >= kDebounceMs) reached = PressEvent::Press;
    } else if (held >= kHoldingMs) {
      // Holding always comes before Held, even if loop() was away a while.
      reached = held >= kHeldMs && reported_ != PressEvent::None ? PressEvent::Held : PressEvent::Holding;
    }
    if (reached == reported_ || reported_ == PressEvent::Held) return PressEvent::None;
    reported_ = reached;
    return reached;
  }

 private:
  bool canHold_;
  bool down_ = false;
  uint32_t downSinceMs_ = 0;
  PressEvent reported_ = PressEvent::None;
};

}  // namespace aimeter
