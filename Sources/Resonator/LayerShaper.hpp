#pragma once
#include "Signals.hpp"

namespace rs {

constexpr RSShape neutralShape{.5f,.5f,.5f,.5f, 0,.68f,.16f,.5f, 0,0,0,2,0};
// Every supported division fits in 24 beats. Keep over four years of
// distinct cycles at 180 BPM and fit the fastest cycle index in uint32_t.
constexpr double gridPeriod = 24.0 * 16777216.0;

// Per-note modulation and filters, adapted from the OP-XY Agent models.
// Controls run at block rate (<=16 samples), independent of display cadence.
struct LayerShaper {
    RSShape target = neutralShape;
    std::array<float,4> knobs{};
    float phase = 0, last = 0, random = 0, smooth = 0, pan = 0, gain = 1;
    float corner = 0, resonance = 0, amount = 0;
    float weights[6]{1}, ladderG = 0, feedback = 0;
    bool active = false;
    Coeff sv{1000,48000,1};
    struct Side {
        float band = 0, low = 0;
        std::array<float,4> pole{};
    } left, right;
    void set(RSShape shape, bool first) {
        shape.filter = std::clamp(shape.filter, 0, 5);
        shape.target = std::clamp(shape.target, 0, 6);
        shape.wave = std::clamp(shape.wave, 0, 6);
        shape.beats = clamp(shape.beats,.125f,8);
        shape.depth = clamp(shape.depth);
        shape.a = clamp(shape.a); shape.b = clamp(shape.b);
        shape.c = clamp(shape.c); shape.d = clamp(shape.d);
        target = shape;
        if (first) {
            for (int i=0; i<6; ++i) weights[i] = i == shape.filter ? 1.f : 0.f;
            knobs = {shape.a,shape.b,shape.c,shape.d};
            resonance = clamp(shape.resonance);
            corner = clamp(shape.cutoff);
            amount = clamp(shape.sweep);
        }
    }

    // Address a repeatable sample by cycle. A new note or a transport
    // seek can enter halfway through a drift without replaying its history.
    static float valueAt(uint32_t cycle) {
        uint32_t x = cycle + 0x9e3779b9u;
        x = (x ^ (x >> 16)) * 0x7feb352du;
        x = (x ^ (x >> 15)) * 0x846ca68bu;
        x ^= x >> 16;
        return float(x >> 8) * (1.f / 8388608.f) - 1.f;
    }
    double cycles(double beat) const {
        // Recover the exact triplet ratio from the float control.
        return target.beats == 1.f / 3.f ? beat * 3 : beat / target.beats;
    }
    void sync(double beat) {
        double position = cycles(beat);
        double whole = std::floor(position);
        phase = float(position - whole);
        if (phase >= 1) {
            phase = 0;
            whole += 1;
            if (whole >= cycles(gridPeriod)) whole = 0;
        }
        if (target.wave == 4 || target.wave == 5) {
            const auto index = uint32_t(whole);
            random = valueAt(index);
            if (target.wave == 5) last = valueAt((index ? index : uint32_t(cycles(gridPeriod))) - 1);
        }
    }

    void prepare(const SineTable& sin, float noise, float rate, int n, float bpm, float transient,
                 float pressure, float slide, float lean, bool first, double beat = 0) {
        const float seconds = n / rate;
        const float ease = 1 - std::exp(-seconds / .011f);
        if (first) random = noise;
        float lfo = 0;
        if (target.depth > 0) {
            if (target.grid) sync(beat);
            const float u = phase;
            switch (target.wave) {
            case 0: lfo = sin(u); break;
            case 1: lfo = 1 - 4*std::abs(u - .5f); break;
            case 2: lfo = u < .5f ? 1 : -1; break;
            case 3: lfo = 2*u - 1; break;
            case 4: lfo = random; break;
            case 5: lfo = lerp(last,random,u*u*(3-2*u)); break;
            case 6: lfo = -2*(1-u)*(1-u)*(1-u); break;
            }
            phase += seconds * bpm / (60 * target.beats);
            if (phase >= 1) {
                phase -= 1;
                if (!target.grid) {
                    last = random;
                    random = noise;
                }
            }
        }
        smooth = lerp(smooth,lfo * target.depth, first ? 1.f : std::min(1.f,2*ease));
        const float step = first ? 1.f : ease;
        const float values[4] = {target.a,target.b,target.c,target.d};
        for (int i=0; i<4; ++i)
            knobs[i] = lerp(knobs[i],clamp(values[i] + (target.target == 3+i ? .45f*smooth : 0)),step);
        pan = lerp(pan,target.target == 1 ? clamp(smooth,-1,1)*.90f : 0,step);
        const float trem = target.wave == 6 ? smooth : smooth - target.depth;
        gain = lerp(gain,target.target == 2 ? clamp(1 + .49f*trem) : 1,step);

        active = target.filter != 0 || weights[0] < .9999f;
        if (!active) return;
        for(int i=0; i<6; ++i) weights[i] = lerp(weights[i],i == target.filter ? 1.f : 0.f,step);
        corner = lerp(corner, clamp(target.cutoff),step);
        resonance = lerp(resonance, clamp(target.resonance),step);
        amount = lerp(amount, clamp(target.sweep),step);
        const float expression = .68f*(pressure-.5f) + .60f*(slide-.5f) + 1.25f*lean;
        const float octaves = 8.3f*corner + 8*(amount-.5f)*transient + expression
                            + (target.target == 0 ? 2.8f*smooth : 0);
        float hz = clamp(48 * std::exp2(octaves), 24, .41f*rate);
        sv = Coeff(hz,rate,1.49f - 1.22f*resonance);
        const float g = std::tan(pi*hz/rate);
        ladderG = g / (1+g);
        feedback = 3.76f * resonance;
    }

    float filter(float input, Side& s) {
        const float diff = input - s.low;
        const float b = sv.a1*s.band + sv.a2*diff;
        const float l = s.low + sv.a2*s.band + sv.a3*diff;
        s.band = 2*b - s.band;
        s.low = 2*l - s.low;
        const float notch = input - sv.k*b;
        const float compensated = 1.f - .33f*resonance*resonance;
        float result = weights[0]*input + weights[5]*notch + weights[3]*b*(sv.k+.38f)
                     + compensated*(weights[1]*l + weights[4]*(notch-l));
        // Four TPT stages with zero-delay feedback and a soft input limit.
        // Fade between old/new topology so a sounding chord never resets.
        if (weights[2] > .00001f) {
            const float g = ladderG, g2 = g*g;
            const auto& z = s.pole;
            const float history = (1-g)*(((z[0]*g+z[1])*g+z[2])*g+z[3]);
            float x = (input*(1+.42f*feedback) - feedback*history) / (1 + feedback*g2*g2);
            x = 2*sat(.5f*x);
            for (auto& state : s.pole) {
                float v = g*(x-state);
                x = v + state;
                state += 2*v;
            }
            result += weights[2]*x;
        }
        return result;
    }
    Stereo process(Stereo x) {
        return active ? Stereo{filter(x.l,left),filter(x.r,right)} : x;
    }
};

} // namespace rs
