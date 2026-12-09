// Waveshare ESP32-C6-Touch-AMOLED-2.16 pins, from Waveshare's example
// user_config.h (github.com/waveshareteam/ESP32-C6-Touch-AMOLED-2.16,
// 02_Example/Arduino-v3.3.3/08_LVGL_V8_Test) and its factory firmware's boot log.
#pragma once

#include <stdint.h>

// Display: SH8601-family AMOLED, 480x480, QSPI on SPI2. It has no reset
// pin: cycling the AXP2101's ALDO3 rail resets it. Its brightness is a
// panel command; there is no backlight pin.
constexpr int PIN_LCD_CS = 15;
constexpr int PIN_LCD_SCLK = 0;
constexpr int PIN_LCD_D0 = 1;
constexpr int PIN_LCD_D1 = 2;
constexpr int PIN_LCD_D2 = 3;
constexpr int PIN_LCD_D3 = 4;
constexpr int LCD_WIDTH = 480;
constexpr int LCD_HEIGHT = 480;

// Shared I2C bus: AXP2101 PMU, CST9217 touch, QMI8658 IMU, PCF85063 RTC,
// ES8311/ES7210 audio.
constexpr int PIN_I2C_SDA = 8;
constexpr int PIN_I2C_SCL = 7;
constexpr uint8_t I2C_ADDR_PMU = 0x34;
constexpr uint8_t I2C_ADDR_TOUCH = 0x5A;
constexpr int PIN_TOUCH_RESET = 11;
constexpr int PIN_TOUCH_INT = 5;

// The three side buttons, left to right as labelled, from the schematic's
// KEYS block (files.waveshare.com/wiki/ESP32-C6-Touch-AMOLED-2.16/
// ESP32-C6-Touch-AMOLED-2.16-Schematic.pdf). Each has a 10 kΩ pull-up.
//
// "BOOT/-" (Key1): GPIO 9, low when pressed. Held at power-up it selects
//   download mode, so it's only read once running.
// "PWR" (Key2): the AXP2101's PWRON. A BSS138 mirrors it onto GPIO 18, which
//   reads high while it's pressed. A long hold powers the board off.
// "+/KEY" (Key3): GPIO 10, low when pressed. The schematic's GPIO table
//   lists GPIO 10 as LCD_RESET, but the display connector takes its reset
//   from ALDO3 (see power.h), and GPIO 10 is only ever read here.
constexpr int PIN_BUTTON_MINUS = 9;
constexpr int PIN_BUTTON_POWER = 18;
constexpr int PIN_BUTTON_PLUS = 10;
