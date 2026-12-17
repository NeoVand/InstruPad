#include <metal_stdlib>
using namespace metal;

struct Weights {
    float w1[28][48], b1[48];
    float w2[48][40], b2[40];
    float w3[40][15], b3[15];
};

// One 32-lane SIMD group evaluates one input. Keep all three layers in
// registers, exchanging hidden activations without leaving the group.
kernel void predict(device const float *inputs [[buffer(0)]],
                    constant Weights &w [[buffer(1)]],
                    device float *outputs [[buffer(2)]],
                    uint tid [[thread_position_in_grid]],
                    ushort lane [[thread_index_in_simdgroup]]) {
    uint row = tid / 32;
    device const float *f = inputs + row * 28;
    float a = w.b1[lane], extraA = 0;
    if (lane < 16) extraA = w.b1[lane + 32];
    for (uint i = 0; i < 28; ++i) {
        float x = f[i] * 2.f - 1.f;
        a = fma(x, w.w1[i][lane], a);
        if (lane < 16) extraA = fma(x, w.w1[i][lane + 32], extraA);
    }
    a = tanh(a);
    extraA = tanh(extraA);

    float b = w.b2[lane], extraB = 0;
    if (lane < 8) extraB = w.b2[lane + 32];
    for (ushort i = 0; i < 48; ++i) {
        float x = i < 32 ? simd_shuffle(a, i) : simd_shuffle(extraA, ushort(i-32));
        b = fma(x, w.w2[i][lane], b);
        if (lane < 8) extraB = fma(x, w.w2[i][lane + 32], extraB);
    }
    b = tanh(b);
    extraB = tanh(extraB);

    float y = 0;
    if (lane < 15) y = w.b3[lane];
    for (ushort i = 0; i < 40; ++i) {
        float x = i < 32 ? simd_shuffle(b, i) : simd_shuffle(extraB, ushort(i-32));
        if (lane < 15) y = fma(x, w.w3[i][lane], y);
    }
    if (lane < 15) outputs[row * 15 + lane] = 1.f / (1.f + exp(-y));
}
