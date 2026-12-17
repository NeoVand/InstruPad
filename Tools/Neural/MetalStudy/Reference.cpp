#include "Reference.h"
#include "Gesture.h"
#include <algorithm>
#include <iterator>
namespace {
#include "Weights.hpp"
static_assert(std::size(w1) == 28*48 && std::size(b1) == 48);
static_assert(std::size(w2) == 48*40 && std::size(b2) == 40);
static_assert(std::size(w3) == 40*15 && std::size(b3) == 15);
}

void gestureStudyPack(float *weights) {
    for (const auto &pack : {std::pair{w1, std::size(w1)}, {b1, std::size(b1)},
                             {w2, std::size(w2)}, {b2, std::size(b2)},
                             {w3, std::size(w3)}, {b3, std::size(b3)}})
        weights = std::copy_n(pack.first, pack.second, weights);
}

void gestureStudyCPU(const float *x, float *y, uint32_t count) {
    for (uint32_t i = 0; i < count; ++i) gestureInfer(x + 28*i, y + 15*i);
}
