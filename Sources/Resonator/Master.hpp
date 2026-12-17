#pragma once
#include "Signals.hpp"

namespace rs {

// Measure the actual summed performance before any nonlinear or feedback
// stages. Quiet notes and unused layers must not turn the rest of a chord down.
class MixGain {
    float integrate, rise, fall;
    float power = 0, envelope = 0;
public:
    explicit MixGain(float rate) {
        integrate = 1 - decay(.006f, rate);
        rise = 1 - decay(.003f, rate);
        fall = 1 - decay(.148f, rate);
    }
    void clear() { power = envelope = 0; }
    Stereo process(Stereo in, float compression, float& reduction) {
        float energy = .5f * (in.l*in.l + in.r*in.r);
        power = lerp(power, energy, integrate);
        envelope = lerp(envelope, power, power > envelope ? rise : fall);
        // A smooth fourth-order knee gives a strong chord room to breathe
        // while keeping the response practically linear for a quiet finger.
        constexpr float knee = .32f;
        float u = envelope / (knee * knee);
        float trim = .83f / std::sqrt(std::sqrt(1 + u*u));
        // The player's compressor can bring the knee down and soften the
        // dynamics earlier. No automatic makeup boost into the peak guard.
        float threshold = .25f - .18f * compression;
        // Evaluate the post-trim level so a harder press always produces
        // at least as much steady output as a softer one.
        float ratio = threshold / std::sqrt(threshold * threshold + envelope * trim * trim);
        float gain = 1 - compression * (1 - ratio);
        reduction = 1 - gain;
        trim *= gain;
        return in * trim;
    }
};

// Linked gain for the two channels. Estimate inter-sample peaks at 4x using
// three windowed-sinc phases. Delay the audio by six interpolation samples
// plus the finite attack of two cascaded moving averages. Holding the target
// over the whole attack ensures the gain has settled before the peak exits.
class PeakGuard {
    static constexpr int half = 6;
    static constexpr int capacity = 128;  // max half ramp at 384 kHz
    struct Average {
        std::array<float, capacity> values{};
        int cursor = 0;
        double sum = 0;
        float push(float x, int count) {
            sum += double(x) - values[cursor];
            values[cursor] = x;
            if (++cursor == count) cursor = 0;
            return float(sum / count);
        }
    } first, second;
    std::array<Stereo, 2 * capacity + half> ring{};
    int width, cursor = 0, hold = 0;
    float attenuation = 0, release;
    float taps[3][2 * half]{};

    float estimate() const {
        Stereo samples[2 * half];
        int index = cursor;
        for (auto& sample : samples) {
            sample = ring[index];
            if (index-- == 0) index = int(ring.size()) - 1;
        }
        auto peak = [](Stereo s) { return std::max(std::abs(s.l), std::abs(s.r)); };
        float p = std::max(peak(samples[half]), peak(samples[half-1]));
        for (const auto& phase : taps) {
            Stereo v;
            for (int i=0; i<2*half; ++i) v = v + samples[i]*phase[i];
            p = std::max(p, peak(v));
        }
        return p;
    }
public:
    explicit PeakGuard(float rate) {
        width = std::min(capacity, 1 + int(std::round(.00025f * rate)));
        release = decay(.085f, rate);
        for (int phase=0; phase<3; ++phase) {
            double norm = 0;
            for (int i=0; i<2*half; ++i) {
                double t = i - half + (phase+1)*.25;
                double hann = .5 + .5 * std::cos(pi * t / half);
                taps[phase][i] = float(hann * std::sin(pi*t) / (pi*t));
                norm += taps[phase][i];
            }
            for (auto& tap : taps[phase]) tap /= float(norm);
        }
    }
    int latency() const { return 2*(width - 1) + half; }
    void clear() {
        first = second = {};
        ring.fill({});
        cursor = hold = 0;
        attenuation = 0;
    }
    Stereo process(Stereo in) {
        ring[cursor] = in;
        float peak = estimate();
        // Smooth the *gain demand* close to the threshold. The audio itself
        // never passes through a clipping polynomial or a per-channel shaper.
        constexpr float ceiling = .78f, knee = .12f;
        float excess = peak - ceiling;
        if (excess < knee) {
            float x = std::max(0.f, excess + knee);
            excess = x*x / (4*knee);
        }
        float demand = excess / (ceiling + excess);
        if (demand >= attenuation) {
            attenuation = demand;
            hold = 2 * (width - 1);
        } else if (hold > 0) {
            --hold;
        } else {
            attenuation = std::max(demand, attenuation * release);
            if (attenuation < 1.e-7f) attenuation = 0;
        }
        float gain = 1 - second.push(first.push(attenuation, width), width);
        int read = cursor - latency();
        if (read < 0) read += int(ring.size());
        if (++cursor == int(ring.size())) cursor = 0;
        return ring[read] * gain;
    }
};
} // namespace rs
