#include <metal_stdlib>
using namespace metal;

// Lightweight additive probe. For each voice, the CPU supplies starting
// phase in cycles, frequency in cycles/sample, area blend and pan.
kernel void additive(device const float *profiles [[buffer(0)]],
                     constant float4 *voices [[buffer(1)]],
                     device float2 *stereo [[buffer(2)]],
                     uint i [[thread_position_in_grid]]) {
    float2 frame = 0;
    for (uint voice = 0; voice < 10; ++voice) {
        float4 v = voices[voice];
        device const float *patch = profiles + voice * 30;
        float phase = 2.f * M_PI_F * fract(v.x + i * v.y);
        float sample = 0, norm = 0;
        for (uint partial = 1; partial <= 8; ++partial) {
            float weight = mix(patch[6+partial], patch[21+partial], v.z);
            norm += weight * weight;
            sample += weight * sin(phase * partial);
        }
        frame += float2(1.f - v.w, 1.f + v.w) * (0.016f * patch[0] * sample * rsqrt(.001f + norm));
    }
    stereo[i] = frame;
}
