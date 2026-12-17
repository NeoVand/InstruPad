#pragma once
#include "include/Resonator.h"
#include <array>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <vector>

namespace rs {

constexpr float pi = 3.14159265358979323846f;
constexpr float tau = 2.0f * pi;
inline float clamp(float v, float lo = 0, float hi = 1) {
    return std::min(hi, std::max(lo, v));
}
inline float lerp(float a, float b, float t) { return a + t * (b - a); }
inline float wrap(float x) { return x - std::floor(x); }
inline float decay(float seconds, float rate) { return std::exp(-1.f / (seconds * rate)); }
inline float sat(float x) {
    x = clamp(x, -3, 3);
    float x2 = x * x;
    return x * (27 + x2) / (27 + 9 * x2);
}
struct Stereo {
    float l = 0, r = 0;
    Stereo operator*(float amp) const { return {l * amp, r * amp}; }
    Stereo operator+(Stereo b) const { return {l + b.l, r + b.r}; }
};
inline Stereo mono(float n) { return {n, n}; }

struct SineTable {
    static constexpr int n = 4096;
    float wave[n + 1];
    SineTable() {
        for (int i=0; i<n; ++i) wave[i] = std::sin(tau * i / n);
        wave[n] = 0;
    }
    float operator()(float phase) const {
        float p = n * wrap(phase);
        int index = std::min(n-1, int(p));
        return lerp(wave[index], wave[index+1], p - index);
    }
};

// Correct the jump in a ramp or pulse on both sides of each discontinuity.
inline float blep(float p, float step) {
    if (p < step) { float t = p / step - 1; return -(t * t); }
    if (p > 1 - step) { float t = (p - 1) / step + 1; return t * t; }
    return 0;
}
inline float ramp(float p, float step) { return 2 * p - 1 - blep(p, step); }
inline float pulse(float p, float step, float width) {
    float falling = wrap(p - width);
    return (p < width ? 1.f : -1.f) + blep(p, step) - blep(falling, step) - (2 * width - 1);
}

// Trapezoidal-integrator state variable filter. The same coefficients drive L/R.
struct Coeff {
    float a1, a2, a3, k;
    Coeff(float cutoff, float sampleRate, float damping) : k(damping) {
        float g = std::tan(pi * std::min(.44f, cutoff / sampleRate));
        a1 = 1 / (1 + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }
};
struct SVF {
    float b = 0, l = 0;
    template<bool band = false> float process(float x, Coeff c) {
        float diff = x - l;
        float bp = c.a1 * b + c.a2 * diff;
        float lp = l + c.a2 * b + c.a3 * diff;
        b = 2 * bp - b;
        l = 2 * lp - l;
        return band ? c.k * bp : lp;
    }
};

struct Sample {
    int patch, start, loop, end;
    float root, rate;
    std::vector<float> data;

    // Four-point interpolation, with wrapping confined to the sustain area.
    float read(double &pos, double step) const {
        if (pos >= end) return 0;
        int i = int(pos);
        float frac = float(pos - i);
        float b = data[i], a = data[i > 0 ? i-1 : i];
        float c = data[i+1 < end ? i+1 : std::min(loop, end-1)];
        float d = data[i+2 < end ? i+2 : std::min(loop + (i+2-end), end-1)];
        float slope = .5f * (c - a);
        float curve = a - 2.5f*b + 2*c - .5f*d;
        float cubic = .5f * (d-a) + 1.5f * (b-c);
        pos += step;
        if (pos >= end && loop < end)
            pos = loop + std::fmod(pos - end, double(end - loop));
        return b + frac * (slope + frac * (curve + frac * cubic));
    }
};
} // namespace rs
