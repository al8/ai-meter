#include "display.h"

#include <Arduino.h>
#include <driver/spi_master.h>
#include <esp_lcd_panel_io.h>
#include <esp_lcd_panel_ops.h>
#include <lvgl.h>

#include "board.h"
#include "esp_lcd_sh8601.h"
#include "power.h"

namespace {

esp_lcd_panel_io_handle_t panelIo = nullptr;
esp_lcd_panel_handle_t panel = nullptr;

// LVGL draws into these strips (internal RAM: the C6 has no PSRAM) and
// sends each to the panel by DMA.
constexpr int kBufferLines = 48;
lv_disp_draw_buf_t drawBuffer;
lv_disp_drv_t driver;

// The panel's start-up sequence, from Waveshare's examples for this board.
const uint8_t kSleepOut[] = {0x00};
const uint8_t kPage20[] = {0x20};
const uint8_t kReg19[] = {0x10};
const uint8_t kReg1C[] = {0xA0};
const uint8_t kPage00[] = {0x00};
const uint8_t kRegC4[] = {0x80};
const uint8_t kPixelFormat565[] = {0x55};
const uint8_t kTearingOn[] = {0x00};
const uint8_t kMemoryAccess[] = {0x30};  // upright: see memoryAccessFor
const uint8_t kBrightnessCtrl[] = {0x20};
const uint8_t kBrightness[] = {0xFF};
const uint8_t kHbmBrightness[] = {0xFF};
const uint8_t kColumns[] = {0x00, 0x00, 0x01, 0xDF};  // 0..479
const uint8_t kRows[] = {0x00, 0x00, 0x01, 0xDF};
const uint8_t kDisplayOn[] = {0x00};

const sh8601_lcd_init_cmd_t kInitCommands[] = {
    {0x11, kSleepOut, 0, 600},
    {0xFE, kPage20, 1, 0},
    {0x19, kReg19, 1, 0},
    {0x1C, kReg1C, 1, 0},
    {0xFE, kPage00, 1, 0},
    {0xC4, kRegC4, 1, 0},
    {0x3A, kPixelFormat565, 1, 0},
    {0x35, kTearingOn, 1, 0},
    {0x36, kMemoryAccess, 1, 0},
    {0x53, kBrightnessCtrl, 1, 0},
    {0x51, kBrightness, 1, 0},
    {0x63, kHbmBrightness, 1, 0},
    {0x2A, kColumns, 4, 0},
    {0x2B, kRows, 4, 0},
    {0x29, kDisplayOn, 0, 100},
};

// Over QSPI a command goes out as 0x02, the command byte, then a zero byte.
constexpr uint32_t qspiCommand(uint8_t cmd) { return (0x02u << 24) | (uint32_t(cmd) << 8); }

// The panel's memory access register (MADCTL, 0x36) for each orientation,
// as measured on this board by Clawdmeter's port (see orientation.h). The
// panel turns the picture itself: MV swaps rows and columns, MX and MY
// mirror them, and ML is kept in all four. The SH8601 driver says it can't
// swap axes, but this board's panel (a CO5300) can when told directly.
uint8_t memoryAccessFor(aimeter::Orientation o) {
  switch (o) {
    case aimeter::Orientation::UpsideDown: return 0xF0;            // MV|MX|MY|ML
    case aimeter::Orientation::ClockwiseTurn: return 0x50;         // MX|ML
    case aimeter::Orientation::CounterclockwiseTurn: return 0x90;  // MY|ML
    default: return 0x30;                                      // MV|ML
  }
}

// The brightness last set, to restore after a rotation.
uint8_t brightness = 0;
// False while display_set_on has the panel off.
bool panelOn = true;

// The panel takes windows that start on an even pixel and end on an odd
// one, so widen every area LVGL redraws to match.
void roundArea(lv_disp_drv_t*, lv_area_t* area) {
  area->x1 &= ~1;
  area->y1 &= ~1;
  area->x2 |= 1;
  area->y2 |= 1;
}

void flush(lv_disp_drv_t*, const lv_area_t* area, lv_color_t* pixels) {
  // Asynchronous: the strip is handed back in onColorSent.
  esp_lcd_panel_draw_bitmap(panel, area->x1, area->y1, area->x2 + 1, area->y2 + 1, pixels);
}

bool onColorSent(esp_lcd_panel_io_handle_t, esp_lcd_panel_io_event_data_t*, void* ctx) {
  lv_disp_flush_ready(static_cast<lv_disp_drv_t*>(ctx));
  return false;
}

#define CHECK(expr)                                         \
  do {                                                      \
    esp_err_t err_ = (expr);                                \
    if (err_ != ESP_OK) {                                   \
      Serial.printf("aimeter: %s failed: %s\n", #expr,     \
                    esp_err_to_name(err_));                 \
      return false;                                         \
    }                                                       \
  } while (0)

}  // namespace

bool display_begin() {
  if (!power_begin()) {
    Serial.println("aimeter: AXP2101 power chip not found");
    return false;
  }

  size_t stripBytes = LCD_WIDTH * kBufferLines * sizeof(lv_color_t);

  spi_bus_config_t bus = {};
  bus.sclk_io_num = PIN_LCD_SCLK;
  bus.data0_io_num = PIN_LCD_D0;
  bus.data1_io_num = PIN_LCD_D1;
  bus.data2_io_num = PIN_LCD_D2;
  bus.data3_io_num = PIN_LCD_D3;
  bus.max_transfer_sz = stripBytes;
  CHECK(spi_bus_initialize(SPI2_HOST, &bus, SPI_DMA_CH_AUTO));

  lv_init();
  lv_disp_drv_init(&driver);

  esp_lcd_panel_io_spi_config_t io = {};
  io.cs_gpio_num = PIN_LCD_CS;
  io.dc_gpio_num = -1;
  io.spi_mode = 0;
  io.pclk_hz = 40 * 1000 * 1000;
  io.trans_queue_depth = 10;
  io.on_color_trans_done = onColorSent;
  io.user_ctx = &driver;
  io.lcd_cmd_bits = 32;
  io.lcd_param_bits = 8;
  io.flags.quad_mode = true;
  CHECK(esp_lcd_new_panel_io_spi((esp_lcd_spi_bus_handle_t)SPI2_HOST, &io, &panelIo));

  sh8601_vendor_config_t vendor = {};
  vendor.init_cmds = kInitCommands;
  vendor.init_cmds_size = sizeof kInitCommands / sizeof kInitCommands[0];
  vendor.flags.use_qspi_interface = 1;

  esp_lcd_panel_dev_config_t dev = {};
  dev.reset_gpio_num = -1;
  dev.rgb_ele_order = LCD_RGB_ELEMENT_ORDER_RGB;
  dev.bits_per_pixel = 16;
  dev.vendor_config = &vendor;
  CHECK(esp_lcd_new_panel_sh8601(panelIo, &dev, &panel));

  power_reset_panel();
  CHECK(esp_lcd_panel_init(panel));

  auto* stripA = static_cast<lv_color_t*>(heap_caps_malloc(stripBytes, MALLOC_CAP_DMA));
  auto* stripB = static_cast<lv_color_t*>(heap_caps_malloc(stripBytes, MALLOC_CAP_DMA));
  if (!stripA || !stripB) {
    Serial.println("aimeter: no memory for the draw buffers");
    return false;
  }
  lv_disp_draw_buf_init(&drawBuffer, stripA, stripB, LCD_WIDTH * kBufferLines);

  driver.hor_res = LCD_WIDTH;
  driver.ver_res = LCD_HEIGHT;
  driver.flush_cb = flush;
  driver.rounder_cb = roundArea;
  driver.draw_buf = &drawBuffer;
  lv_disp_drv_register(&driver);
  return true;
}

void display_set_brightness(uint8_t level) {
  brightness = level;
  if (panelOn) esp_lcd_panel_io_tx_param(panelIo, qspiCommand(0x51), &level, 1);
}

void display_set_on(bool on) {
  if (on == panelOn) return;
  panelOn = on;
  uint8_t level = on ? brightness : 0;
  esp_lcd_panel_io_tx_param(panelIo, qspiCommand(0x51), &level, 1);
}

void display_set_orientation(aimeter::Orientation orientation) {
  // Blank first, so the old picture never shows the wrong way round. A
  // parameter write waits for any pixels still in flight.
  uint8_t off = 0;
  esp_lcd_panel_io_tx_param(panelIo, qspiCommand(0x51), &off, 1);
  uint8_t madctl = memoryAccessFor(orientation);
  esp_lcd_panel_io_tx_param(panelIo, qspiCommand(0x36), &madctl, 1);
  lv_obj_invalidate(lv_scr_act());
  lv_refr_now(nullptr);
  if (panelOn) esp_lcd_panel_io_tx_param(panelIo, qspiCommand(0x51), &brightness, 1);
}
