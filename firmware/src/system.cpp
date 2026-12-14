#include "system.h"

#include <math.h>
#include <stdio.h>

namespace aimeter {

uint8_t swapIoPercent(uint16_t tenthsMbps) {
  if (tenthsMbps == 0) return 0;
  double mbps = tenthsMbps / 10.0;
  double norm = log2(mbps + 1.0) / log2(257.0);
  if (norm <= 0.0) return 0;
  if (norm >= 1.0) return 100;
  int pct = static_cast<int>(norm * 100.0 + 0.5);
  return static_cast<uint8_t>(pct < 1 ? 1 : (pct > 100 ? 100 : pct));
}

const char* thermalName(uint8_t level) {
  switch (level) {
    case 0: return "Nominal";
    case 1: return "Moderate";
    case 2: return "Heavy";
    case 3: return "Trapping";
    default: return "Sleeping";
  }
}

const char* memPressureName(uint8_t level) {
  switch (level) {
    case 0: return "Normal";
    case 1: return "Warning";
    default: return "Critical";
  }
}

SystemTint cpuTint(uint8_t cpu, uint8_t thermal) {
  if (thermal >= 2) return SystemTint::Red;
  if (thermal == 1 || cpu >= 80) return SystemTint::Amber;
  if (cpu >= 50) return SystemTint::Blue;
  return SystemTint::Green;
}

SystemTint thermalTint(uint8_t thermal) {
  if (thermal >= 2) return SystemTint::Red;
  if (thermal == 1) return SystemTint::Amber;
  return SystemTint::Green;
}

SystemTint memPressureTint(uint8_t memPressure) {
  if (memPressure >= 2) return SystemTint::Red;
  if (memPressure == 1) return SystemTint::Amber;
  return SystemTint::Green;
}

void formatTenths(uint16_t tenths, bool dropZeroTenth, char* out, size_t n) {
  if (n == 0) return;
  unsigned whole = tenths / 10;
  unsigned frac = tenths % 10;
  if (dropZeroTenth && frac == 0) {
    snprintf(out, n, "%u", whole);
  } else {
    snprintf(out, n, "%u.%u", whole, frac);
  }
}

void formatSwapIo(uint16_t tenthsMbps, char* out, size_t n) {
  if (n == 0) return;
  if (tenthsMbps == 0) {
    snprintf(out, n, "0 MB/s");
  } else if (tenthsMbps < 100) {
    snprintf(out, n, "%u.%u MB/s", unsigned(tenthsMbps / 10), unsigned(tenthsMbps % 10));
  } else {
    unsigned rounded = (unsigned(tenthsMbps) + 5) / 10;
    snprintf(out, n, "%u MB/s", rounded);
  }
}

void SystemHistory::push(const SystemMetrics& m) {
  cpu_[head_] = m.cpu > 100 ? 100 : m.cpu;
  swapIo_[head_] = swapIoPercent(m.swapIoTenths);
  head_ = (head_ + 1) % kSystemHistoryLen;
  if (count_ < kSystemHistoryLen) count_++;
}

void SystemHistory::clear() {
  count_ = 0;
  head_ = 0;
}

uint8_t SystemHistory::cpuAt(int i) const {
  if (i < 0 || i >= count_) return 0;
  int idx = (head_ - count_ + i + kSystemHistoryLen) % kSystemHistoryLen;
  return cpu_[idx];
}

uint8_t SystemHistory::swapIoAt(int i) const {
  if (i < 0 || i >= count_) return 0;
  int idx = (head_ - count_ + i + kSystemHistoryLen) % kSystemHistoryLen;
  return swapIo_[idx];
}

}  // namespace aimeter
