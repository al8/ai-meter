// LVGL 8.4 settings for AiMeter. Anything not set here keeps LVGL's
// default (lv_conf_internal.h).
#ifndef LV_CONF_H
#define LV_CONF_H

#include <stdint.h>

// RGB565 with its bytes swapped: the panel takes the high byte first.
#define LV_COLOR_DEPTH 16
#define LV_COLOR_16_SWAP 1

// Allocate with malloc from the C6's internal RAM (it has no PSRAM).
#define LV_MEM_CUSTOM 1
#define LV_MEM_CUSTOM_INCLUDE <stdlib.h>
#define LV_MEM_CUSTOM_ALLOC malloc
#define LV_MEM_CUSTOM_FREE free
#define LV_MEM_CUSTOM_REALLOC realloc

#define LV_TICK_CUSTOM 1
#define LV_TICK_CUSTOM_INCLUDE "Arduino.h"
#define LV_TICK_CUSTOM_SYS_TIME_EXPR (millis())

#define LV_DISP_DEF_REFR_PERIOD 30

#define LV_FONT_MONTSERRAT_16 1
#define LV_FONT_MONTSERRAT_20 1
#define LV_FONT_MONTSERRAT_22 1
#define LV_FONT_MONTSERRAT_28 1
#define LV_FONT_MONTSERRAT_36 1
#define LV_FONT_MONTSERRAT_48 1
#define LV_FONT_DEFAULT &lv_font_montserrat_20

#define LV_USE_LOG 0
#define LV_THEME_DEFAULT_DARK 1

#endif
