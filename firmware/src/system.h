// Pure-logic state, history ring buffers, and formatting for the Mac System
// screen (CPU, thermal pressure, memory pressure, and Swap I/O). Kept free of
// LVGL and Arduino so it runs under `pio test -e native`.
#pragma once

#include <stddef.h>
#include <stdint.h>

#include "protocol.h"

namespace aimeter {

// 2 minutes at 1 Hz (matches the "Last 2m" sparklines).
constexpr int kSystemHistoryLen = 120;

enum class SystemTint { Green, Blue, Amber, Red };

// Log-scales Swap I/O (in tenths of MB/s) onto 0..100 for the sparkline:
// 0 -> 0, 1 MB/s -> ~12, 10 MB/s -> ~43, 64 MB/s -> ~75, 256+ MB/s -> 100.
uint8_t swapIoPercent(uint16_t tenthsMbps);

const char* thermalName(uint8_t level);
const char* memPressureName(uint8_t level);

SystemTint cpuTint(uint8_t cpu, uint8_t thermal);
SystemTint thermalTint(uint8_t thermal);
SystemTint memPressureTint(uint8_t memPressure);

// Formats tenths (e.g. 308 -> "30.8"; 360 -> "36" if dropZeroTenth else "36.0").
void formatTenths(uint16_t tenths, bool dropZeroTenth, char* out, size_t n);

// Formats Swap I/O tenths of MB/s: 0 -> "0 MB/s", 1..99 -> "4.2 MB/s", 100+ -> "164 MB/s".
void formatSwapIo(uint16_t tenthsMbps, char* out, size_t n);

// Rolling 2-minute history of CPU % and log-scaled Swap I/O (both 0..100).
class SystemHistory {
 public:
  void push(const SystemMetrics& m);
  void clear();

  int count() const { return count_; }
  uint8_t cpuAt(int i) const;
  uint8_t swapIoAt(int i) const;

 private:
  uint8_t cpu_[kSystemHistoryLen] = {};
  uint8_t swapIo_[kSystemHistoryLen] = {};
  int count_ = 0;
  int head_ = 0;
};

}  // namespace aimeter
