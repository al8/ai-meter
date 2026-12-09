// Four panel brightness levels, stepped through with a button. The chosen
// level is saved on the board and applies from the next start.
#pragma once

#include <stdint.h>

namespace agy {

constexpr int kBrightnessLevels = 4;
// Panel brightness for each level, out of 255. The brightest is 80% of the
// panel's maximum; the others are 48, 112 and 176 scaled by the same 0.8.
constexpr uint8_t kBrightness[kBrightnessLevels] = {38, 90, 141, 204};
// Until a level is chosen: the third, near the middle of the range.
constexpr int kDefaultBrightnessLevel = 2;

// The next level up, wrapping from the brightest to the dimmest.
constexpr int nextBrightnessLevel(int level) {
  return (level + 1) % kBrightnessLevels;
}

}  // namespace agy

// Applies the saved level, or the default.
void brightness_begin();

// Steps to the next level, applies it and saves it. Returns the new level.
int brightness_step();
