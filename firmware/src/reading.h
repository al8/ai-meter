// A quota reading as the device holds it, and the rules for showing it.
// The same rules as the Mac app's AiMeterCore (Usage.swift, Format.swift),
// so the two never disagree.
#pragma once

#include <stddef.h>
#include <stdint.h>

namespace aimeter {

constexpr int kMaxGroups = 4;

struct Bucket {
  bool present = false;
  // Share left, 0..1.
  float remaining = 1;
  // Minutes until the reset, as of when the reading arrived; -1 when the
  // window hasn't started.
  int32_t resetMinutes = -1;
  // Window length in minutes: 300 for 5 hours, 10080 for a week, or
  // another length (Codex's Free plan: 43200, 30 days).
  int32_t windowMinutes = 0;
};

struct Group {
  char name[24] = {};
  Bucket fiveHour;
  Bucket weekly;
  // The first limit of any other length; a screen shows it, alone, when
  // the group has neither a 5-hour nor a weekly limit.
  Bucket other;
};

struct Reading {
  bool ok = false;
  bool demo = false;
  uint8_t groupCount = 0;
  Group groups[kMaxGroups];
  // millis() when it arrived; countdowns run from here.
  uint32_t receivedAtMs = 0;
};

enum class Pace { NotStarted, OnPace, Ahead, Exhausted, Unknown };
enum class Tint { Green, Amber, Red };

// The bucket as it stands `elapsedMs` after the reading arrived: its
// countdown moved on, and full and not started once its reset has passed.
Bucket current(const Bucket& b, uint32_t elapsedMs);

// Share of the window elapsed, 0..1, or -1 when unknown.
float elapsedFraction(const Bucket& b);

// More than this ahead of the elapsed share counts as ahead of pace.
constexpr float kPaceMargin = 0.05f;

Pace pace(const Bucket& b);

// Red under 20% or used up; amber under 50% or ahead of pace; else green.
Tint tint(const Bucket& b, Pace p);

// The length of the group's shortest limit, whose bar is blue while healthy
// (the rest are green), as the Mac's QuotaGroup.shortestFirst. A limit of
// unknown length counts as the longest; 0 if there's nothing else.
int32_t shortestWindow(const Group& g);

// "<1m", "42m", "4h 10m", "3d 8h".
void formatDuration(int32_t minutes, char* out, size_t n);

// A limit's name from its window, as the Mac's QuotaWindow.label:
// "5-hour", "Weekly", else "30-day", "2-hour" or "90-minute"; "Limit" when
// the length isn't known.
void formatWindow(int32_t windowMinutes, char* out, size_t n);

// Whole percent, rounded down: 0.995 -> "99%".
void formatPercent(float fraction, char* out, size_t n);

// The time of day, as the Mac last set it. The display has no clock of its
// own that's set, so it counts on from there.
struct Clock {
  int32_t secondsOfDay = -1;  // at setAtMs; -1 until the Mac sends the time
  bool twelveHour = false;
  uint32_t setAtMs = 0;
};

// Seconds since midnight at `nowMs` (millis()), or -1 when not set.
int32_t clockSecondsAt(const Clock& c, uint32_t nowMs);

// "3:00 PM" on a 12-hour clock, "15:00" on a 24-hour one.
void formatClock(int32_t secondsOfDay, bool twelveHour, char* out, size_t n);

// The screen `delta` steps from `current` (-1 back, +1 on) among `count`,
// wrapping around and passing over screens whose bit is set in `hidden`. A
// `current` out of range starts again at 0. Returns `current` when every
// other screen is hidden.
int stepScreen(int current, int delta, int count, uint32_t hidden = 0);

}  // namespace aimeter
