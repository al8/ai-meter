// The AI companies the display has a screen for, one file each under
// sources/. Each screen shows the first group of the readings the Mac sends
// for that company; the Mac tells them apart by the message's `s` key
// (docs/protocol.md).
//
// To add a company: sources/<company>.cpp defining its SourceInfo, its logo
// (tools/make_logo.swift), a line in kSources (sources.cpp), and a provider
// in the Mac app.
#pragma once

#include <lvgl.h>
#include <stdint.h>

struct SourceInfo {
  const char* key;           // the messages' `s` value; "" for those without one
  const char* name;          // for the serial log
  const lv_img_dsc_t* logo;  // the header's icon
  uint32_t staleAfterMs;     // "No reading for Xm" once this long passes
  // Its screen is hidden until a message for it arrives, and again when the
  // Mac says it's not set up ("x":1). For a source that needs a tool the
  // Mac may not have (Codex needs the Codex CLI).
  bool hiddenUntilHeard = false;
};

extern const SourceInfo kAntigravitySource;
extern const SourceInfo kClaudeSource;
extern const SourceInfo kCodexSource;

// In screen order: - and + step through them.
extern const SourceInfo* const kSources[];
extern const int kSourceCount;

// The index in kSources of the source with this `s` key, or -1.
int sourceIndexFor(const char* key);
