// The Bluetooth LE service the Mac writes readings to (docs/protocol.md).
#pragma once

#include <stddef.h>

// Starts advertising as "AgyMeter" with the reading service.
void ble_begin();

bool ble_connected();

// Copies out the newest message if one arrived since the last call. Messages
// arrive on the Bluetooth task; take them from loop() so only one task
// touches LVGL. A message that arrives before the last one was taken
// replaces it: only the newest reading matters.
bool ble_take_message(char* out, size_t size, size_t* length);
