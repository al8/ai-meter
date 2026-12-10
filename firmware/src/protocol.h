// Messages from the Mac, version 1 of docs/protocol.md.
#pragma once

#include <stddef.h>

#include "reading.h"

namespace aimeter {

// The display ignores longer writes.
constexpr size_t kMaxMessageBytes = 240;

// Optional in either kind of message: `c` (seconds since local midnight)
// and `h` (12 or 24) set `clock`'s time and format; its setAtMs is left to
// the caller. `s` names the source the message is for ("claude"); `source`
// gets it, or "" when there's none (Antigravity, the default).
enum class Message {
  Reading,  // `reading` is filled in (its receivedAtMs is left to the caller)
  Failure,  // `error` holds why the Mac's refresh failed
  Brightness,  // `macBrightness` holds the Mac screen's brightness, 0..1000
  Invalid,  // not a version 1 message: ignore it
};

// The longest `s` key kept; longer ones are cut and so match no source.
constexpr size_t kMaxSourceBytes = 16;

Message parseMessage(const char* data, size_t length, Reading& reading, char* error,
                     size_t errorSize, Clock& clock, char* source, size_t sourceSize,
                     int* macBrightness = nullptr);

}  // namespace aimeter
