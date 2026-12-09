#include "imu.h"

#include <Arduino.h>
#include <Wire.h>

namespace {

// QMI8658 registers, as Waveshare's example (02_I2C_QMI8658) uses them.
constexpr uint8_t kWhoAmI = 0x00;
constexpr uint8_t kWhoAmIValue = 0x05;
constexpr uint8_t kCtrl1 = 0x02;  // bit 6: auto-increment addresses; bit 5 clear: little-endian
constexpr uint8_t kCtrl2 = 0x03;  // accelerometer: range in bits 6..4, rate in 3..0
constexpr uint8_t kCtrl7 = 0x08;  // bit 0: accelerometer on
constexpr uint8_t kAccelXLow = 0x35;
constexpr uint8_t kReset = 0x60;
constexpr uint8_t kResetValue = 0xB0;

constexpr uint8_t kAutoIncrement = 0x40;
constexpr uint8_t kRange2g = 0x00;
constexpr uint8_t kRate62Hz = 0x07;
constexpr uint8_t kAccelOn = 0x01;
// ±2 g in 16 bits.
constexpr float kCountsPerG = 16384.0f;

uint8_t address = 0;

bool writeRegister(uint8_t reg, uint8_t value) {
  Wire.beginTransmission(address);
  Wire.write(reg);
  Wire.write(value);
  return Wire.endTransmission() == 0;
}

bool readRegisters(uint8_t reg, uint8_t* out, size_t n) {
  Wire.beginTransmission(address);
  Wire.write(reg);
  if (Wire.endTransmission(false) != 0) return false;
  if (Wire.requestFrom(address, static_cast<uint8_t>(n)) != n) return false;
  for (size_t i = 0; i < n; i++) out[i] = Wire.read();
  return true;
}

}  // namespace

bool imu_begin() {
  for (uint8_t candidate : {uint8_t(0x6B), uint8_t(0x6A)}) {
    address = candidate;
    uint8_t id = 0;
    if (readRegisters(kWhoAmI, &id, 1) && id == kWhoAmIValue) {
      // Reset first. Without it the sensor on this board accepted the
      // settings below but read 0x8000 (-2 g) on every axis, forever.
      writeRegister(kReset, kResetValue);
      delay(20);
      return writeRegister(kCtrl1, kAutoIncrement) &&
             writeRegister(kCtrl2, kRange2g | kRate62Hz) &&
             writeRegister(kCtrl7, kAccelOn);
    }
  }
  address = 0;
  return false;
}

bool imu_read(float& x, float& y, float& z) {
  if (!address) return false;
  uint8_t b[6];
  if (!readRegisters(kAccelXLow, b, sizeof b)) return false;
  x = int16_t(b[0] | (b[1] << 8)) / kCountsPerG;
  y = int16_t(b[2] | (b[3] << 8)) / kCountsPerG;
  z = int16_t(b[4] | (b[5] << 8)) / kCountsPerG;
  return true;
}
