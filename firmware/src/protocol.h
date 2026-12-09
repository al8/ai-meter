// Messages from the Mac, version 1 of docs/protocol.md.
#pragma once

#include <stddef.h>

#include "reading.h"

namespace agy {

// The display ignores longer writes.
constexpr size_t kMaxMessageBytes = 240;

enum class Message {
  Reading,  // `reading` is filled in (its receivedAtMs is left to the caller)
  Failure,  // `error` holds why the Mac's refresh failed
  Invalid,  // not a version 1 message: ignore it
};

Message parseMessage(const char* data, size_t length, Reading& reading, char* error,
                     size_t errorSize);

}  // namespace agy
