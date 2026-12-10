// Google Antigravity: Gemini's limits, from `agy usage` on the Mac. The
// default source: its messages have no `s` key.
#include "../sources.h"

extern "C" const lv_img_dsc_t antigravity_logo;  // antigravity_logo.c

// The Mac sends about once a minute.
const SourceInfo kAntigravitySource = {"", "Antigravity", &antigravity_logo, 5 * 60 * 1000};
