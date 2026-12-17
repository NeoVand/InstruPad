#pragma once
#include "Voice.hpp"

namespace rs {

// A light finger leaves a string free to ring. Drive it with the *other*
// contacts' dry audio, never a pitch detector, an oscillator or a feedback
// loop. Each held layer contributes its own tuning, gain and stereo position.
// Storage is fixed at the voice limit; no work per sample for an unlinked hand.
class Soundboard {
    static constexpr int capacity = 48;
    struct Bus {
        int id, count;
        float audio[16];
    };
    struct Mode {
        float x = 0, y = 0;
        float a = 0, b = 0;
        float excite = 0;

        void tune(const SineTable& sine, float step, float loss) {
            // A damped complex pole. A resonant sinusoid builds to unity,
            // independent of decay time, sample rate and render chunk size.
            float radius = 1 - loss;
            a = sine(step + .25f) * radius;
            b = sine(step) * radius;
            excite = 2 * loss * clamp((.46f - step) * 30);
        }

        float next(float input) {
            float real = a*x - b*y + excite*input;
            y = b*x + a*y;
            x = real;
            return x;
        }
    };
    struct String {
        Mode modes[4];
        int hand = -1, life = 0;
        float link = 0, gain = 0;
        float left = 0, right = 0;
        Bus *shared = nullptr, *own = nullptr;

        float next(float input) {
            return modes[0].next(input) + .91f*modes[1].next(input)
                 + .75f*modes[2].next(input) + .55f*modes[3].next(input);
        }

        void ring(const Voice& v, int n, float rate, const SineTable& sine, float *l, float *r) {
            // A little weight damps the high modes first. Removing a finger
            // damps the remaining string quickly, without chopping a cycle.
            float weight = clamp(v.current.touchLevel);
            bool released = !v.held || !v.active;
            float loss = (released ? 105.f : 5.5f + 4.5f*weight) / rate;
            for (int i=0; i<4; ++i)
                modes[i].tune(sine, (i+1)*v.step, loss * (1 + (.18f + .13f*weight)*i));

            float send = 0;
            if (shared && shared->count > own->count) {
                // Normalize a full chord, including stacked octaves.
                send = link / std::sqrt(float((shared->count - own->count) * own->count));
                life = int(rate * 1.6f);
            }
            float pan = .125f * (1 + v.current.pan);
            left = sine(.25f - pan);
            right = sine(pan);
            float aim = (.56f - .31f*weight) * v.current.gain;
            float by = (aim - gain) * std::min(1.f / n, 110.f / rate);
            for (int j=0; j<n; ++j) {
                float in = send > 0 ? send * (shared->audio[j] - own->audio[j]) : 0;
                float out = next(in);
                gain += by;
                l[j] += left * gain * out;
                r[j] += right * gain * out;
            }
            if (released) life = std::min(life, int(.085f * rate));
            life -= n;
            if (life <= 0) {
                for (auto& mode : modes) mode = {};
                gain = 0;
            }
        }
    };
    std::array<String,capacity> strings{};
    // Preserve the last few cycles on slot reuse, even when the original
    // voice was an already exhausted mallet. No extra voice allocation.
    static constexpr int fade = 128;
    std::array<Stereo,fade> tails{};
    int cursor = 0, remaining = 0;
    Bus hands[capacity], fingers[capacity];
    int handCount = 0, fingerCount = 0, count = 0, resonating[capacity];

    static Bus *bus(Bus *list, int& used, int id) {
        for (int i=0; i<used; ++i) {
            if (list[i].id == id) {
                ++list[i].count;
                return list+i;
            }
        }
        auto& b = list[used++];
        b.id = id;
        b.count = 1;
        return &b;
    }

public:
    void clear() {
        strings.fill({});
        tails.fill({});
        remaining = 0;
    }
    void connect(int slot, int hand, float link, bool start) {
        auto& s = strings[slot];
        if (start) {
            if (s.life > 0) {
                for (int i=0; i<fade; ++i) {
                    float y = s.next(0) * s.gain * (1.f - float(i)/fade);
                    auto& t = tails[(cursor + i) % fade];
                    t.l += y * s.left;
                    t.r += y * s.right;
                }
                remaining = fade;
            }
            s = {};
        }
        s.hand = hand;
        s.link = link;
    }

    // Voice allocation and every routing change happen at buffer boundaries.
    void prepare(const std::array<Voice,capacity>& voices) {
        count = handCount = fingerCount = 0;
        for (int i=0; i<capacity; ++i) {
            auto& s = strings[i];
            const auto& v = voices[i];
            s.shared = nullptr;
            if (s.link > 0 && v.active && v.held) {
                s.shared = bus(hands, handCount, s.hand);
                s.own = bus(fingers, fingerCount, v.id & ~3);
            }
            if (s.life > 0 || s.shared) resonating[count++] = i;
        }
    }

    void begin(int n) {
        for (int i=0; i<handCount; ++i) std::fill_n(hands[i].audio, n, 0.f);
        for (int i=0; i<fingerCount; ++i) std::fill_n(fingers[i].audio, n, 0.f);
    }

    bool linked(int i) const { return strings[i].shared != nullptr; }
    void capture(int i, float *l, float *r, const float *dl, const float *dr, int n) {
        auto& s = strings[i];
        for (int j=0; j<n; ++j) {
            float input = .5f * (dl[j] + dr[j]);
            s.shared->audio[j] += input;
            s.own->audio[j] += input;
            l[j] += dl[j];
            r[j] += dr[j];
        }
    }

    float mix(const std::array<Voice,capacity>& voices, const SineTable& sine,
              float rate, float *l, float *r, int n) {
        if (!count && !remaining) return 0;
        float wl[16]{}, wr[16]{};
        for (int j=0; j<n && remaining; ++j, --remaining) {
            wl[j] = tails[cursor].l;
            wr[j] = tails[cursor].r;
            tails[cursor] = {};
            cursor = (cursor + 1) % fade;
        }
        for (int k=0; k<count; ++k) {
            int slot = resonating[k];
            auto& s = strings[slot];
            if (s.life > 0 || (s.shared && s.shared->count > s.own->count))
                s.ring(voices[slot], n, rate, sine, wl, wr);
        }
        float peak = 0;
        for (int j=0; j<n; ++j) {
            l[j] += wl[j];
            r[j] += wr[j];
            peak = std::max(peak, std::max(std::abs(wl[j]), std::abs(wr[j])));
        }
        return peak;
    }
};
} // namespace rs
