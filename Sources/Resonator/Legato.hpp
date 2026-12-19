#pragma once
#include "Signals.hpp"

namespace rs {

// One voice can change acoustic registers without playing another bow or
// breath attack. Both read heads share the voice's pitch and dynamics.
class Legato {
    struct Head {
        const Sample *region[2]{};
        double position[2]{}, period[2]{};
        float low = 0, low2 = 0, highpass = 0;

        void bind(int slot, const Sample& s) {
            region[slot] = &s;
            position[slot] = s.start;
            period[slot] = s.rate / (440.0 * std::exp2((s.root - 69.0) / 12.0));
        }

        // Move a copy forward in cycles for phase comparison. Only used
        // with looped samples, including immediately before the loop seam.
        void advance(double cycles) {
            for (int i = 0; i < 2 && region[i]; ++i) {
                const Sample& s = *region[i];
                position[i] += cycles * period[i];
                if (position[i] >= s.end)
                    position[i] = s.loop + std::fmod(position[i] - s.end, double(s.end - s.loop));
            }
        }

        float read(float step, float mix) {
            float x = region[0]->read(position[0], step * period[0]);
            if (!region[1]) return x;
            float y = region[1]->read(position[1], step * period[1]);
            if (region[0]->patch == 18) {
                // Separate takes don't have phase-matched fundamentals.
                // Borrow the hammer and upper partials of the firm strike,
                // keeping the complete soft string decay underneath.
                low = lerp(low, y, highpass);
                y -= low;
                low2 = lerp(low2, y, highpass);
                if (position[1] >= region[1]->end) region[1] = nullptr;
                return x + mix * (y - low2);
            }
            // The prepared violin pair needs a small lift near the center.
            return lerp(x, y, mix) * (region[0]->patch == 13 ? 1 + .5f*mix*(1-mix) : 1.f);
        }
    };

    Head current, previous;
    const Sample *pending = nullptr, *forte = nullptr;
    int frames = 0, remaining = 0;
    float mix = 0, correlation = 1;

    static const Sample *nearest(int patch, float midi, const std::vector<Sample>& all) {
        const Sample *best = nullptr;
        float distance = 1e9f;
        for (const auto& s : all) {
            if (s.patch != patch) continue;
            float d = std::abs(midi - std::round(s.root));
            if (d < distance) {
                distance = d;
                best = &s;
            }
        }
        return best;
    }

    // Compare one period of the outgoing recording against two of the new
    // one, resampled in pitch space. Match the center of the fade, where
    // phase cancellation is most audible. Work is bounded per handoff and
    // uses immutable sample data only, with no lookahead in the live signal.
    void align(double midpoint) {
        constexpr int n = 32;
        float a[n], b[2*n];
        Head from = previous, to = current;
        from.advance(std::max(0., midpoint - .5));
        to.advance(std::max(0., midpoint - .5));
        for (float& x : a) x = from.read(1.f / n, mix);
        for (float& x : b) x = to.read(1.f / n, mix);
        int offset = 0;
        float best = -2;
        for (int i = 0; i < n; ++i) {
            float dot = 0, power = 1.e-12f;
            for (int j = 0; j < n; ++j) {
                dot += a[j] * b[i+j];
                power += a[j]*a[j] + b[i+j]*b[i+j];
            }
            float score = 2 * dot / power;
            if (score > best) { best = score; offset = i; }
        }
        current.advance(double(offset) / n);
        correlation = clamp(best, .15f, 1);
    }

public:
    explicit operator bool() const { return current.region[0] != nullptr; }
    bool finished() const { return *this && current.position[0] >= current.region[0]->end; }

    void start(int patch, float midi, const std::vector<Sample>& all) {
        if (auto s = nearest(patch, midi, all)) {
            current.bind(0, *s);
            if (patch == 12 || patch == 13) {
                if (auto f = nearest(patch + 4, midi, all)) current.bind(1, *f);
            } else if (patch == 18) {
                auto attack = nearest(19, s->root, all);
                if (attack && attack->root == s->root) current.bind(1, *attack);
            }
        }
    }

    void retarget(float midi, const std::vector<Sample>& all) {
        // Keep only the latest aim through fast reversals. Never interrupt
        // a fade in flight or let neighboring zones chatter under vibrato.
        pending = forte = nullptr;
        const Sample& s = *current.region[0];
        float distance = std::abs(midi - std::round(s.root));
        if (distance < 2.65f || s.loop == s.end) return;
        if (auto f = current.region[1]; f && f->loop == f->end) return;
        auto next = nearest(s.patch, midi, all);
        if (!next || next->loop == next->end ||
            distance - std::abs(midi - std::round(next->root)) < 1.f) return;
        pending = next;
        if (s.patch == 12 || s.patch == 13) {
            auto f = nearest(s.patch + 4, std::round(next->root), all);
            if (f && f->loop < f->end && std::round(f->root) == std::round(next->root)) forte = f;
        }
    }

    void prepare(float rate, float age, float step, float midi, float dynamics, bool held) {
        mix = dynamics;
        if (current.region[0]->patch == 18 && current.region[1]) {
            current.highpass = 1 - std::exp(-tau * std::max(510.f / rate, 1.8f * step));
        }
        if (!pending || !held || remaining || age < .012f) return;
        previous = current;
        current = Head{};
        current.bind(0, *pending);
        if (forte) current.bind(1, *forte);
        // Enter the sustain at a point in the phrase, rather than repeating
        // exactly the same piece of recorded vibrato on every crossing.
        for (int i = 0; i < 2 && current.region[i]; ++i) {
            const Sample& s = *current.region[i];
            current.position[i] = s.loop + std::fmod(double(age)*s.rate, double(s.end - s.loop));
        }
        pending = forte = nullptr;
        frames = remaining = int(rate * .030f);
        double aim = std::min(.42, 440. * std::exp2((midi - 69.) / 12.) / rate);
        // The outgoing pitch decays toward the target over 2.4 ms.
        align(.5 * frames * aim + .0024 * rate * (step - aim));
    }

    float read(float step) {
        float y = current.read(step, mix);
        if (!remaining) return y;
        float x = previous.read(step, mix);
        float t = 1 - float(--remaining) / frames;
        t *= t * (3 - 2*t);
        // A matched waveform needs less gain than two independent takes.
        float power = 1 - 2*(1-correlation)*t*(1-t);
        return lerp(x, y, t) / std::sqrt(power);
    }
};

} // namespace rs
