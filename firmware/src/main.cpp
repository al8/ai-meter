// AgyMeter firmware: shows AI usage limits on the Waveshare
// ESP32-C6-Touch-AMOLED-2.16, a screen per source (sources.h). The Mac app
// sends readings over Bluetooth LE (docs/protocol.md).

#include <Arduino.h>
#include <Preferences.h>
#include <lvgl.h>
#include <stdio.h>
#include <string.h>

#include "ble.h"
#include "brightness.h"
#include "buttons.h"
#include "display.h"
#include "imu.h"
#include "orientation.h"
#include "protocol.h"
#include "reading.h"
#include "sources.h"
#include "ui.h"

namespace {

// What the display knows of one source.
struct SourceState {
  agy::Reading reading;  // the last reading; !ok until one arrives, or after a failure
  char failure[64] = "";  // why the Mac's last refresh failed, or ""
  bool everHeard = false;  // a message has arrived since boot
  uint32_t lastMessageMs = 0;
  char status[64] = "";  // the status line last drawn
};

constexpr int kMaxSources = 8;
SourceState sources[kMaxSources];
int sourceCount = 0;
int shownScreen = 0;

bool everConnected = false;
agy::Clock clock;  // the time of day, as the Mac last sent it
char clockText[16] = "";

uint32_t lastRedrawMs = 0;
uint32_t lastTiltCheckMs = 0;
agy::OrientationTracker orientation;
uint32_t lastStatusMs = 0;

// Countdowns move by the minute; 30 s keeps them within half a minute.
constexpr uint32_t kRedrawEveryMs = 30000;
constexpr uint32_t kStatusEveryMs = 1000;
// How often to read the accelerometer for the display's orientation.
constexpr uint32_t kTiltCheckEveryMs = 100;

// The screen shown, kept on the board like the brightness.
constexpr const char* kPrefsNamespace = "agymeter";
constexpr const char* kScreenKey = "screen";

int savedScreen() {
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  int screen = prefs.getInt(kScreenKey, 0);
  prefs.end();
  return (screen >= 0 && screen < sourceCount) ? screen : 0;
}

void saveScreen(int screen) {
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  prefs.putInt(kScreenKey, screen);
  prefs.end();
}

void minutesText(uint32_t ms, const char* prefix, const char* suffix, char* out, size_t n) {
  char d[16];
  agy::formatDuration(ms / 60000, d, sizeof d);
  snprintf(out, n, "%s%s%s", prefix, d, suffix);
}

// A source's status line: the state of the link to the Mac
// (docs/protocol.md), and whether it is a problem. The link is shared; a
// failure or a stale reading is the source's own.
void updateStatus(int i, uint32_t now) {
  SourceState& s = sources[i];
  char next[sizeof s.status];
  bool problem = true;

  if (!ble_connected()) {
    snprintf(next, sizeof next, everConnected ? "Mac disconnected" : "Waiting for the Mac");
  } else if (!s.everHeard) {
    snprintf(next, sizeof next, "Connected  ·  waiting for a reading");
  } else if (now - s.lastMessageMs > kSources[i]->staleAfterMs) {
    minutesText(now - s.lastMessageMs, "No reading for ", "", next, sizeof next);
  } else if (s.failure[0]) {
    snprintf(next, sizeof next, "%s", s.failure);
  } else {
    problem = false;
    uint32_t age = now - s.lastMessageMs;
    if (age < 60000) snprintf(next, sizeof next, "Updated just now");
    else minutesText(age, "Updated ", " ago", next, sizeof next);
  }

  if (strcmp(next, s.status) != 0) {
    strcpy(s.status, next);
    ui_set_status(i, s.status, problem);
  }
}

void updateStatuses(uint32_t now) {
  everConnected |= ble_connected();
  for (int i = 0; i < sourceCount; i++) updateStatus(i, now);
}

void takeMessages(uint32_t now) {
  char message[agy::kMaxMessageBytes];
  size_t length = 0;
  while (ble_take_message(message, sizeof message, &length)) {
    agy::Reading next;
    char error[sizeof sources[0].failure];
    agy::Clock incoming;
    char key[agy::kMaxSourceBytes];
    agy::Message kind =
        agy::parseMessage(message, length, next, error, sizeof error, incoming, key, sizeof key);
    if (kind == agy::Message::Invalid) {
      Serial.printf("agymeter: ignored a message that isn't a v1 reading (%u bytes)\n", unsigned(length));
      continue;
    }
    // Take the time from any valid message that carried one.
    if (incoming.secondsOfDay >= 0) {
      clock = incoming;
      clock.setAtMs = now;
    }
    int i = sourceIndexFor(key);
    if (i < 0 || i >= sourceCount) {
      Serial.printf("agymeter: ignored a message for unknown source \"%s\"\n", key);
      continue;
    }
    SourceState& s = sources[i];
    if (kind == agy::Message::Reading) {
      s.reading = next;
      s.reading.receivedAtMs = now;
      s.failure[0] = '\0';
      Serial.printf("agymeter: %s reading, %u groups\n", kSources[i]->name, s.reading.groupCount);
    } else {
      s.reading.ok = false;
      strncpy(s.failure, error, sizeof s.failure - 1);
      Serial.printf("agymeter: %s refresh failed: %s\n", kSources[i]->name, s.failure);
    }
    s.everHeard = true;
    s.lastMessageMs = now;
    ui_show(i, s.reading, now);
    updateStatus(i, now);
  }
}

// The header's time, counted on from the last one the Mac sent.
void updateClock(uint32_t now) {
  char next[sizeof clockText] = "";
  int32_t seconds = agy::clockSecondsAt(clock, now);
  if (seconds >= 0) agy::formatClock(seconds, clock.twelveHour, next, sizeof next);
  if (strcmp(next, clockText) != 0) {
    strcpy(clockText, next);
    ui_set_clock(clockText);
  }
}

void stepScreen(int delta) {
  shownScreen = agy::stepScreen(shownScreen, delta, sourceCount);
  ui_show_screen(shownScreen, delta);
  saveScreen(shownScreen);
  Serial.printf("agymeter: showing %s\n", kSources[shownScreen]->name);
}

}  // namespace

void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("agymeter: boot");

  if (!display_begin()) {
    Serial.println("agymeter: display failed to start");
    return;
  }
  brightness_begin();
  buttons_begin();
  if (!imu_begin()) Serial.println("agymeter: motion sensor not found; the display stays upright");
  Serial.printf("agymeter: display ok, free heap %u, largest block %u\n",
                ESP.getFreeHeap(), ESP.getMaxAllocHeap());

  sourceCount = kSourceCount < kMaxSources ? kSourceCount : kMaxSources;
  ui_begin();
  uint32_t now = millis();
  for (int i = 0; i < sourceCount; i++) ui_show(i, sources[i].reading, now);
  updateStatuses(now);
  shownScreen = savedScreen();
  ui_show_screen(shownScreen, 0);
  Serial.printf("agymeter: %d screens, showing %s, free heap %u\n", sourceCount,
                kSources[shownScreen]->name, ESP.getFreeHeap());

  ble_begin();
  Serial.printf("agymeter: free heap after Bluetooth %u\n", ESP.getFreeHeap());
}

void loop() {
  uint32_t now = millis();
  takeMessages(now);

  switch (Button pressed = buttons_poll(now)) {
    case Button::Power: {
      int level = brightness_step();
      Serial.printf("agymeter: brightness level %d of %d\n", level + 1, agy::kBrightnessLevels);
      break;
    }
    case Button::Minus:
      stepScreen(-1);
      break;
    case Button::Plus:
      stepScreen(+1);
      break;
    case Button::None:
      break;
  }
  if (now - lastRedrawMs >= kRedrawEveryMs) {
    for (int i = 0; i < sourceCount; i++) ui_show(i, sources[i].reading, now);
    lastRedrawMs = now;
  }
  if (now - lastTiltCheckMs >= kTiltCheckEveryMs) {
    lastTiltCheckMs = now;
    float x, y, z;
    if (imu_read(x, y, z) && orientation.update(x, y, now)) {
      display_set_orientation(orientation.current());
      Serial.printf("agymeter: orientation %d (x %.2f, y %.2f)\n", int(orientation.current()), x, y);
    }
  }
  if (now - lastStatusMs >= kStatusEveryMs) {
    updateStatuses(now);
    updateClock(now);
    lastStatusMs = now;
  }
  lv_timer_handler();
  delay(5);
}
