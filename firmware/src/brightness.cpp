#include "brightness.h"

#include <Arduino.h>
#include <Preferences.h>

#include "display.h"

namespace {

constexpr const char* kNamespace = "aimeter";
// "brightness" held a level 0..3 before following the Mac was added; a new
// key starts every board on the new default.
constexpr const char* kKey = "brightsetting";

int setting = aimeter::kDefaultBrightnessSetting;
int macThousandths = -1;  // -1 until the Mac sends it

uint8_t shown = 0;       // what the panel is at now
uint8_t fadeFrom = 0;
uint8_t target = 0;
uint32_t fadeStartMs = 0;
bool fading = false;

uint8_t targetFor() {
  if (setting != aimeter::kFollowMac) return aimeter::kBrightness[setting];
  if (macThousandths < 0) return aimeter::kBrightness[aimeter::kUnknownMacLevel];
  return aimeter::followMacBrightness(macThousandths);
}

// Fades from what's shown to the setting's brightness.
void retarget() {
  uint8_t next = targetFor();
  if (next == target && (fading || shown == next)) return;
  fadeFrom = shown;
  target = next;
  fadeStartMs = millis();
  fading = true;
}

}  // namespace

void brightness_begin() {
  Preferences prefs;
  // Read-write: a read-only open fails (and logs) until something is saved.
  prefs.begin(kNamespace, /*readOnly=*/false);
  int saved = prefs.getInt(kKey, aimeter::kDefaultBrightnessSetting);
  prefs.end();
  setting = (saved >= 0 && saved < aimeter::kBrightnessSettings) ? saved : aimeter::kDefaultBrightnessSetting;
  // At start-up, straight there.
  shown = target = targetFor();
  display_set_brightness(shown);
}

int brightness_step() {
  setting = aimeter::nextBrightnessSetting(setting);
  retarget();
  Preferences prefs;
  prefs.begin(kNamespace, /*readOnly=*/false);
  prefs.putInt(kKey, setting);
  prefs.end();
  return setting;
}

void brightness_set_mac(int thousandths) {
  macThousandths = thousandths < 0 ? 0 : (thousandths > 1000 ? 1000 : thousandths);
  if (setting == aimeter::kFollowMac) retarget();
}

void brightness_tick(uint32_t nowMs) {
  if (!fading) return;
  uint32_t elapsed = nowMs - fadeStartMs;
  uint8_t next = aimeter::fadeBrightness(fadeFrom, target, elapsed);
  if (next != shown) {
    shown = next;
    display_set_brightness(shown);
  }
  if (elapsed >= aimeter::kBrightnessFadeMs) fading = false;
}
