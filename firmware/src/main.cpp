// AgyMeter firmware: shows Antigravity quota on the Waveshare
// ESP32-C6-Touch-AMOLED-2.16. This first version shows demo data; the Mac
// app will send real readings over Bluetooth LE.

#include <Arduino.h>
#include <lvgl.h>
#include <string.h>

#include "display.h"
#include "reading.h"
#include "ui.h"

namespace {

agy::Reading reading;
uint32_t lastRedrawMs = 0;
// Countdowns move by the minute; 30 s keeps them within half a minute.
constexpr uint32_t kRedrawEveryMs = 30000;

// Matches a real reading from the Mac app, so the layout can be checked
// before Bluetooth works.
agy::Reading demoReading() {
  agy::Reading r;
  r.ok = true;
  r.demo = true;
  r.groupCount = 2;

  agy::Group& gemini = r.groups[0];
  strncpy(gemini.name, "Gemini", sizeof gemini.name - 1);
  gemini.fiveHour = {true, 0.91f, 3 * 60 + 12, 300};
  gemini.weekly = {true, 0.95f, 3 * 24 * 60 + 8 * 60, 7 * 24 * 60};

  agy::Group& thirdParty = r.groups[1];
  strncpy(thirdParty.name, "Claude/GPT", sizeof thirdParty.name - 1);
  thirdParty.fiveHour = {true, 1.0f, -1, 300};
  thirdParty.weekly = {true, 1.0f, -1, 7 * 24 * 60};

  r.receivedAtMs = millis();
  return r;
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
  display_set_brightness(180);
  Serial.printf("agymeter: display ok, free heap %u, largest block %u\n",
                ESP.getFreeHeap(), ESP.getMaxAllocHeap());

  ui_begin();
  reading = demoReading();
  ui_show(reading, millis());
  ui_set_status("Demo data  ·  waiting for the Mac");
  lastRedrawMs = millis();
  Serial.println("agymeter: showing demo reading");
}

void loop() {
  uint32_t now = millis();
  if (now - lastRedrawMs >= kRedrawEveryMs) {
    ui_show(reading, now);
    lastRedrawMs = now;
  }
  lv_timer_handler();
  delay(5);
}
