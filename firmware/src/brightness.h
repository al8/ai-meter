// The panel's brightness. PWR steps through five settings: four fixed
// levels, then following the Mac's built-in screen, which the Mac sends as
// it changes (docs/protocol.md). The chosen setting is saved on the board.
#pragma once

#include <math.h>
#include <stdint.h>

namespace aimeter {

constexpr int kBrightnessLevels = 4;
// Panel brightness for each level, out of 255. The brightest is 80% of the
// panel's maximum; the others are 48, 112 and 176 scaled by the same 0.8.
constexpr uint8_t kBrightness[kBrightnessLevels] = {38, 90, 141, 204};

// The settings: 0..3 are the levels, then following the Mac.
constexpr int kFollowMac = kBrightnessLevels;
constexpr int kBrightnessSettings = kBrightnessLevels + 1;
constexpr int kDefaultBrightnessSetting = kFollowMac;
// Following the Mac before it has said how bright its screen is: the third
// level, near the middle of the range.
constexpr int kUnknownMacLevel = 2;

// The next setting, wrapping from following the Mac back to the dimmest.
constexpr int nextBrightnessSetting(int setting) {
  return (setting + 1) % kBrightnessSettings;
}

// How steeply following the Mac rises: the Mac's level is a slider
// position, and the light it gives grows exponentially along it, so the
// panel's (linear) brightness does the same, from 0 at the bottom to
// kFollowMacCurve times its one-step level at the top.
constexpr float kFollowMacCurve = 16.0f;

// The panel brightness for the Mac's screen at `thousandths` (0..1000):
// off at 0, at least the faintest step above it, and the brightest level at
// the top.
inline uint8_t followMacBrightness(int thousandths) {
  int t = thousandths < 0 ? 0 : (thousandths > 1000 ? 1000 : thousandths);
  if (t == 0) return 0;
  float top = kBrightness[kBrightnessLevels - 1];
  float level = top * (powf(kFollowMacCurve, t / 1000.0f) - 1) / (kFollowMacCurve - 1);
  int rounded = static_cast<int>(level + 0.5f);
  return static_cast<uint8_t>(rounded < 1 ? 1 : rounded);
}

// Changes fade over this long.
constexpr uint32_t kBrightnessFadeMs = 500;

// Where a fade from `from` to `to` has got to after `elapsedMs`.
constexpr uint8_t fadeBrightness(uint8_t from, uint8_t to, uint32_t elapsedMs) {
  if (elapsedMs >= kBrightnessFadeMs) return to;
  return static_cast<uint8_t>(from + (int(to) - int(from)) * int(elapsedMs) / int(kBrightnessFadeMs));
}

}  // namespace aimeter

// Applies the saved setting, or the default.
void brightness_begin();

// Steps to the next setting, applies it and saves it. Returns the new
// setting: a level 0..3, or aimeter::kFollowMac.
int brightness_step();

// The Mac's screen brightness, 0..1000; used while following the Mac.
void brightness_set_mac(int thousandths);

// Moves any fade along; call it every loop.
void brightness_tick(uint32_t nowMs);
