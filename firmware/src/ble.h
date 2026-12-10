// The Bluetooth LE service the Mac writes readings to (docs/protocol.md).
#pragma once

#include <stddef.h>

// Starts advertising as "AgyMeter" with the reading service.
void ble_begin();

bool ble_connected();

// Copies out the oldest message not yet taken, if any. Messages arrive on
// the Bluetooth task; take them from loop() so only one task touches LVGL.
// A few are kept, one per source written back to back; past that the
// oldest is dropped.
bool ble_take_message(char* out, size_t size, size_t* length);
