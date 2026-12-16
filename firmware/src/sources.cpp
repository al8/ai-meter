#include "sources.h"

#include <string.h>

const SourceInfo* const kSources[] = {
    &kAntigravitySource,
    &kClaudeSource,
    &kCodexSource,
};
const int kSourceCount = sizeof kSources / sizeof kSources[0];

int sourceIndexFor(const char* key) {
  for (int i = 0; i < kSourceCount; i++) {
    if (strcmp(kSources[i]->key, key) == 0) return i;
  }
  return -1;
}
