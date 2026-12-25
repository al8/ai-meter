#include "reading.h"

#include <stdio.h>

#include <initializer_list>

namespace aimeter {

Bucket current(const Bucket& b, uint32_t elapsedMs) {
  Bucket c = b;
  if (!b.present || b.resetMinutes < 0) return c;
  int32_t left = b.resetMinutes - static_cast<int32_t>(elapsedMs / 60000);
  if (left <= 0) {
    c.remaining = 1;
    c.resetMinutes = -1;
  } else {
    c.resetMinutes = left;
  }
  return c;
}

float elapsedFraction(const Bucket& b) {
  if (b.resetMinutes < 0 || b.windowMinutes <= 0) return -1;
  float f = 1.0f - static_cast<float>(b.resetMinutes) / b.windowMinutes;
  return f < 0 ? 0 : (f > 1 ? 1 : f);
}

Pace pace(const Bucket& b) {
  if (b.remaining <= 0) return Pace::Exhausted;
  float elapsed = elapsedFraction(b);
  if (elapsed < 0) return b.remaining >= 1 ? Pace::NotStarted : Pace::Unknown;
  return (1 - b.remaining) > elapsed + kPaceMargin ? Pace::Ahead : Pace::OnPace;
}

Tint tint(const Bucket& b, Pace p) {
  if (p == Pace::Exhausted || b.remaining < 0.2f) return Tint::Red;
  if (p == Pace::Ahead || b.remaining < 0.5f) return Tint::Amber;
  return Tint::Green;
}

int32_t shortestWindow(const Group& g) {
  int32_t shortest = 0;
  for (const Bucket* b : {&g.fiveHour, &g.weekly, &g.other}) {
    if (!b->present || b->windowMinutes <= 0) continue;
    if (shortest == 0 || b->windowMinutes < shortest) shortest = b->windowMinutes;
  }
  return shortest;
}

void formatDuration(int32_t minutes, char* out, size_t n) {
  if (minutes < 1) {
    snprintf(out, n, "<1m");
  } else if (minutes < 60) {
    snprintf(out, n, "%ldm", static_cast<long>(minutes));
  } else if (minutes < 24 * 60) {
    long h = minutes / 60, m = minutes % 60;
    if (m == 0) snprintf(out, n, "%ldh", h);
    else snprintf(out, n, "%ldh %ldm", h, m);
  } else {
    long d = minutes / (24 * 60), h = (minutes / 60) % 24;
    if (h == 0) snprintf(out, n, "%ldd", d);
    else snprintf(out, n, "%ldd %ldh", d, h);
  }
}

void formatWindow(int32_t m, char* out, size_t n) {
  if (m == 300) snprintf(out, n, "5-hour");
  else if (m == 7 * 24 * 60) snprintf(out, n, "Weekly");
  else if (m <= 0) snprintf(out, n, "Limit");
  else if (m % (24 * 60) == 0) snprintf(out, n, "%ld-day", static_cast<long>(m / (24 * 60)));
  else if (m % 60 == 0) snprintf(out, n, "%ld-hour", static_cast<long>(m / 60));
  else snprintf(out, n, "%ld-minute", static_cast<long>(m));
}

void formatPercent(float fraction, char* out, size_t n) {
  if (fraction < 0) fraction = 0;
  if (fraction > 1) fraction = 1;
  snprintf(out, n, "%d%%", static_cast<int>(fraction * 100 + 1e-4f));
}

int32_t clockSecondsAt(const Clock& c, uint32_t now) {
  if (c.secondsOfDay < 0) return -1;
  uint32_t elapsed = (now - c.setAtMs) / 1000;
  return static_cast<int32_t>((c.secondsOfDay + elapsed) % 86400);
}

void formatClock(int32_t secondsOfDay, bool twelveHour, char* out, size_t n) {
  int hour = (secondsOfDay / 3600) % 24;
  int minute = (secondsOfDay / 60) % 60;
  if (twelveHour) {
    int h = hour % 12 == 0 ? 12 : hour % 12;
    snprintf(out, n, "%d:%02d %s", h, minute, hour < 12 ? "AM" : "PM");
  } else {
    snprintf(out, n, "%02d:%02d", hour, minute);
  }
}

int stepScreen(int current, int delta, int count, uint32_t hidden) {
  if (count <= 0) return 0;
  if (current < 0 || current >= count) return 0;
  int next = current;
  for (int tries = 0; tries < count; tries++) {
    next = ((next + delta) % count + count) % count;
    if (next == current || !(hidden & (1u << next))) return next;
  }
  return current;
}

}  // namespace aimeter
