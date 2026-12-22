// AiMeter firmware: shows AI usage limits on the Waveshare
// ESP32-C6-Touch-AMOLED-2.16, a screen per source (sources.h). The Mac app
// sends readings over Bluetooth LE (docs/protocol.md). A summary screen of
// the 5-hour limits comes first (ui.h).

#include <Arduino.h>
#include <Preferences.h>
#include <lvgl.h>
#include <stdio.h>
#include <string.h>

#include "ble.h"
#include "brightness.h"
#include "buttons.h"
#include "display.h"
#include "idle.h"
#include "imu.h"
#include "orientation.h"
#include "protocol.h"
#include "reading.h"
#include "sources.h"
#include "system.h"
#include "ui.h"
#include "touch.h"

namespace {

// What the display knows of one source.
struct SourceState {
  aimeter::Reading reading;  // the last reading; !ok until one arrives, or after a failure
  char failure[64] = "";  // why the Mac's last refresh failed, or ""
  bool everHeard = false;  // a message has arrived since boot
  uint32_t lastMessageMs = 0;
  char status[64] = "";  // the status line last drawn
  bool problem = false;  // whether that line is a problem
  // Whether its screen is in the cycle: whether the Mac last said it's set
  // up there. Kept on the board so a restart doesn't hide it; false until
  // the Mac first says.
  bool present = false;
  bool known = false;  // the Mac has said, now or before a restart
};

constexpr int kMaxSources = 8;
SourceState sources[kMaxSources];
int sourceCount = 0;
int shownScreen = kSummaryScreen;  // as ui_show_screen numbers them
char summaryStatus[80] = "";
bool summaryStatusProblem = false;
bool summarySystemStale = true;
constexpr uint32_t kSummaryAiStaleMs = 5u * 60u * 1000u;

struct SystemState {
  aimeter::SystemMetrics metrics;
  aimeter::SystemHistory history;
  bool everHeard = false;
  uint32_t lastMessageMs = 0;
  char status[64] = "";
  bool problem = false;
};

SystemState systemState;
constexpr uint32_t kSystemStaleAfterMs = 10000;  // 1 Hz updates: stale after 10 s

bool everConnected = false;
aimeter::Clock clock;  // the time of day, as the Mac last sent it
char clockText[16] = "";

uint32_t lastRedrawMs = 0;
uint32_t lastTiltCheckMs = 0;
aimeter::OrientationTracker orientation;
aimeter::IdleTracker idle(0);  // the panel off a while after messages stop
uint32_t lastStatusMs = 0;
bool touchAvailable = false;
uint32_t lastTouchPollMs = 0;
uint32_t lastTouchFrameMs = 0;
bool touchDown = false;
bool touchWakeOnly = false;
int startX = 0;
int startY = 0;
int lastX = 0;
int lastY = 0;

// Countdowns move by the minute; 30 s keeps them within half a minute.
constexpr uint32_t kRedrawEveryMs = 30000;
constexpr uint32_t kStatusEveryMs = 1000;
// How often to read the accelerometer for the display's orientation.
constexpr uint32_t kTiltCheckEveryMs = 100;
constexpr uint32_t kTouchPollEveryMs = 20;
constexpr uint32_t kTouchReleaseTimeoutMs = 120;
constexpr int kSwipeDistance = 64;

// The screen shown, kept on the board like the brightness. ("screen" was
// the key before the summary came first and moved every number on by one.)
constexpr const char* kPrefsNamespace = "aimeter";
constexpr const char* kScreenKey = "view";

// The board's key for whether a source was last set up on the Mac:
// "on_claude", "on_codex", "on_antigravity" (Antigravity's `s` key is "").
// NVS keys are at most 15 characters.
void presentKey(int i, char* out, size_t n) {
  snprintf(out, n, "on_%s", kSources[i]->key[0] ? kSources[i]->key : "antigravity");
}

void loadPresence() {
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  for (int i = 0; i < sourceCount; i++) {
    char key[16];
    presentKey(i, key, sizeof key);
    sources[i].known = prefs.isKey(key);
    sources[i].present = prefs.getBool(key, false);
  }
  prefs.end();
}

// The sources with a summary card: those set up on the Mac, in order, up
// to three. Returns how many; their indexes go in `out`.
int summarySources(int* out) {
  int n = 0;
  for (int i = 0; i < sourceCount && n < 3; i++) {
    if (sources[i].present) out[n++] = i;
  }
  return n;
}

// Gives the summary its cards for the sources set up now, and fills them.
void applySummarySources(uint32_t now) {
  int list[3];
  int n = summarySources(list);
  // "No AI tools on the Mac" only once the Mac has said so for every source.
  bool allKnown = true;
  for (int i = 0; i < sourceCount; i++) allKnown &= sources[i].known;
  ui_set_summary_sources(list, n, allKnown);
  for (int k = 0; k < n; k++) ui_show(list[k], sources[list[k]].reading, now);
}

// Screens left out of the cycle: as aimeter::stepScreen takes them.
uint32_t hiddenScreens() {
  uint32_t mask = 0;
  for (int i = 0; i < sourceCount; i++) {
    if (!sources[i].present) mask |= 1u << (kFirstSourceScreen + i);
  }
  return mask;
}

int savedScreen() {
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  int screen = prefs.getInt(kScreenKey, kSummaryScreen);
  prefs.end();
  if (screen < 0 || screen >= ui_screen_count() || (hiddenScreens() & (1u << screen))) return kSummaryScreen;
  return screen;
}

const char* screenName(int screen) {
  if (screen == kSummaryScreen) return "Summary";
  if (screen == kSystemScreen) return "System";
  return kSources[screen - kFirstSourceScreen]->name;
}

void saveScreen(int screen) {
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  prefs.putInt(kScreenKey, screen);
  prefs.end();
}

void minutesText(uint32_t ms, const char* prefix, const char* suffix, char* out, size_t n) {
  char d[16];
  aimeter::formatDuration(ms / 60000, d, sizeof d);
  snprintf(out, n, "%s%s%s", prefix, d, suffix);
}

// The status line while no Mac is connected. A paired display doesn't
// mention +: holding it would clear a good pairing.
const char* noMacText() {
  if (!ble_paired()) return "Waiting for Mac  •  hold + to pair";
  return everConnected ? "Mac disconnected" : "Waiting for Mac";
}

// A source's status line: the state of the link to the Mac
// (docs/protocol.md), and whether it is a problem. The link is shared; a
// failure or a stale reading is the source's own.
void updateStatus(int i, uint32_t now) {
  SourceState& s = sources[i];
  char next[sizeof s.status];
  bool problem = true;

  if (!ble_connected()) {
    snprintf(next, sizeof next, "%s", noMacText());
  } else if (!s.everHeard) {
    snprintf(next, sizeof next, "Connected  •  waiting for a reading");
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

  if (strcmp(next, s.status) != 0 || problem != s.problem) {
    strcpy(s.status, next);
    s.problem = problem;
    ui_set_status(i, s.status, problem);
  }
}

// The summary's status line across BLE link, Mac system stats, and the AI
// sources with a summary card; blank when everything is healthy. Also dims
// Summary CPU & Memory bubbles (showing ?/Unknown) when Mac system stats are
// missing/stale.
void updateSummaryStatus(uint32_t now) {
  char next[sizeof summaryStatus] = "";
  bool problem = false;
  int list[3];
  int count = summarySources(list);
  bool connected = ble_connected();
  bool sysStale = !connected || !systemState.everHeard || (now - systemState.lastMessageMs > kSystemStaleAfterMs);

  if (sysStale != summarySystemStale) {
    summarySystemStale = sysStale;
    ui_set_summary_system_stale(sysStale);
  }

  bool anyAiHeard = false;
  int staleAiCount = 0;
  int firstStaleAi = -1;
  int firstErrorAi = -1;
  for (int k = 0; k < count; k++) {
    int i = list[k];
    if (sources[i].everHeard) anyAiHeard = true;
    if (sources[i].failure[0] && firstErrorAi < 0) firstErrorAi = i;
    bool aiStale = !sources[i].everHeard ||
                   (now - sources[i].lastMessageMs > kSummaryAiStaleMs) ||
                   (now - sources[i].lastMessageMs > kSources[i]->staleAfterMs);
    if (aiStale) {
      staleAiCount++;
      if (firstStaleAi < 0) firstStaleAi = i;
    }
  }
  bool allAiStale = count > 0 && staleAiCount == count;

  if (!connected) {
    snprintf(next, sizeof next, "%s", noMacText());
    problem = true;
  } else if (!anyAiHeard && !systemState.everHeard) {
    snprintf(next, sizeof next, "Syncing with Mac...");
    problem = true;
  } else if (allAiStale && sysStale) {
    snprintf(next, sizeof next, "No data from Mac");
    problem = true;
  } else if (sysStale) {
    snprintf(next, sizeof next, "Mac stats stale");
    problem = true;
  } else if (firstErrorAi >= 0) {
    snprintf(next, sizeof next, "%s  •  %s", kSources[firstErrorAi]->name, sources[firstErrorAi].failure);
    problem = true;
  } else if (staleAiCount > 0) {
    if (allAiStale) snprintf(next, sizeof next, "AI usage stale");
    else snprintf(next, sizeof next, "%s stale", kSources[firstStaleAi]->name);
    problem = true;
  }

  if (strcmp(next, summaryStatus) != 0 || problem != summaryStatusProblem) {
    strcpy(summaryStatus, next);
    summaryStatusProblem = problem;
    ui_set_summary_status(summaryStatus, problem);
  }
}

void updateSystemStatus(uint32_t now) {
  char next[sizeof systemState.status];
  bool problem = true;

  if (!ble_connected()) {
    snprintf(next, sizeof next, "%s", noMacText());
  } else if (!systemState.everHeard) {
    snprintf(next, sizeof next, "Connected  •  waiting for metrics");
  } else if (now - systemState.lastMessageMs > kSystemStaleAfterMs) {
    uint32_t ageMs = now - systemState.lastMessageMs;
    if (ageMs < 60000) snprintf(next, sizeof next, "No update for %us", unsigned(ageMs / 1000));
    else minutesText(ageMs, "No update for ", "", next, sizeof next);
  } else {
    problem = false;
    snprintf(next, sizeof next, "Updated just now");
  }

  if (strcmp(next, systemState.status) != 0 || problem != systemState.problem) {
    strcpy(systemState.status, next);
    systemState.problem = problem;
    ui_set_system_status(systemState.status, problem);
  }
}

void updateStatuses(uint32_t now) {
  everConnected |= ble_connected();
  for (int i = 0; i < sourceCount; i++) updateStatus(i, now);
  updateSummaryStatus(now);
  updateSystemStatus(now);
}

void setPresent(int i, bool present);  // below, with the screen stepping

void takeMessages(uint32_t now) {
  char message[aimeter::kMaxMessageBytes];
  size_t length = 0;
  while (ble_take_message(message, sizeof message, &length)) {
    aimeter::Reading next;
    char error[sizeof sources[0].failure];
    aimeter::Clock incoming;
    char key[aimeter::kMaxSourceBytes];
    int macBrightness = -1;
    aimeter::SystemMetrics incomingSys;
    aimeter::Message kind = aimeter::parseMessage(message, length, next, error, sizeof error, incoming, key, sizeof key,
                                          &macBrightness, &incomingSys);
    if (kind == aimeter::Message::Invalid) {
      Serial.printf("aimeter: ignored a message that isn't a v1 reading (%u bytes)\n", unsigned(length));
      continue;
    }
    idle.message(now);
    if (kind == aimeter::Message::Brightness) {
      brightness_set_mac(macBrightness);
      Serial.printf("aimeter: Mac screen brightness %d/1000\n", macBrightness);
      continue;
    }
    // Take the time from any valid message that carried one.
    if (incoming.secondsOfDay >= 0) {
      clock = incoming;
      clock.setAtMs = now;
    }
    if (kind == aimeter::Message::System) {
      systemState.metrics = incomingSys;
      systemState.everHeard = true;
      systemState.lastMessageMs = now;
      systemState.history.push(incomingSys);
      ui_show_system(&systemState.metrics, systemState.history);
      updateSystemStatus(now);
      updateSummaryStatus(now);
      continue;
    }
    int i = sourceIndexFor(key);
    if (i < 0 || i >= sourceCount) {
      Serial.printf("aimeter: ignored a message for unknown source \"%s\"\n", key);
      continue;
    }
    SourceState& s = sources[i];
    if (kind == aimeter::Message::Absent) {
      setPresent(i, false);
      continue;
    }
    setPresent(i, true);
    if (kind == aimeter::Message::Reading) {
      s.reading = next;
      s.reading.receivedAtMs = now;
      s.failure[0] = '\0';
      Serial.printf("aimeter: %s reading, %u groups\n", kSources[i]->name, s.reading.groupCount);
    } else {
      s.reading.ok = false;
      strncpy(s.failure, error, sizeof s.failure - 1);
      Serial.printf("aimeter: %s refresh failed: %s\n", kSources[i]->name, s.failure);
    }
    s.everHeard = true;
    s.lastMessageMs = now;
    ui_show(i, s.reading, now);
    updateStatus(i, now);
    updateSummaryStatus(now);
  }
}

// The header's time, counted on from the last one the Mac sent.
void updateClock(uint32_t now) {
  char next[sizeof clockText] = "";
  int32_t seconds = aimeter::clockSecondsAt(clock, now);
  if (seconds >= 0) aimeter::formatClock(seconds, clock.twelveHour, next, sizeof next);
  if (strcmp(next, clockText) != 0) {
    strcpy(clockText, next);
    ui_set_clock(clockText);
  }
}

// Unpaired, the display goes back to empty: the numbers, the graphs and the
// time were the old Mac's. Which sources have a card stays, until the next
// Mac says.
void clearData(uint32_t now) {
  for (int i = 0; i < sourceCount; i++) {
    SourceState& s = sources[i];
    s.reading = aimeter::Reading();
    s.failure[0] = '\0';
    s.everHeard = false;
    ui_show(i, s.reading, now);
  }
  systemState.everHeard = false;
  systemState.history.clear();
  ui_show_system(nullptr, systemState.history);
  everConnected = false;
  clock = aimeter::Clock();
  updateClock(now);
  updateStatuses(now);
}

void showScreen(int screen, int slide) {
  if (screen == shownScreen) return;
  shownScreen = screen;
  ui_show_screen(screen, slide);
  saveScreen(screen);
  Serial.printf("aimeter: showing %s\n", screenName(screen));
}

void stepScreen(int delta) {
  showScreen(aimeter::stepScreen(shownScreen, delta, ui_screen_count(), hiddenScreens()), delta);
}

// Puts a source hidden until heard in or out of the screen cycle, and
// remembers it. Off the screen being shown, the display steps back.
void setPresent(int i, bool present) {
  SourceState& s = sources[i];
  bool wasKnown = s.known;
  s.known = true;
  if (s.present == present && wasKnown) return;
  s.present = present;
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  char key[16];
  presentKey(i, key, sizeof key);
  prefs.putBool(key, present);
  prefs.end();
  Serial.printf("aimeter: %s screen %s\n", kSources[i]->name, present ? "shown" : "hidden: not set up on the Mac");
  applySummarySources(millis());
  if (!present && shownScreen == kFirstSourceScreen + i) stepScreen(-1);
}

void finishTouchGesture() {
  if (!touchDown) return;
  touchDown = false;
  if (touchWakeOnly) {
    touchWakeOnly = false;
    return;
  }
  int dx = lastX - startX;
  int dy = lastY - startY;
  switch (orientation.current()) {
    case aimeter::Orientation::Upright: break;
    case aimeter::Orientation::UpsideDown:
      dx = -dx;
      dy = -dy;
      break;
    case aimeter::Orientation::ClockwiseTurn: {
      const int screenDx = -dy;
      dy = dx;
      dx = screenDx;
      break;
    }
    case aimeter::Orientation::CounterclockwiseTurn: {
      const int screenDx = dy;
      dy = -dx;
      dx = screenDx;
      break;
    }
  }

  if (abs(dx) >= kSwipeDistance && abs(dx) * 4 > abs(dy) * 5) {
    stepScreen(dx < 0 ? +1 : -1);
  } else if (abs(dy) >= kSwipeDistance && abs(dy) * 4 > abs(dx) * 5) {
    if (dy < 0) showScreen(kSummaryScreen, kSlideUp);
    else showScreen(kSystemScreen, kSlideDown);
  }
}

void pollTouch(uint32_t now) {
  if (!touchAvailable || now - lastTouchPollMs < kTouchPollEveryMs) return;
  lastTouchPollMs = now;
  TouchPoint point{};
  if (touch_read(point)) {
    lastTouchFrameMs = now;
    if (point.down) {
      if (!touchDown) {
        touchWakeOnly = idle.press(now);
        touchDown = true;
        startX = lastX = point.x;
        startY = lastY = point.y;
      } else {
        lastX = point.x;
        lastY = point.y;
      }
    } else {
      finishTouchGesture();
    }
  } else if (touchDown && now - lastTouchFrameMs >= kTouchReleaseTimeoutMs) {
    // Some controller revisions omit the lift frame; finish after a short quiet period.
    finishTouchGesture();
  }
}
}  // namespace

void setup() {
  Serial.begin(115200);
  delay(300);
  Serial.println("aimeter: boot, firmware " AIMETER_VERSION);

  if (!display_begin()) {
    Serial.println("aimeter: display failed to start");
    return;
  }
  brightness_begin();
  buttons_begin();
  touchAvailable = touch_begin();
  if (!touchAvailable) Serial.println("aimeter: touchscreen navigation unavailable");
  if (!imu_begin()) Serial.println("aimeter: motion sensor not found; the display stays upright");
  Serial.printf("aimeter: display ok, free heap %u, largest block %u\n",
                ESP.getFreeHeap(), ESP.getMaxAllocHeap());

  sourceCount = kSourceCount < kMaxSources ? kSourceCount : kMaxSources;
  ui_begin();
  uint32_t now = millis();
  for (int i = 0; i < sourceCount; i++) ui_show(i, sources[i].reading, now);
  ui_show_system(nullptr, systemState.history);
  updateStatuses(now);
  loadPresence();
  applySummarySources(now);
  shownScreen = savedScreen();
  ui_show_screen(shownScreen, kSlideNone);
  ui_flash("AiMeter " AIMETER_VERSION, 3000);
  Serial.printf("aimeter: %d screens, showing %s, free heap %u\n", ui_screen_count(),
                screenName(shownScreen), ESP.getFreeHeap());

  idle = aimeter::IdleTracker(millis());
  ble_begin();
  Serial.printf("aimeter: free heap after Bluetooth %u\n", ESP.getFreeHeap());
}

bool lookingForMac = false;  // after holding +, until a code appears
uint32_t lookingSinceMs = 0;

// Shows the pairing code while there is one, with the panel on.
void updatePairing(uint32_t now) {
  static int32_t shownCode = -1;
  int32_t code = ble_pairing_code();
  if (code >= 0 || lookingForMac) idle.press(now);
  if (lookingForMac) {
    if (code >= 0 || ble_connected()) {
      lookingForMac = false;
      ui_flash("");
    } else if (now - lookingSinceMs > kAskForMs) {
      lookingForMac = false;
      ui_flash("No Mac found", 4000);
    }
  }
  if (code == shownCode) return;
  shownCode = code;
  ui_show_pairing_code(ble_name(), code);
}

// Turns the panel off or on as the idle rule says.
void applyIdle(bool on) {
  static bool wasOn = true;
  if (on == wasOn) return;
  wasOn = on;
  display_set_on(on);
  Serial.printf("aimeter: panel %s\n", on ? "on" : "off");
}

void loop() {
  uint32_t now = millis();
  ble_poll(now);
  // Once the old Mac is gone, so that none of its messages can follow; the
  // last ones are taken first.
  static bool cleared = false;
  bool noMac = !ble_paired() && !ble_connected();
  takeMessages(now);
  if (noMac && !cleared) clearData(now);
  cleared = noMac;
  pollTouch(now);
  updatePairing(now);

  Button pressed = buttons_poll(now);
  // A press while the panel is off only wakes it; a hold says on the screen
  // what it will do, so it carries on.
  if (pressed != Button::None && idle.press(now) && pressed != Button::PlusHolding) pressed = Button::None;
  applyIdle(idle.update(now));

  switch (pressed) {
    case Button::Power: {
      int setting = brightness_step();
      char text[40];
      if (setting == aimeter::kFollowMac) snprintf(text, sizeof text, "Brightness: follows Mac");
      else snprintf(text, sizeof text, "Brightness %d of %d", setting + 1, aimeter::kBrightnessLevels);
      ui_flash(text);
      Serial.printf("aimeter: %s\n", text);
      break;
    }
    case Button::Minus:
      stepScreen(-1);
      break;
    case Button::Plus:
      stepScreen(+1);
      break;
    case Button::PlusHolding:
      if (ble_pairing_code() < 0) ui_flash(ble_paired() ? "Keep holding to re-pair" : "Keep holding to pair", 10000);
      break;
    case Button::PlusHeld:
      if (ble_pairing_code() >= 0) break;
      if (ble_paired()) ble_forget();
      ble_ask_to_pair(now);
      lookingForMac = true;
      lookingSinceMs = now;
      ui_flash("Looking for a Mac", kAskForMs + 5000);  // updatePairing ends it
      updateStatuses(now);
      break;
    case Button::PlusLetGo:
      lookingForMac = false;
      ui_flash("");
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
      Serial.printf("aimeter: orientation %d (x %.2f, y %.2f)\n", int(orientation.current()), x, y);
    }
  }
  if (now - lastStatusMs >= kStatusEveryMs) {
    updateStatuses(now);
    updateClock(now);
    lastStatusMs = now;
  }
  brightness_tick(now);
  lv_timer_handler();
  delay(5);
}
