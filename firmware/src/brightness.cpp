#include "brightness.h"

#include <Preferences.h>

#include "display.h"

namespace {

constexpr const char* kNamespace = "agymeter";
constexpr const char* kKey = "brightness";

int level = agy::kDefaultBrightnessLevel;

}  // namespace

void brightness_begin() {
  Preferences prefs;
  // Read-write: a read-only open fails (and logs) until something is saved.
  prefs.begin(kNamespace, /*readOnly=*/false);
  int saved = prefs.getInt(kKey, agy::kDefaultBrightnessLevel);
  prefs.end();
  level = (saved >= 0 && saved < agy::kBrightnessLevels) ? saved : agy::kDefaultBrightnessLevel;
  display_set_brightness(agy::kBrightness[level]);
}

int brightness_step() {
  level = agy::nextBrightnessLevel(level);
  display_set_brightness(agy::kBrightness[level]);
  Preferences prefs;
  prefs.begin(kNamespace, /*readOnly=*/false);
  prefs.putInt(kKey, level);
  prefs.end();
  return level;
}
