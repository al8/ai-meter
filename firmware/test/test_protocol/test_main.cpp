// Runs on this computer: pio test -e native
#include <string.h>
#include <unity.h>

#include <string>

#include "brightness.h"
#include "idle.h"
#include "orientation.h"
#include "press.h"
#include "protocol.h"
#include "reading.h"
#include "system.h"

using namespace aimeter;

namespace {

// The Mac app's encoder produces exactly this (mac/Tests/AiMeterCoreTests/
// DevicePayloadTests.swift, encodesTheProtocolExample): keep them in step.
const char* kExample =
    R"({"g":[{"b":[{"r":912,"t":192,"w":300},{"r":951,"t":4800,"w":10080}],"n":"Gemini"},)"
    R"({"b":[{"r":1000,"t":-1,"w":300},{"r":1000,"t":-1,"w":10080}],"n":"Claude/GPT"}],"v":1})";

Message parse(const std::string& json, Reading& r, char* error = nullptr, size_t errorSize = 0) {
  static char scratch[64];
  if (!error) {
    error = scratch;
    errorSize = sizeof scratch;
  }
  Clock clock;
  char source[kMaxSourceBytes];
  return parseMessage(json.data(), json.size(), r, error, errorSize, clock, source, sizeof source);
}

}  // namespace

void setUp() {}
void tearDown() {}

void test_parses_the_protocol_example() {
  Reading r;
  TEST_ASSERT_EQUAL(int(Message::Reading), int(parse(kExample, r)));
  TEST_ASSERT_TRUE(r.ok);
  TEST_ASSERT_EQUAL(2, r.groupCount);

  const Group& gemini = r.groups[0];
  TEST_ASSERT_EQUAL_STRING("Gemini", gemini.name);
  TEST_ASSERT_TRUE(gemini.fiveHour.present);
  TEST_ASSERT_FLOAT_WITHIN(0.0001f, 0.912f, gemini.fiveHour.remaining);
  TEST_ASSERT_EQUAL(192, gemini.fiveHour.resetMinutes);
  TEST_ASSERT_EQUAL(300, gemini.fiveHour.windowMinutes);
  TEST_ASSERT_FLOAT_WITHIN(0.0001f, 0.951f, gemini.weekly.remaining);
  TEST_ASSERT_EQUAL(4800, gemini.weekly.resetMinutes);

  const Group& third = r.groups[1];
  TEST_ASSERT_EQUAL_STRING("Claude/GPT", third.name);
  TEST_ASSERT_EQUAL(-1, third.fiveHour.resetMinutes);
  TEST_ASSERT_EQUAL(int(Pace::NotStarted), int(pace(third.fiveHour)));
}

void test_failure_message() {
  Reading r;
  char error[64];
  TEST_ASSERT_EQUAL(int(Message::Failure),
                    int(parse(R"({"e":"agy usage timed out","v":1})", r, error, sizeof error)));
  TEST_ASSERT_EQUAL_STRING("agy usage timed out", error);
}

void test_rejects_what_isnt_a_v1_message() {
  Reading r;
  TEST_ASSERT_EQUAL(int(Message::Invalid), int(parse("not json", r)));
  TEST_ASSERT_EQUAL(int(Message::Invalid), int(parse("", r)));
  TEST_ASSERT_EQUAL(int(Message::Invalid), int(parse(R"({"v":2,"g":[]})", r)));
  TEST_ASSERT_EQUAL(int(Message::Invalid), int(parse(R"({"v":1})", r)));
  std::string tooLong = R"({"v":1,"e":")" + std::string(300, 'x') + R"("})";
  TEST_ASSERT_EQUAL(int(Message::Invalid), int(parse(tooLong, r)));
}

void test_clamps_and_skips_unknown_windows() {
  Reading r;
  parse(R"({"v":1,"g":[{"n":"G","b":[{"w":300,"r":1500,"t":10},{"w":60,"r":5,"t":5}]}]})", r);
  TEST_ASSERT_FLOAT_WITHIN(0.0001f, 1.0f, r.groups[0].fiveHour.remaining);
  TEST_ASSERT_FALSE(r.groups[0].weekly.present);  // a 60-minute window isn't weekly...
  TEST_ASSERT_TRUE(r.groups[0].other.present);    // ...it's kept as the other limit
  TEST_ASSERT_EQUAL(60, r.groups[0].other.windowMinutes);
}

// The Codex examples in docs/protocol.md, as the Mac's DevicePayloadTests
// (encodesTheCodexProtocolExamples) encodes them: keep them in step.
void test_codex_protocol_examples() {
  Reading r;
  char error[64], source[kMaxSourceBytes];
  Clock clock;
  const std::string free =
      R"({"c":54000,"g":[{"b":[{"r":890,"t":41940,"w":43200}],"n":"Plan"}],"h":12,"s":"codex","v":1})";
  TEST_ASSERT_EQUAL(int(Message::Reading), int(parseMessage(free.data(), free.size(), r, error, sizeof error,
                                                               clock, source, sizeof source)));
  TEST_ASSERT_EQUAL_STRING("codex", source);
  const Group& plan = r.groups[0];
  TEST_ASSERT_FALSE(plan.fiveHour.present);
  TEST_ASSERT_FALSE(plan.weekly.present);
  TEST_ASSERT_TRUE(plan.other.present);
  TEST_ASSERT_EQUAL(43200, plan.other.windowMinutes);
  TEST_ASSERT_EQUAL(41940, plan.other.resetMinutes);
  TEST_ASSERT_FLOAT_WITHIN(0.0001f, 0.89f, plan.other.remaining);
  // A day into 30, 11% used: ahead of pace, as on the Mac.
  TEST_ASSERT_EQUAL(int(Pace::Ahead), int(pace(plan.other)));

  const std::string absent = R"({"c":54000,"h":12,"s":"codex","v":1,"x":1})";
  Clock later;
  TEST_ASSERT_EQUAL(int(Message::Absent), int(parseMessage(absent.data(), absent.size(), r, error, sizeof error,
                                                              later, source, sizeof source)));
  TEST_ASSERT_EQUAL_STRING("codex", source);
  TEST_ASSERT_EQUAL(54000, later.secondsOfDay);  // the clock still comes through
}

// Antigravity, the keyless source, not installed: the Mac's DevicePayloadTests
// encodes the same string.
void test_antigravity_absent_has_no_source_key() {
  Reading r;
  char error[64], source[kMaxSourceBytes];
  Clock clock;
  const std::string absent = R"({"v":1,"x":1})";
  TEST_ASSERT_EQUAL(int(Message::Absent), int(parseMessage(absent.data(), absent.size(), r, error, sizeof error,
                                                              clock, source, sizeof source)));
  TEST_ASSERT_EQUAL_STRING("", source);
}

void test_paid_codex_keeps_five_hour_and_weekly() {
  Reading r;
  parse(R"({"g":[{"b":[{"r":580,"t":150,"w":300},{"r":950,"t":5040,"w":10080}],"n":"Plan"}],"s":"codex","v":1})", r);
  TEST_ASSERT_TRUE(r.groups[0].fiveHour.present);
  TEST_ASSERT_TRUE(r.groups[0].weekly.present);
  TEST_ASSERT_FALSE(r.groups[0].other.present);
}

void test_shortest_window_matches_the_mac() {
  const Bucket five{true, 1, -1, 300}, week{true, 1, -1, 10080}, none;
  auto shortest = [](const Bucket& f, const Bucket& w, const Bucket& o) {
    Group g;
    g.fiveHour = f;
    g.weekly = w;
    g.other = o;
    return shortestWindow(g);
  };
  TEST_ASSERT_EQUAL(300, shortest(five, week, none));
  TEST_ASSERT_EQUAL(43200, shortest(none, none, Bucket{true, 1, -1, 43200}));
  TEST_ASSERT_EQUAL(10080, shortest(none, week, none));
  TEST_ASSERT_EQUAL(1440, shortest(none, week, Bucket{true, 1, -1, 1440}));
  TEST_ASSERT_EQUAL(10080, shortest(none, week, Bucket{true, 1, -1, 0}));
}

void test_window_labels_match_the_mac() {
  char s[16];
  formatWindow(300, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("5-hour", s);
  formatWindow(10080, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("Weekly", s);
  formatWindow(43200, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("30-day", s);
  formatWindow(1440, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("1-day", s);
  formatWindow(120, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("2-hour", s);
  formatWindow(90, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("90-minute", s);
  formatWindow(0, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("Limit", s);
}

void test_keeps_at_most_four_groups_and_cuts_names() {
  Reading r;
  parse(R"({"v":1,"g":[{"n":"a"},{"n":"b"},{"n":"c"},{"n":"d"},{"n":"e"}]})", r);
  TEST_ASSERT_EQUAL(kMaxGroups, r.groupCount);
  parse(R"({"v":1,"g":[{"n":"abcdefghijklmnopqrstuvwxyz0123"}]})", r);
  TEST_ASSERT_EQUAL(23, strlen(r.groups[0].name));
}

void test_countdown_runs_from_arrival() {
  Bucket b{true, 0.5f, 10, 300};
  TEST_ASSERT_EQUAL(7, current(b, 3 * 60000).resetMinutes);
  Bucket passed = current(b, 10 * 60000);
  TEST_ASSERT_EQUAL(-1, passed.resetMinutes);
  TEST_ASSERT_FLOAT_WITHIN(0.0001f, 1.0f, passed.remaining);
}

void test_pace_and_tint_match_the_mac() {
  // 1 hour into a 5-hour window: 20% elapsed.
  TEST_ASSERT_EQUAL(int(Pace::OnPace), int(pace(Bucket{true, 0.76f, 240, 300})));
  TEST_ASSERT_EQUAL(int(Pace::Ahead), int(pace(Bucket{true, 0.70f, 240, 300})));
  TEST_ASSERT_EQUAL(int(Pace::Exhausted), int(pace(Bucket{true, 0.0f, 240, 300})));
  Bucket low{true, 0.19f, 10, 300};
  TEST_ASSERT_EQUAL(int(Tint::Red), int(tint(low, pace(low))));
}

void test_formatting_matches_the_mac() {
  char s[16];
  formatDuration(0, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("<1m", s);
  formatDuration(4 * 60 + 10, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("4h 10m", s);
  formatDuration(3 * 1440 + 8 * 60, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("3d 8h", s);
  formatPercent(0.995f, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("99%", s);
  formatPercent(0.912f, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("91%", s);
}

void test_brightness_steps_and_wraps() {
  // Four rising levels, then following the Mac, which is the default.
  TEST_ASSERT_EQUAL(4, kBrightnessLevels);
  for (int i = 1; i < kBrightnessLevels; i++) TEST_ASSERT_TRUE(kBrightness[i] > kBrightness[i - 1]);
  TEST_ASSERT_EQUAL(kFollowMac, kDefaultBrightnessSetting);
  TEST_ASSERT_EQUAL(3, nextBrightnessSetting(2));
  TEST_ASSERT_EQUAL(kFollowMac, nextBrightnessSetting(3));
  TEST_ASSERT_EQUAL(0, nextBrightnessSetting(kFollowMac));  // wraps to the dimmest
}

void test_brightness_follows_the_mac() {
  // Off at the bottom, the brightest level at the top, exponential between.
  TEST_ASSERT_EQUAL(0, followMacBrightness(0));
  TEST_ASSERT_EQUAL(0, followMacBrightness(-5));
  TEST_ASSERT_EQUAL(1, followMacBrightness(10));  // the faintest step, not off
  TEST_ASSERT_EQUAL(3, followMacBrightness(62));  // one press of the Mac's key
  TEST_ASSERT_EQUAL(14, followMacBrightness(250));  // 204 * (2 - 1) / 15
  TEST_ASSERT_EQUAL(41, followMacBrightness(500));  // 204 * (4 - 1) / 15
  TEST_ASSERT_EQUAL(kBrightness[3], followMacBrightness(1000));
  TEST_ASSERT_EQUAL(kBrightness[3], followMacBrightness(2000));
  for (int t = 1; t <= 1000; t++) TEST_ASSERT_TRUE(followMacBrightness(t) >= followMacBrightness(t - 1));
  // Fades run straight from one to the other, both ways.
  TEST_ASSERT_EQUAL(38, fadeBrightness(38, 204, 0));
  TEST_ASSERT_EQUAL(121, fadeBrightness(38, 204, kBrightnessFadeMs / 2));
  TEST_ASSERT_EQUAL(204, fadeBrightness(38, 204, kBrightnessFadeMs));
  TEST_ASSERT_EQUAL(121, fadeBrightness(204, 38, kBrightnessFadeMs / 2));
  TEST_ASSERT_EQUAL(38, fadeBrightness(204, 38, 10 * kBrightnessFadeMs));

  // The message: {"l":562,"v":1}, clamped; anything else without "g" is invalid.
  Reading r;
  char error[64], source[kMaxSourceBytes];
  Clock clock;
  int l = -1;
  std::string m = R"({"l":562,"v":1})";
  TEST_ASSERT_EQUAL(int(Message::Brightness),
                    int(parseMessage(m.data(), m.size(), r, error, sizeof error, clock, source, sizeof source, &l)));
  TEST_ASSERT_EQUAL(562, l);
  m = R"({"l":1500,"v":1})";
  parseMessage(m.data(), m.size(), r, error, sizeof error, clock, source, sizeof source, &l);
  TEST_ASSERT_EQUAL(1000, l);
  m = R"({"l":"bright","v":1})";
  TEST_ASSERT_EQUAL(int(Message::Invalid),
                    int(parseMessage(m.data(), m.size(), r, error, sizeof error, clock, source, sizeof source, &l)));
}

void test_orientation_from_gravity() {
  using O = Orientation;
  TEST_ASSERT_EQUAL(int(O::Upright), int(classifyOrientation(0.02f, 0.98f, O::UpsideDown)));
  TEST_ASSERT_EQUAL(int(O::UpsideDown), int(classifyOrientation(-0.05f, -0.97f, O::Upright)));
  TEST_ASSERT_EQUAL(int(O::ClockwiseTurn), int(classifyOrientation(0.99f, 0.1f, O::Upright)));
  TEST_ASSERT_EQUAL(int(O::CounterclockwiseTurn), int(classifyOrientation(-0.99f, 0.1f, O::Upright)));
  // Flat on a table, near a diagonal, or barely tilted: keep what we have.
  TEST_ASSERT_EQUAL(int(O::ClockwiseTurn), int(classifyOrientation(0.05f, 0.03f, O::ClockwiseTurn)));
  TEST_ASSERT_EQUAL(int(O::Upright), int(classifyOrientation(0.68f, 0.70f, O::Upright)));
  TEST_ASSERT_EQUAL(int(O::Upright), int(classifyOrientation(0.0f, -0.4f, O::Upright)));
}

void test_orientation_settles_before_turning() {
  OrientationTracker t;
  TEST_ASSERT_EQUAL(int(Orientation::Upright), int(t.current()));
  TEST_ASSERT_FALSE(t.update(0.0f, -1.0f, 1000));          // upside down seen
  TEST_ASSERT_FALSE(t.update(0.0f, -1.0f, 1000 + kSettleMs - 1));
  TEST_ASSERT_TRUE(t.update(0.0f, -1.0f, 1000 + kSettleMs));  // held long enough
  TEST_ASSERT_EQUAL(int(Orientation::UpsideDown), int(t.current()));
  TEST_ASSERT_FALSE(t.update(0.0f, -1.0f, 2000));          // no change, no event
  // A brief wobble doesn't turn it.
  TEST_ASSERT_FALSE(t.update(1.0f, 0.0f, 3000));
  TEST_ASSERT_FALSE(t.update(0.0f, -1.0f, 3100));
  TEST_ASSERT_FALSE(t.update(1.0f, 0.0f, 3200 + kSettleMs - 50));
  TEST_ASSERT_EQUAL(int(Orientation::UpsideDown), int(t.current()));
}

void test_clock_from_messages() {
  Reading r;
  char error[64];
  char source[kMaxSourceBytes];
  Clock clock;
  std::string reading = R"({"c":54000,"g":[{"n":"G","b":[]}],"h":12,"v":1})";
  TEST_ASSERT_EQUAL(int(Message::Reading),
                    int(parseMessage(reading.data(), reading.size(), r, error, sizeof error, clock, source, sizeof source)));
  TEST_ASSERT_EQUAL(54000, clock.secondsOfDay);
  TEST_ASSERT_TRUE(clock.twelveHour);

  Clock fromFailure;
  std::string failure = R"({"c":3600,"e":"timed out","v":1})";
  parseMessage(failure.data(), failure.size(), r, error, sizeof error, fromFailure, source, sizeof source);
  TEST_ASSERT_EQUAL(3600, fromFailure.secondsOfDay);
  TEST_ASSERT_FALSE(fromFailure.twelveHour);  // no "h": 24-hour

  // An invalid message, or one without "c", leaves the clock alone.
  Clock untouched;
  std::string invalid = R"({"c":100,"v":2})";
  parseMessage(invalid.data(), invalid.size(), r, error, sizeof error, untouched, source, sizeof source);
  TEST_ASSERT_EQUAL(-1, untouched.secondsOfDay);
  parse(kExample, r);
  TEST_ASSERT_EQUAL(-1, untouched.secondsOfDay);
}

void test_clock_counts_on_and_formats() {
  Clock c;
  TEST_ASSERT_EQUAL(-1, clockSecondsAt(c, 5000));  // not set yet
  c.secondsOfDay = 23 * 3600 + 59 * 60 + 30;  // 23:59:30
  c.setAtMs = 1000;
  TEST_ASSERT_EQUAL(23 * 3600 + 59 * 60 + 40, clockSecondsAt(c, 11000));
  TEST_ASSERT_EQUAL(10, clockSecondsAt(c, 1000 + 40000));  // past midnight: 00:00:10

  char s[16];
  formatClock(15 * 3600, true, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("3:00 PM", s);
  formatClock(0, true, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("12:00 AM", s);
  formatClock(12 * 3600 + 5 * 60, true, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("12:05 PM", s);
  formatClock(15 * 3600 + 7 * 60, false, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("15:07", s);
  formatClock(9 * 3600, false, s, sizeof s);
  TEST_ASSERT_EQUAL_STRING("09:00", s);
}

void test_source_key() {
  Reading r;
  char error[64];
  char source[kMaxSourceBytes] = "x";
  Clock clock;
  std::string antigravity = kExample;
  parseMessage(antigravity.data(), antigravity.size(), r, error, sizeof error, clock, source, sizeof source);
  TEST_ASSERT_EQUAL_STRING("", source);  // no "s": the default source

  std::string claude = R"({"g":[{"b":[{"r":650,"t":30,"w":300}],"n":"Plan"}],"s":"claude","v":1})";
  TEST_ASSERT_EQUAL(int(Message::Reading),
                    int(parseMessage(claude.data(), claude.size(), r, error, sizeof error, clock, source, sizeof source)));
  TEST_ASSERT_EQUAL_STRING("claude", source);
  TEST_ASSERT_EQUAL_FLOAT(0.65f, r.groups[0].fiveHour.remaining);

  std::string failure = R"({"e":"Claude Code sign-in expired","s":"claude","v":1})";
  TEST_ASSERT_EQUAL(int(Message::Failure),
                    int(parseMessage(failure.data(), failure.size(), r, error, sizeof error, clock, source, sizeof source)));
  TEST_ASSERT_EQUAL_STRING("claude", source);
  TEST_ASSERT_EQUAL_STRING("Claude Code sign-in expired", error);
}

void test_screens_step_and_wrap() {
  TEST_ASSERT_EQUAL(1, stepScreen(0, +1, 2));
  TEST_ASSERT_EQUAL(0, stepScreen(1, +1, 2));
  TEST_ASSERT_EQUAL(1, stepScreen(0, -1, 2));
  TEST_ASSERT_EQUAL(2, stepScreen(0, -1, 3));
  TEST_ASSERT_EQUAL(0, stepScreen(5, +1, 3));  // out of range: start over
  TEST_ASSERT_EQUAL(0, stepScreen(0, +1, 1));
}

void test_screens_skip_hidden_ones() {
  // Summary, System, Antigravity, Claude, Codex; Codex (4) hidden.
  const uint32_t codexHidden = 1u << 4;
  TEST_ASSERT_EQUAL(0, stepScreen(3, +1, 5, codexHidden));  // Claude wraps to Summary
  TEST_ASSERT_EQUAL(3, stepScreen(0, -1, 5, codexHidden));  // Summary back to Claude
  TEST_ASSERT_EQUAL(3, stepScreen(4, -1, 5, codexHidden));  // off a hidden screen, back
  TEST_ASSERT_EQUAL(0, stepScreen(4, +1, 5, codexHidden));
  TEST_ASSERT_EQUAL(4, stepScreen(3, +1, 5, 0));            // shown again
  TEST_ASSERT_EQUAL(0, stepScreen(0, +1, 2, 1u << 1));      // nothing else to show
}

void test_panel_turns_off_without_messages() {
  // No message after start-up: on for two minutes, then off.
  IdleTracker idle(1000);
  TEST_ASSERT_TRUE(idle.update(1000 + kOffAfterQuietMs - 1));
  TEST_ASSERT_FALSE(idle.update(1000 + kOffAfterQuietMs));

  // A message wakes the panel; steady messages keep it on.
  uint32_t t = 500000;
  idle.message(t);
  TEST_ASSERT_TRUE(idle.on());
  TEST_ASSERT_TRUE(idle.update(t + kOffAfterQuietMs - 1));
  t += 60000;
  idle.message(t);
  TEST_ASSERT_TRUE(idle.update(t + kOffAfterQuietMs - 1));

  // Two minutes from the last message, it turns off again.
  TEST_ASSERT_FALSE(idle.update(t + kOffAfterQuietMs));
}

void test_a_press_wakes_the_panel_for_a_while() {
  IdleTracker idle(0);
  uint32_t t = kOffAfterQuietMs + 5000;
  TEST_ASSERT_FALSE(idle.update(t));

  // The waking press does nothing else; a press while on acts as usual.
  TEST_ASSERT_TRUE(idle.press(t));
  TEST_ASSERT_TRUE(idle.on());
  TEST_ASSERT_TRUE(idle.update(t + kWakeForMs - 1));
  TEST_ASSERT_FALSE(idle.press(t + 10000));  // and keeps it on 30 s from then
  TEST_ASSERT_TRUE(idle.update(t + 10000 + kWakeForMs - 1));
  TEST_ASSERT_FALSE(idle.update(t + 10000 + kWakeForMs));

  // A press while on with more than 30 s left does not shorten the timeout.
  uint32_t msgAt = t + 100000;
  idle.message(msgAt);
  TEST_ASSERT_FALSE(idle.press(msgAt + 10000));
  TEST_ASSERT_TRUE(idle.update(msgAt + kOffAfterQuietMs - 1));
  TEST_ASSERT_FALSE(idle.update(msgAt + kOffAfterQuietMs));

  // Across millis() wrapping.
  IdleTracker wrap(0xFFFFFFFFu - 1000);
  TEST_ASSERT_TRUE(wrap.update(1000));
  TEST_ASSERT_FALSE(wrap.update(kOffAfterQuietMs));
  TEST_ASSERT_TRUE(wrap.press(0xFFFFFFFFu - 10));
  TEST_ASSERT_TRUE(wrap.update(100));
  TEST_ASSERT_FALSE(wrap.update(kWakeForMs));
  wrap.message(0xFFFFFFFFu - 10);
  TEST_ASSERT_TRUE(wrap.update(100));
  TEST_ASSERT_FALSE(wrap.update(kOffAfterQuietMs));
}

// What one press of `ms` reports, polled every 10 ms.
std::string pressFor(bool canHold, uint32_t ms) {
  PressTracker p(canHold);
  std::string out;
  for (uint32_t t = 0; t <= ms + 100; t += 10) {
    switch (p.update(t < ms, 1000 + t)) {
      case PressEvent::None: break;
      case PressEvent::Press: out += t < ms ? "press " : "press-on-release "; break;
      case PressEvent::Holding: out += "holding "; break;
      case PressEvent::Held: out += "held "; break;
      case PressEvent::LetGo: out += "let-go "; break;
    }
  }
  return out;
}

void test_a_hold_is_not_also_a_press() {
  TEST_ASSERT_EQUAL_STRING("press ", pressFor(false, 200).c_str());
  TEST_ASSERT_EQUAL_STRING("press ", pressFor(false, 6000).c_str());
  TEST_ASSERT_EQUAL_STRING("", pressFor(false, 20).c_str());
  TEST_ASSERT_EQUAL_STRING("", pressFor(true, 20).c_str());
  TEST_ASSERT_EQUAL_STRING("press-on-release ", pressFor(true, 200).c_str());
  TEST_ASSERT_EQUAL_STRING("holding let-go ", pressFor(true, 3000).c_str());
  TEST_ASSERT_EQUAL_STRING("holding held ", pressFor(true, 6000).c_str());
}

void test_system_metrics_protocol_example_and_clamping() {
  Reading r;
  char error[64], source[kMaxSourceBytes];
  Clock clock;
  SystemMetrics sys;
  std::string example =
      R"({"c":54000,"h":12,"m":{"cp":26,"cpu":82,"io":142,"mp":1,"pct":86,"sw":54,"th":1,"tot":360,"u":308},"v":1})";
  TEST_ASSERT_EQUAL(int(Message::System),
                    int(parseMessage(example.data(), example.size(), r, error, sizeof error, clock, source,
                                     sizeof source, nullptr, &sys)));
  TEST_ASSERT_EQUAL(82, sys.cpu);
  TEST_ASSERT_EQUAL(1, sys.thermal);
  TEST_ASSERT_EQUAL(1, sys.memPressure);
  TEST_ASSERT_EQUAL(142, sys.swapIoTenths);
  TEST_ASSERT_EQUAL(308, sys.memUsedTenths);
  TEST_ASSERT_EQUAL(360, sys.memTotalTenths);
  TEST_ASSERT_EQUAL(86, sys.memPercent);
  TEST_ASSERT_EQUAL(54, sys.swapUsedTenths);
  TEST_ASSERT_EQUAL(26, sys.compressedPercent);
  TEST_ASSERT_EQUAL(54000, clock.secondsOfDay);
  TEST_ASSERT_TRUE(clock.twelveHour);

  // Out-of-range values are clamped.
  std::string clamped =
      R"({"m":{"cp":-10,"cpu":150,"io":70000,"mp":5,"pct":120,"sw":-2,"th":9,"tot":-5,"u":-1},"v":1})";
  TEST_ASSERT_EQUAL(int(Message::System),
                    int(parseMessage(clamped.data(), clamped.size(), r, error, sizeof error, clock, source,
                                     sizeof source, nullptr, &sys)));
  TEST_ASSERT_EQUAL(100, sys.cpu);
  TEST_ASSERT_EQUAL(4, sys.thermal);
  TEST_ASSERT_EQUAL(2, sys.memPressure);
  TEST_ASSERT_EQUAL(65535, sys.swapIoTenths);
  TEST_ASSERT_EQUAL(0, sys.memUsedTenths);
  TEST_ASSERT_EQUAL(0, sys.memTotalTenths);
  TEST_ASSERT_EQUAL(100, sys.memPercent);
  TEST_ASSERT_EQUAL(0, sys.swapUsedTenths);
  TEST_ASSERT_EQUAL(0, sys.compressedPercent);

  // Missing or non-int "cpu" is invalid.
  std::string emptyM = R"({"m":{},"v":1})";
  TEST_ASSERT_EQUAL(int(Message::Invalid),
                    int(parseMessage(emptyM.data(), emptyM.size(), r, error, sizeof error, clock, source,
                                     sizeof source, nullptr, &sys)));
  std::string badCpu = R"({"m":{"cpu":"high"},"v":1})";
  TEST_ASSERT_EQUAL(int(Message::Invalid),
                    int(parseMessage(badCpu.data(), badCpu.size(), r, error, sizeof error, clock, source,
                                     sizeof source, nullptr, &sys)));
}

void test_system_history_formatting_and_tints() {
  // Log-scaled Swap I/O
  TEST_ASSERT_EQUAL(0, swapIoPercent(0));
  TEST_ASSERT_TRUE(swapIoPercent(1) >= 1);
  TEST_ASSERT_INT_WITHIN(1, 12, swapIoPercent(10));   // 1 MB/s
  TEST_ASSERT_INT_WITHIN(1, 43, swapIoPercent(100));  // 10 MB/s
  TEST_ASSERT_INT_WITHIN(1, 75, swapIoPercent(640));  // 64 MB/s
  TEST_ASSERT_EQUAL(100, swapIoPercent(2560));        // 256 MB/s
  TEST_ASSERT_EQUAL(100, swapIoPercent(5000));

  // Labels & tints
  TEST_ASSERT_EQUAL_STRING("Nominal", thermalName(0));
  TEST_ASSERT_EQUAL_STRING("Heavy", thermalName(2));
  TEST_ASSERT_EQUAL_STRING("Normal", memPressureName(0));
  TEST_ASSERT_EQUAL_STRING("Critical", memPressureName(2));
  TEST_ASSERT_EQUAL(int(SystemTint::Green), int(cpuTint(20, 0)));
  TEST_ASSERT_EQUAL(int(SystemTint::Blue), int(cpuTint(60, 0)));
  TEST_ASSERT_EQUAL(int(SystemTint::Amber), int(cpuTint(85, 0)));
  TEST_ASSERT_EQUAL(int(SystemTint::Amber), int(cpuTint(20, 1)));
  TEST_ASSERT_EQUAL(int(SystemTint::Red), int(cpuTint(20, 2)));
  TEST_ASSERT_EQUAL(int(SystemTint::Red), int(memPressureTint(2)));

  // Formatting
  char buf[24];
  formatTenths(308, true, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("30.8", buf);
  formatTenths(360, true, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("36", buf);
  formatTenths(360, false, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("36.0", buf);

  formatSwapIo(0, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("0 MB/s", buf);
  formatSwapIo(42, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("4.2 MB/s", buf);
  formatSwapIo(142, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("14 MB/s", buf);
  formatSwapIo(1646, buf, sizeof buf);
  TEST_ASSERT_EQUAL_STRING("165 MB/s", buf);

  // Ring buffer wraps cleanly after kSystemHistoryLen (120) samples
  SystemHistory h;
  for (int i = 0; i < kSystemHistoryLen + 5; i++) {
    SystemMetrics m;
    m.cpu = static_cast<uint8_t>(i % 100);
    m.swapIoTenths = static_cast<uint16_t>(i * 10);
    h.push(m);
  }
  TEST_ASSERT_EQUAL(kSystemHistoryLen, h.count());
  TEST_ASSERT_EQUAL(5, h.cpuAt(0));
  TEST_ASSERT_EQUAL((kSystemHistoryLen + 4) % 100, h.cpuAt(kSystemHistoryLen - 1));
  TEST_ASSERT_EQUAL(0, h.cpuAt(-1));
  TEST_ASSERT_EQUAL(0, h.cpuAt(kSystemHistoryLen));
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_parses_the_protocol_example);
  RUN_TEST(test_failure_message);
  RUN_TEST(test_rejects_what_isnt_a_v1_message);
  RUN_TEST(test_clamps_and_skips_unknown_windows);
  RUN_TEST(test_keeps_at_most_four_groups_and_cuts_names);
  RUN_TEST(test_countdown_runs_from_arrival);
  RUN_TEST(test_pace_and_tint_match_the_mac);
  RUN_TEST(test_formatting_matches_the_mac);
  RUN_TEST(test_brightness_steps_and_wraps);
  RUN_TEST(test_brightness_follows_the_mac);
  RUN_TEST(test_orientation_from_gravity);
  RUN_TEST(test_orientation_settles_before_turning);
  RUN_TEST(test_clock_from_messages);
  RUN_TEST(test_clock_counts_on_and_formats);
  RUN_TEST(test_source_key);
  RUN_TEST(test_screens_step_and_wrap);
  RUN_TEST(test_screens_skip_hidden_ones);
  RUN_TEST(test_codex_protocol_examples);
  RUN_TEST(test_antigravity_absent_has_no_source_key);
  RUN_TEST(test_paid_codex_keeps_five_hour_and_weekly);
  RUN_TEST(test_shortest_window_matches_the_mac);
  RUN_TEST(test_window_labels_match_the_mac);
  RUN_TEST(test_panel_turns_off_without_messages);
  RUN_TEST(test_a_press_wakes_the_panel_for_a_while);
  RUN_TEST(test_a_hold_is_not_also_a_press);
  RUN_TEST(test_system_metrics_protocol_example_and_clamping);
  RUN_TEST(test_system_history_formatting_and_tints);
  return UNITY_END();
}
