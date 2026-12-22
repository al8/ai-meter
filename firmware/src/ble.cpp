#include "ble.h"

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <Preferences.h>
#include <esp_mac.h>
#include <string.h>

#include <atomic>

#include "protocol.h"

namespace {

constexpr const char* kServiceUuid = "6a7c0001-5b1e-4d2a-9c3f-a6e1d0b4c701";
constexpr const char* kReadingUuid = "6a7c0002-5b1e-4d2a-9c3f-a6e1d0b4c701";
constexpr const char* kVersionUuid = "6a7c0003-5b1e-4d2a-9c3f-a6e1d0b4c701";

// The advertised state (docs/protocol.md), after the company ID 0xFFFF,
// which is for data with no registered company.
constexpr uint8_t kUnpaired = 0, kPaired = 1, kAsking = 2;

constexpr uint16_t kNoLink = 0xFFFF;
// A Mac that connects has this long to pair, or prove it's paired, before
// it's dropped to let another in.
constexpr uint32_t kTrustWithinMs = 60 * 1000;

char name[16] = "AiMeter";

// Written by the Bluetooth task, read by loop().
std::atomic<uint16_t> linkHandle{kNoLink};
std::atomic<uint32_t> linkedAtMs{0};
std::atomic<bool> trusted{false};  // the link is encrypted, by a Mac paired with the code
std::atomic<int32_t> code{-1};     // the pairing code to show, or -1
std::atomic<bool> dropLink{false};
std::atomic<uint32_t> askingSinceMs{0};  // 0: not asking

// Only loop() uses these.
bool paired = false;
int advertisedState = -1;
bool newAddressDue = false;

// The board's own settings, shared with main.cpp. The key holds a random
// Bluetooth address; without it, the chip's own is used.
constexpr const char* kPrefsNamespace = "aimeter";
constexpr const char* kAddressKey = "ble_addr";
constexpr const char* kLayoutKey = "gatt_layout";
// Raise it when a service or characteristic is added or removed.
constexpr uint8_t kLayout = 2;  // 2: the version characteristic
constexpr size_t kAddressBytes = 6;

void useAddress(const uint8_t* address) {
  if (NimBLEDevice::setOwnAddr(address)) NimBLEDevice::setOwnAddrType(BLE_OWN_ADDR_RANDOM);
}

// Takes a new address, which makes the display a new device to every Mac.
// macOS never drops its half of a pairing by itself, and an app can't make
// it: at the old address it would insist on the old keys, and fail.
void changeAddress() {
  uint8_t address[kAddressBytes];
  esp_fill_random(address, sizeof address);
  address[kAddressBytes - 1] |= 0xC0;  // the top two bits mark a random static address
  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  prefs.putBytes(kAddressKey, address, sizeof address);
  prefs.end();
  // It can't change while advertising.
  NimBLEDevice::getAdvertising()->stop();
  useAddress(address);
  NimBLEDevice::getServer()->advertiseOnDisconnect(true);
  advertisedState = -1;
  Serial.println("aimeter: took a new Bluetooth address");
}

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
    linkedAtMs = millis();
    linkHandle = info.getConnHandle();
    askingSinceMs = 0;
    Serial.printf("aimeter: connected to %s\n", info.getAddress().toString().c_str());
  }
  void onDisconnect(NimBLEServer*, NimBLEConnInfo&, int reason) override {
    trusted = false;
    code = -1;
    linkHandle = kNoLink;
    // advertiseOnDisconnect (set in ble_begin) makes NimBLE advertise
    // again, so the Mac can find the display and reconnect.
    Serial.printf("aimeter: disconnected (reason %d), advertising again\n", reason);
  }

  // A Mac wants to pair. The number returned here is what it must be given.
  uint32_t onPassKeyDisplay() override {
    uint32_t next = esp_random() % 1000000;
    if (NimBLEDevice::getNumBonds() > 0) {
      // One Mac per display: don't show the code, and hang up.
      Serial.println("aimeter: refused to pair, already paired with a Mac");
      dropLink = true;
    } else {
      Serial.println("aimeter: showing a pairing code");
      code = next;
    }
    return next;
  }

  // Pairing finished, or a paired Mac came back.
  void onAuthenticationComplete(NimBLEConnInfo& info) override {
    code = -1;
    trusted = info.isEncrypted() && info.isAuthenticated();
    if (!trusted) dropLink = true;
    Serial.printf("aimeter: link encrypted %d, authenticated %d, key %u bytes\n", info.isEncrypted(),
                  info.isAuthenticated(), unsigned(info.getSecKeySize()));
  }
};

class ReadingCallbacks : public NimBLECharacteristicCallbacks {
  void onWrite(NimBLECharacteristic* characteristic, NimBLEConnInfo& info) override {
    if (!info.isEncrypted() || !info.isAuthenticated()) return;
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

// Puts the state (and, in the scan response, the name) in the advertisement.
void advertiseState(uint8_t state) {
  const uint8_t maker[] = {0xFF, 0xFF, state};
  NimBLEAdvertisementData data;
  data.setFlags(BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP);
  data.addServiceUUID(kServiceUuid);
  data.setManufacturerData(maker, sizeof maker);
  if (NimBLEDevice::getAdvertising()->setAdvertisementData(data)) advertisedState = state;
}

}  // namespace

void ble_begin() {
  // Named after the end of the board's address, to tell displays apart.
  // (The C6's ESP.getEfuseMac() has FF:FE in the middle; this is the usual 6
  // bytes, as on the USB serial number.)
  uint8_t mac[6] = {};
  esp_read_mac(mac, ESP_MAC_WIFI_STA);
  snprintf(name, sizeof name, "AiMeter %02X%02X", mac[4], mac[5]);
  NimBLEDevice::init(name);

  Preferences prefs;
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  uint8_t address[kAddressBytes];
  if (prefs.isKey(kAddressKey) && prefs.getBytes(kAddressKey, address, sizeof address) == sizeof address) {
    useAddress(address);
  }
  prefs.end();

  // Pairing: remembered, with a code shown here and typed on the Mac, and
  // only by LE Secure Connections: with the older method, the code can be
  // worked out from a recording of the pairing.
  NimBLEDevice::setSecurityAuth(/*bonding=*/true, /*mitm=*/true, /*sc=*/true);
  NimBLEDevice::setSecurityIOCap(BLE_HS_IO_DISPLAY_ONLY);
  ble_hs_cfg.sm_sc_only = 1;

  NimBLEServer* server = NimBLEDevice::createServer();
  server->setCallbacks(new ServerCallbacks());
  // Off by default in NimBLE-Arduino 2.x: without it the display stops
  // advertising after the Mac disconnects, and can't be found until it
  // restarts.
  server->advertiseOnDisconnect(true);

  NimBLEService* service = server->createService(kServiceUuid);
  NimBLECharacteristic* reading = service->createCharacteristic(
      kReadingUuid, NIMBLE_PROPERTY::WRITE | NIMBLE_PROPERTY::WRITE_ENC | NIMBLE_PROPERTY::WRITE_AUTHEN,
      aimeter::kMaxMessageBytes);
  reading->setCallbacks(new ReadingCallbacks());
  // Not secret, so anyone may read it.
  service->createCharacteristic(kVersionUuid, NIMBLE_PROPERTY::READ)->setValue(AIMETER_VERSION);

  NimBLEAdvertising* advertising = NimBLEDevice::getAdvertising();
  NimBLEAdvertisementData scanResponse;  // the name doesn't fit beside the service
  scanResponse.setName(name);
  advertising->enableScanResponse(true);
  advertising->setScanResponseData(scanResponse);
  paired = NimBLEDevice::getNumBonds() > 0;
  // Its flash may have been erased while a Mac still has the old pairing.
  if (!paired) changeAddress();
  advertiseState(paired ? kPaired : kUnpaired);
  advertising->start();
  Serial.printf("aimeter: advertising as %s, %s\n", name, paired ? "paired" : "not paired");

  // A paired Mac keeps the list of characteristics it found when it paired,
  // and looks again only when told they changed. It's told when it next
  // connects.
  prefs.begin(kPrefsNamespace, /*readOnly=*/false);
  if (prefs.getUChar(kLayoutKey, 0) != kLayout) {
    server->sendServiceChangedIndication();
    prefs.putUChar(kLayoutKey, kLayout);
    Serial.println("aimeter: characteristics changed; told paired Macs");
  }
  prefs.end();
}

void ble_poll(uint32_t now) {
  uint16_t handle = linkHandle;
  bool late = !trusted && handle != kNoLink && int32_t(now - linkedAtMs) > int32_t(kTrustWithinMs);
  if (dropLink.exchange(false) || late) {
    if (handle != kNoLink) NimBLEDevice::getServer()->disconnect(handle);
    if (late) linkedAtMs = now;  // don't ask again every loop
  }

  bool restart = false;
  if (newAddressDue && linkHandle == kNoLink) {
    changeAddress();
    newAddressDue = false;
    restart = true;
  }

  uint32_t askedAt = askingSinceMs;
  if (askedAt && now - askedAt > kAskForMs) askingSinceMs = askedAt = 0;
  paired = NimBLEDevice::getNumBonds() > 0;
  int state = paired ? kPaired : askedAt ? kAsking : kUnpaired;
  if (state != advertisedState) advertiseState(state);
  if (restart) NimBLEDevice::getAdvertising()->start();
}

bool ble_connected() { return trusted; }

bool ble_paired() { return paired; }

const char* ble_name() { return name; }

int32_t ble_pairing_code() { return code; }

void ble_forget() {
  // Advertise again only at the new address (ble_poll), or the Mac would
  // be back at the old one first.
  NimBLEDevice::getServer()->advertiseOnDisconnect(false);
  newAddressDue = true;
  NimBLEDevice::deleteAllBonds();
  paired = false;
  dropLink = true;
  Serial.println("aimeter: pairing cleared");
}

void ble_ask_to_pair(uint32_t now) {
  dropLink = true;
  askingSinceMs = now ? now : 1;
  Serial.println("aimeter: asking to pair");
}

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
