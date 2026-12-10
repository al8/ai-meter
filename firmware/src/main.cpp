// AgyMeter firmware: shows Antigravity quota on the Waveshare
// ESP32-C6-Touch-AMOLED-2.16. The Mac app sends readings over Bluetooth LE
// (docs/protocol.md).

#include <Arduino.h>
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
#include "ui.h"

namespace {

agy::Reading reading;      // the last reading; !ok until one arrives, or after a failure
char failure[64] = "";     // why the Mac's last refresh failed, or ""
bool everConnected = false;
bool everHeard = false;    // a message has arrived since boot
uint32_t lastMessageMs = 0;
agy::Clock clock;          // the time of day, as the Mac last sent it
char clockText[16] = "";

uint32_t lastRedrawMs = 0;
uint32_t lastTiltCheckMs = 0;
agy::OrientationTracker orientation;
uint32_t lastStatusMs = 0;
char status[64] = "";

// Countdowns move by the minute; 30 s keeps them within half a minute.
constexpr uint32_t kRedrawEveryMs = 30000;
constexpr uint32_t kStatusEveryMs = 1000;
// How often to read the accelerometer for the display's orientation.
constexpr uint32_t kTiltCheckEveryMs = 100;
// The Mac sends about once a minute; past this the reading is stale.
constexpr uint32_t kStaleAfterMs = 5 * 60 * 1000;

void takeMessages(uint32_t now) {
  char message[agy::kMaxMessageBytes];
  size_t length = 0;
  if (!ble_take_message(message, sizeof message, &length)) return;

  agy::Reading next;
  char error[sizeof failure];
  agy::Clock incoming;
  agy::Message kind = agy::parseMessage(message, length, next, error, sizeof error, incoming);
  // Take the time only from a message that carried one.
  if (kind != agy::Message::Invalid && incoming.secondsOfDay >= 0) {
    clock = incoming;
    clock.setAtMs = now;
  }
  switch (kind) {
    case agy::Message::Reading:
      reading = next;
      reading.receivedAtMs = now;
      failure[0] = '\0';
      Serial.printf("agymeter: reading, %u groups\n", reading.groupCount);
      break;
    case agy::Message::Failure:
      reading.ok = false;
      strncpy(failure, error, sizeof failure - 1);
      Serial.printf("agymeter: the Mac's refresh failed: %s\n", failure);
      break;
    case agy::Message::Invalid:
      Serial.printf("agymeter: ignored a message that isn't a v1 reading (%u bytes)\n", unsigned(length));
      return;
  }
  everHeard = true;
  lastMessageMs = now;
  ui_show(reading, now);
  lastRedrawMs = now;
}

void minutesText(uint32_t ms, const char* prefix, const char* suffix, char* out, size_t n) {
  char d[16];
  agy::formatDuration(ms / 60000, d, sizeof d);
  snprintf(out, n, "%s%s%s", prefix, d, suffix);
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

// The footer: the state of the link to the Mac (docs/protocol.md), and
// whether it is a problem.
void updateStatus(uint32_t now) {
  char next[sizeof status];
  bool problem = true;
  bool connected = ble_connected();
  everConnected |= connected;

  if (!connected) {
    snprintf(next, sizeof next, everConnected ? "Mac disconnected" : "Waiting for the Mac");
  } else if (!everHeard) {
    snprintf(next, sizeof next, "Connected  ·  waiting for a reading");
  } else if (now - lastMessageMs > kStaleAfterMs) {
    minutesText(now - lastMessageMs, "No reading for ", "", next, sizeof next);
  } else if (failure[0]) {
    snprintf(next, sizeof next, "%s", failure);
  } else {
    problem = false;
    uint32_t age = now - lastMessageMs;
    if (age < 60000) snprintf(next, sizeof next, "Updated just now");
    else minutesText(age, "Updated ", " ago", next, sizeof next);
  }

  if (strcmp(next, status) != 0) {
    strcpy(status, next);
    ui_set_status(status, problem);
  }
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

  ui_begin();
  ui_show(reading, millis());
  updateStatus(millis());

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
    case Button::Plus:
      // Not used yet: put their behaviour here.
      Serial.printf("agymeter: %s pressed\n", button_name(pressed));
      break;
    case Button::None:
      break;
  }
  if (now - lastRedrawMs >= kRedrawEveryMs) {
    ui_show(reading, now);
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
    updateStatus(now);
    updateClock(now);
    lastStatusMs = now;
  }
  lv_timer_handler();
  delay(5);
}
