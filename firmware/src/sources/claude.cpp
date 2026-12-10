// Claude Code: your Claude plan's 5-hour and weekly limits. The Mac reads
// them from Anthropic's usage endpoint with Claude Code's sign-in.
#include "../sources.h"

extern "C" const lv_img_dsc_t claude_logo;  // claude_logo.c

// The Mac asks every 3 minutes, less often when asked to wait.
const SourceInfo kClaudeSource = {"claude", "Claude Code", &claude_logo, 10 * 60 * 1000};
