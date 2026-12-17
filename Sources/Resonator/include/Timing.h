#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct RSTiming RSTiming;

RSTiming *rsTimingCreate(void);
void rsTimingDestroy(RSTiming *timing);

// Two or more producers can timestamp newly queued gestures. One consumer
// acknowledges them at source-render entry. A zero tick reads the host clock.
void rsTimingMark(RSTiming *timing, uint64_t hostTick);
void rsTimingCallback(RSTiming *timing, uint64_t hostTick);

// Read outside the render callback. Returns host ticks, or -1 until measured.
int64_t rsTimingP95(const RSTiming *timing);
void rsTimingReset(RSTiming *timing);

#ifdef __cplusplus
}
#endif
