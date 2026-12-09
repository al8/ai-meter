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
