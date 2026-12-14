#include "ble.h"

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <string.h>

#include <atomic>

#include "protocol.h"

namespace {

constexpr const char* kDeviceName = "AiMeter";
constexpr const char* kServiceUuid = "6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701";
constexpr const char* kReadingUuid = "6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701";

std::atomic<bool> connected{false};

// Messages handed from the Bluetooth task to loop(), oldest first. The Mac
// may write one per source back to back (when it reconnects, say), so
// there's room for a few; when full, the oldest is dropped.
constexpr int kInboxSlots = 8;
portMUX_TYPE inboxLock = portMUX_INITIALIZER_UNLOCKED;
char inbox[kInboxSlots][aimeter::kMaxMessageBytes];
size_t inboxLength[kInboxSlots];
int inboxFirst = 0;  // the oldest message
int inboxCount = 0;

class ServerCallbacks : public NimBLEServerCallbacks {
  void onConnect(NimBLEServer*, NimBLEConnInfo& info) override {
    connected = true;
    Serial.printf("aimeter: connected to %s\n", info.getAddress().toString().c_str());
  }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int reason) override {
    connected = false;
    // advertiseOnDisconnect (set in ble_begin) makes NimBLE advertise
    // again, so the Mac can find the display and reconnect.
    Serial.printf("aimeter: disconnected (reason %d), advertising again\n", reason);
  }
};

class ReadingCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* characteristic, NimBLEConnInfo&) override {
    NimBLEAttValue value = characteristic->getValue();
    if (value.length() == 0 || value.length() > aimeter::kMaxMessageBytes) {
      Serial.printf("aimeter: ignored a %u-byte write\n", unsigned(value.length()));
      return;
    }
    portENTER_CRITICAL(&inboxLock);
    if (inboxCount == kInboxSlots) {
      inboxFirst = (inboxFirst + 1) % kInboxSlots;
      inboxCount--;
    }
    int slot = (inboxFirst + inboxCount) % kInboxSlots;
    memcpy(inbox[slot], value.data(), value.length());
    inboxLength[slot] = value.length();
    inboxCount++;
    portEXIT_CRITICAL(&inboxLock);
  }
};

}  // namespace

void ble_begin() {
  NimBLEDevice::init(kDeviceName);
  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  // Off by default in NimBLE-Arduino 2.x: without it the display stops
  // advertising after the Mac disconnects, and can't be found until it
  // restarts.
  server->advertiseOnDisconnect(true);

  NimBLEService* service = server->createService(kServiceUuid);
  NimBLECharacteristic* reading = service->createCharacteristic(
      kReadingUuid, NIMBLE_PROPERTY::WRITE, aimeter::kMaxMessageBytes);
  reading->setCallbacks(new ReadingCallbacks());

  NimBLEAdvertising* advertising = NimBLEDevice::getAdvertising();
  advertising->setName(kDeviceName);
  advertising->addServiceUUID(kServiceUuid);
  advertising->enableScanResponse(true);
  advertising->start();
  Serial.println("aimeter: advertising");
}

bool ble_connected() { return connected; }

bool ble_take_message(char* out, size_t size, size_t* length) {
  bool taken = false;
  portENTER_CRITICAL(&inboxLock);
  if (inboxCount > 0) {
    size_t n = inboxLength[inboxFirst];
    if (n <= size) {
      memcpy(out, inbox[inboxFirst], n);
      *length = n;
      taken = true;
    }
    // One too long for `out` is dropped rather than blocking the rest.
    inboxFirst = (inboxFirst + 1) % kInboxSlots;
    inboxCount--;
  }
  portEXIT_CRITICAL(&inboxLock);
  return taken;
}
