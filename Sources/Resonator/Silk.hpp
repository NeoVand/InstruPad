#pragma once
#include "Signals.hpp"
#include "Articulation.hpp"

namespace rs {

// A plucked, stiff string that can be kept in motion by bowing. The two
// transverse polarizations radiate differently through the bridge. Compute
// their slow beating and dispersion as complex envelopes, so both follow
// even a fast pitch bend from the same sample-accurate fundamental.
class Silk {
    // Broad resonances of the soundbox stay in place while the string
    // slides past them. Normalize the pluck and the bow independently.
    static float radiation(float f) {
        auto body = [f](float center, float width) {
            float z = (f - center)/width;
            return 1.f / (1 + z*z);
        };
        return .40f + .38f*body(174, 34) + .48f*body(312, 72) + .26f*body(715, 110)
                + .55f*body(1330, 120) + .73f*body(2590, 430) + .37f*body(4360, 220);
    }
    struct Mode {
        float struck = 0, decay = 1, stretch = 0, split = 0;
        Stereo s, c, ds, dc;
    };
    std::array<Mode,16> modes{};
    float phase = 0, bow = 0, onset = 0;
    float contact = 0, dContact = 0, noiseGain = 0;
    SVF wood, rasp;
    Coeff body{200, 48000, .3f}, bridge{2200, 48000, .65f};

    void pluck(const SineTable& sin, float hz, float rate, float strength, float place) {
        // The pluck point leaves nodes in the attack spectrum. Softer
        // fingertips roll off the short wavelengths first.
        float norm = 0;
        for (int i=0; i<int(modes.size()); ++i) {
            float n = i+1, f = hz*n;
            float softness = f / (940 + 3700*strength);
            float slope = .38f*n + .62f*std::sqrt(n);
            auto& m = modes[i];
            m.struck = radiation(f)*sin(.5f*n*place) / (slope*(1 + softness*softness));
            norm += m.struck*m.struck;
        }
        float gain = (.82f + .19f*strength) / std::sqrt(norm + .00001f);
        for (auto& m : modes) m.struck *= gain;
        noiseGain = std::sqrt(rate/48000.f);
        body = Coeff(254, rate, .074f);
        bridge = Coeff(1660 + 940*strength, rate, .63f);
    }

public:
    void prepare(const RSColor& c, const Articulation& art, const SineTable& sin, int count, float rate,
                 float hz, float shade, float transient, float velocity, float swirl, float drift, bool start) {
        float dt = count/rate;
        onset += dt;
        float focus = lerp(shade, c.focus, .36f*c.mix);
        float width = lerp(.58f, c.width, c.mix);
        float strength = .54f*velocity + .46f*focus;
        if (start) {
            float place = .312f - .173f*strength + .035f*swirl;
            pluck(sin, hz, rate, strength, place);
        }
        // Friction takes over as the fingertip leans or moves. A short
        // memory keeps the string ringing through a change of direction.
        float target = clamp(.78f*art.aftertouch + .59f*art.speed + .37f*art.bloom);
        bow = lerp(bow, target, 1 - std::exp(-dt/(target > bow ? .030f : .115f)));
        float learned[] = {c.h1,c.h2,c.h3,c.h4,c.h5,c.h6,c.h7,c.h8};
        float h[8];
        for (int i=0; i<8; ++i)
            h[i] = lerp(1.f/(i+1), learned[i], c.mix*(.22f + .43f*bow));
        art.press(h);
        art.sweep(h);
        float norm = 0;
        for (int i=0; i<8; ++i) {
            float f = (i+1)*hz;
            float tilt = f / (1800 + 2600*focus);
            h[i] *= (.19f + radiation(f)) / (1 + tilt*tilt);
            norm += h[i]*h[i];
        }
        float sustain = (.122f + .084f*focus + .326f*bow) / std::sqrt(.001f + norm);

        // Higher modes lose energy to bending stiffness and the bridge more
        // quickly. The sustained bow gradually synchronizes those modes.
        float stiffness = .00011f * (1 - .97f*bow);
        for (int i=0; i<int(modes.size()); ++i) {
            auto& m = modes[i];
            float n = i+1, f = n*hz;
            float loss = .63f + .00073f*f + .0000015f*f*f + .067f*n*n;
            m.decay = m.decay < .000001f ? 0 : m.decay * std::exp(-dt*loss);
            float free = m.decay * (1 - .63f*bow);
            float driven = i < 8 ? sustain*h[i] : bow*bow*.135f/n;
            float attack = clamp(onset*(48.f + .06f*f + 14.f*n));
            float stretch = std::min(120.f, stiffness*(n*n-1)*f);
            float guard = clamp((.46f - (f+stretch)/rate)*12);
            float level = attack*(2-attack)*lerp(driven, m.struck, free)*guard;
            float split = std::min(7.f, .0032f*f) * (1 + .23f*sin(.35f*n + drift));
            m.stretch = wrap(m.stretch + dt*stretch);
            m.split = wrap(m.split + dt*split);
            float axis = (i&1) ? -1.f : 1.f;
            float spread = (.09f + .23f*width) * axis * (i == 0 ? .47f : 1);
            float angle = m.stretch + .034f*sin(.37f*n) - .035f*transient*transient*transient*n
                        + (i == 0 ? .046f : .21f)*sin(.22f*n + drift);
            float second = angle + axis*m.split + .17f;
            float mix = i == 0 ? .16f : .34f;
            auto pair = [&](float turn) {
                float a = sin(angle + turn)*(1-mix), b = sin(second + turn)*mix;
                float mid = level*(a+b), side = level*spread*(a-2*b);
                return Stereo{mid+side, mid-side};
            };
            m.ds = (pair(.25f) + m.s * -1) * (1.f/count);
            m.dc = (pair(0) + m.c * -1) * (1.f/count);
        }
        float hit = transient*transient;
        float force = hit*hit*(.72f + .68f*strength) + bow*(.116f + .098f*c.grain*c.mix);
        dContact = (force-contact)/count;
    }

    Stereo process(const SineTable& sin, float step, float noise) {
        float u = sin(phase), v = sin(phase+.25f);
        phase = wrap(phase + step);
        float s = u, c = v;
        Stereo sound;
        for (auto& m : modes) {
            m.s = m.s + m.ds;
            m.c = m.c + m.dc;
            sound = sound + m.s*s + m.c*c;
            float next = s*v + c*u;
            c = c*v - s*u;
            s = next;
        }
        contact += dContact;
        float excitation = (noise*noiseGain + .056f*(sound.l + sound.r))*contact;
        float tap = wood.process<true>(excitation, body);
        float rub = rasp.process<true>(excitation, bridge);
        return sound + mono(2.38f*tap + .52f*rub);
    }
};
} // namespace rs
