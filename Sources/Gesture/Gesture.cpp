#include "Gesture.h"
#include <algorithm>
#include <cmath>
#include <iterator>
namespace {
#include "Weights.hpp"

template <int N, int M>
inline void dense(const float *x, const float (&weights)[N*M], const float (&bias)[M], float *out) {
    for (int j = 0; j < M; ++j) out[j] = bias[j];
    for (int i = 0; i < N; ++i) {
        const float input = x[i];
        for (int j = 0; j < M; ++j) out[j] += input * weights[i*M+j];
    }
}
}

// The Metal batch analyser uses the exact parameters of the live voice.
void gesturePackWeights(float *weights) {
    static_assert(std::size(w1) + std::size(b1) + std::size(w2) + std::size(b2)
                  + std::size(w3) + std::size(b3) == GestureWeightCount);
    for (const auto &pack : {std::pair{w1, std::size(w1)}, {b1, std::size(b1)},
                             {w2, std::size(w2)}, {b2, std::size(b2)},
                             {w3, std::size(w3)}, {b3, std::size(b3)}})
        weights = std::copy_n(pack.first, pack.second, weights);
}

// No graph runtime, allocations, synchronization, GPU work, or batching delay.
void gestureInfer(const float *features, float *result) {
    alignas(64) float input[28], a[48], b[40];
    for (int i = 0; i < 28; ++i) input[i] = features[i] * 2.f - 1.f;
    dense<28,48>(input, w1, b1, a);
    for (auto& x : a) x = std::tanh(x);
    dense<48,40>(a, w2, b2, b);
    for (auto& x : b) x = std::tanh(x);
    dense<40,15>(b, w3, b3, result);
    for (int j = 0; j < 15; ++j) result[j] = 1.f / (1.f + std::exp(-result[j]));
}
