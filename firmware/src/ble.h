// The Bluetooth LE service the Mac writes readings to (docs/protocol.md).
#pragma once

#include <stddef.h>
#include <stdint.h>

// Starts advertising the reading service, as "AiMeter 169C" (the end of the
// board's address).
void ble_begin();

// Call every loop: drops links that don't pair in time, and keeps the
// advertised state (paired or not, asking) right.
void ble_poll(uint32_t nowMs);

// Whether a Mac that's paired is connected, over an encrypted link. One that
// has connected but not paired doesn't count: its writes are refused.
bool ble_connected();

// Whether the display is paired with a Mac, connected or not. It then
// refuses to pair with any other.
bool ble_paired();

// The name it advertises.
const char* ble_name();

// The 6-digit code to show while a Mac is pairing, else -1.
int32_t ble_pairing_code();

// Forgets the paired Mac, hangs up, and takes a new Bluetooth address.
void ble_forget();

constexpr uint32_t kAskForMs = 60 * 1000;
// Asks unpaired Macs nearby to connect and pair, for kAskForMs.
void ble_ask_to_pair(uint32_t nowMs);

// Copies out the oldest message not yet taken, if any. Messages arrive on
// the Bluetooth task; take them from loop() so only one task touches LVGL.
// A few are kept, one per source written back to back; past that the
// oldest is dropped.
bool ble_take_message(char* out, size_t size, size_t* length);
