#pragma once
#ifdef __cplusplus
extern "C" {
#endif
// 28 normalized causal features -> 7 voice controls + 8 relative partials.
void gestureInfer(const float *features, float *result);
// Packed float count for Gesture.metal. The caller owns the destination.
enum { GestureWeightCount = 28 * 48 + 48 + 48 * 40 + 40 + 40 * 15 + 15 };
void gesturePackWeights(float *weights);
#ifdef __cplusplus
}
#endif
