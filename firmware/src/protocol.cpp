#include "protocol.h"

#include <ArduinoJson.h>
#include <string.h>

namespace aimeter {

namespace {

constexpr int kFiveHourMinutes = 300;
constexpr int kWeekMinutes = 7 * 24 * 60;

void copyText(const char* text, char* out, size_t size) {
  if (size == 0) return;
  strncpy(out, text ? text : "", size - 1);
  out[size - 1] = '\0';
}

int clampInt(int value, int lo, int hi) {
  return value < lo ? lo : (value > hi ? hi : value);
}

}  // namespace

Message parseMessage(const char* data, size_t length, Reading& reading, char* error,
                     size_t errorSize, Clock& clock, char* source, size_t sourceSize,
                     int* macBrightness, SystemMetrics* system) {
  if (length == 0 || length > kMaxMessageBytes) return Message::Invalid;

  JsonDocument doc;
  if (deserializeJson(doc, data, length)) return Message::Invalid;
  if (doc["v"] != 1) return Message::Invalid;

  copyText(doc["s"] | "", source, sourceSize);

  // The clock is taken from a valid message only.
  auto takeClock = [&] {
    int seconds = doc["c"] | -1;
    if (seconds >= 0 && seconds < 86400) {
      clock.secondsOfDay = seconds;
      clock.twelveHour = (doc["h"] | 24) == 12;
    }
  };

  if (doc["x"] == 1) {
    takeClock();
    return Message::Absent;
  }

  if (doc["e"].is<const char*>()) {
    copyText(doc["e"].as<const char*>(), error, errorSize);
    takeClock();
    return Message::Failure;
  }

  JsonObjectConst m = doc["m"].as<JsonObjectConst>();
  if (!m.isNull()) {
    if (!m["cpu"].is<int>()) return Message::Invalid;
    if (system) {
      SystemMetrics next;
      next.cpu = static_cast<uint8_t>(clampInt(m["cpu"] | 0, 0, 100));
      next.thermal = static_cast<uint8_t>(clampInt(m["th"] | 0, 0, 4));
      next.memPressure = static_cast<uint8_t>(clampInt(m["mp"] | 0, 0, 2));
      next.swapIoTenths = static_cast<uint16_t>(clampInt(m["io"] | 0, 0, 65535));
      next.memUsedTenths = static_cast<uint16_t>(clampInt(m["u"] | 0, 0, 65535));
      next.memTotalTenths = static_cast<uint16_t>(clampInt(m["tot"] | 0, 0, 65535));
      next.memPercent = static_cast<uint8_t>(clampInt(m["pct"] | 0, 0, 100));
      next.swapUsedTenths = static_cast<uint16_t>(clampInt(m["sw"] | 0, 0, 65535));
      next.compressedPercent = static_cast<uint8_t>(clampInt(m["cp"] | 0, 0, 100));
      *system = next;
    }
    takeClock();
    return Message::System;
  }

  JsonArrayConst groups = doc["g"].as<JsonArrayConst>();
  if (groups.isNull()) {
    // The Mac screen's brightness: {"l":562,"v":1}.
    if (!doc["l"].is<int>()) return Message::Invalid;
    int l = doc["l"].as<int>();
    if (macBrightness) *macBrightness = l < 0 ? 0 : (l > 1000 ? 1000 : l);
    return Message::Brightness;
  }

  Reading r;
  r.ok = true;
  for (JsonObjectConst g : groups) {
    if (r.groupCount == kMaxGroups) break;
    Group& group = r.groups[r.groupCount++];
    copyText(g["n"] | "", group.name, sizeof group.name);
    for (JsonObjectConst b : g["b"].as<JsonArrayConst>()) {
      int window = b["w"] | 0;
      Bucket bucket;
      bucket.present = true;
      bucket.windowMinutes = window;
      int thousandths = b["r"] | 0;
      if (thousandths < 0) thousandths = 0;
      if (thousandths > 1000) thousandths = 1000;
      bucket.remaining = thousandths / 1000.0f;
      int minutes = b["t"] | -1;
      bucket.resetMinutes = minutes < 0 ? -1 : minutes;
      // Limits are told apart by their window; of any other length, the
      // first is kept (Codex's Free plan has only a 30-day one).
      if (window == kFiveHourMinutes) group.fiveHour = bucket;
      else if (window == kWeekMinutes) group.weekly = bucket;
      else if (!group.other.present) group.other = bucket;
    }
  }
  reading = r;
  takeClock();
  return Message::Reading;
}

}  // namespace aimeter
