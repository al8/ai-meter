#include "touch.h"

#include <Arduino.h>
#include <Wire.h>

#include "board.h"

// Helper to read a block of bytes from a register
static bool i2c_read_reg(uint8_t reg_hi, uint8_t reg_lo, uint8_t* buf, size_t len) {
  // Send the register address without terminating the transmission.
  Wire.beginTransmission(I2C_ADDR_TOUCH);
  Wire.write(reg_hi);
  Wire.write(reg_lo);
  if (Wire.endTransmission(false) != 0) return false;

  if (Wire.requestFrom(static_cast<int>(I2C_ADDR_TOUCH), static_cast<int>(len)) != len) return false;
  for (size_t i = 0; i < len; ++i) buf[i] = Wire.read();
  return true;
}

bool touch_begin() {
  // Reset the touch controller as Waveshare's lcd_touch.cpp does: high, low, high, 200 ms each.
  pinMode(PIN_TOUCH_RESET, OUTPUT);
  digitalWrite(PIN_TOUCH_RESET, HIGH);
  delay(200);
  digitalWrite(PIN_TOUCH_RESET, LOW);
  delay(200);
  digitalWrite(PIN_TOUCH_RESET, HIGH);
  delay(200);

  // The controller answers at 0xD000 once out of reset; that read is the check.
  uint8_t frame[10];
  if (!i2c_read_reg(0xD0, 0x00, frame, sizeof(frame))) return false;
  return true;
}

bool touch_read(TouchPoint& point) {
  uint8_t frame[10];
  if (!i2c_read_reg(0xD0, 0x00, frame, sizeof(frame))) return false;

  // Waveshare's CST9217 driver uses 0xAB as the valid-frame marker.
  if (frame[6] != 0xAB) return false;

  const uint8_t points = frame[5] & 0x7F;
  if (points == 0) {
    point.down = false;
    return true;
  }

  // One point. Status 0x06 while a finger is down; the lift comes as one
  // more frame with another status (0x00 on this board) at the last position.
  point.down = (frame[0] & 0x0F) == 0x06;
  // Waveshare's lcd_touch.cpp mapping, confirmed on this board: the sensor's
  // first coordinate is the picture's y, and its second is x, mirrored.
  const int rawY = (frame[1] << 4) | (frame[3] >> 4);
  const int rawX = (frame[2] << 4) | (frame[3] & 0x0F);
  const int x = LCD_WIDTH - 1 - rawX;
  point.x = static_cast<uint16_t>(x < 0 ? 0 : x);
  point.y = static_cast<uint16_t>(rawY);

  return true;
}
