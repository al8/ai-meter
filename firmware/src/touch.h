#pragma once

#include <stdint.h>

struct TouchPoint {
    uint16_t x;
    uint16_t y;
    bool down;
};

bool touch_begin();
bool touch_read(TouchPoint& point);
