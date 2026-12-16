// Codex: your ChatGPT plan's Codex limits, a 5-hour and a weekly one on
// paid plans, one 30-day one on the Free plan. The Mac reads them through
// the Codex CLI; while it isn't installed there, this screen is hidden.
#include "../sources.h"

extern "C" const lv_img_dsc_t openai_logo;  // openai_logo.c

// The Mac asks every 2 minutes.
const SourceInfo kCodexSource = {"codex", "Codex", &openai_logo, 10 * 60 * 1000, /*hiddenUntilHeard=*/true};
