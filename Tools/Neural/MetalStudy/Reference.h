#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
void gestureStudyPack(float *weights);
void gestureStudyCPU(const float *x, float *y, uint32_t count);
#ifdef __cplusplus
}
#endif
