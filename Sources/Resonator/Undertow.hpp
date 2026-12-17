#pragma once
#include "Signals.hpp"
#include "Articulation.hpp"

namespace rs {

// Direct additive voice. At full depth the eight model outputs are the
// oscillator amplitudes, plus sympathetic modes on sustained strokes. Stereo
// space and motion come from rotating the phases, without extra pitched layers.
class Undertow {
    struct Partial {
        Stereo sine, cosine, ds, dc;
        float previous = 0;
    };
    std::array<Partial,8> partials{};
    float phase = 0, tide = 0, motion = 0;
    float air = 0, airStep = 0, airWidth = 0, high = 0, mid = 0, low = 0, highRate = 0, lowRate = 0;
public:
    void prepare(const RSColor& c, const Articulation& art, const SineTable& sin, int frames, float rate,
                 float hz, float shade, float transient, float velocity, float swirl,
                 float drift, bool strike) {
        // A soft keyboard spectrum shares the same oscillator phases. Sweeping
        // the depth to zero or back never starts another note or resets phase.
        float soft[] = {1, .13f + .23f*shade, .10f + .19f*shade, .055f,
                        .055f + .12f*transient, .025f, .033f*shade, .012f};
        float h[] = {c.h1,c.h2,c.h3,c.h4,c.h5,c.h6,c.h7,c.h8};
        art.resonate(h, c.focus);
        // A long lean gradually brings out a second, higher register. Trade
        // energy between the octave, double octave and upper fifth as the
        // sound opens. All three remain locked to the finger's fundamental.
        // The same normalization and Nyquist taper below keep peaks bounded.
        float crest = clamp((art.bloom - .43f) / .46f);
        crest *= crest * (3 - 2*crest);
        if (crest > 0) {
            float roll = .5f + .5f*sin(2*tide + .16f*art.speed);
            float shimmer = crest * (.64f*h[0] + .36f*h[1]);
            // Keep quietly excited lower modes intact on near-sine spectra.
            h[1] -= .36f * crest * std::max(0.f, h[1] - .22f*h[0]);
            h[2] -= .42f * crest * std::max(0.f, h[2] - .22f*h[0]);
            h[3] += shimmer * (.14f + .36f*roll);
            h[5] += shimmer * (.08f + .25f*(1-roll));
            h[7] += shimmer * (.045f + .12f*c.focus);
        }
        art.sweep(h);
        for (int i=0; i<8; ++i) h[i] = lerp(soft[i], h[i], c.mix);
        art.press(h);
        float dt = frames / rate;
        float norm = 0, change = 0;
        for (int i=0; i<8; ++i) {
            h[i] *= clamp((.461f - (i+1)*hz/rate)*10);
            change += std::abs(h[i] - partials[i].previous);
            partials[i].previous = h[i];
            norm += h[i]*h[i];
        }
        // Rapidly changing spectra excite a short wash of filtered air.
        if (strike) { tide = drift; motion = velocity; }
        else {
            float speed = clamp(change * .038f / dt);
            motion = lerp(motion, speed, 1 - decay(speed > motion ? .007f : .093f, 1/dt));
        }
        float energy = lerp(velocity, c.energy, c.mix);
        float width = lerp(.49f, std::sqrt(c.width), c.mix);
        if (art.glow > 0) width += (.49f - .29f*width) * art.glow;
        float grain = lerp(.07f, c.grain, c.mix);
        float focus = lerp(shade, c.focus, c.mix);
        float warmth = lerp(.75f, c.body, c.mix);
        tide = wrap(tide + dt * (.117f + .21f*energy + .34f*motion));
        float gain = (.94f + .12f*motion + .14f*(energy-.5f)) / std::sqrt(.0001f + norm);
        float spread = width * (.68f + .31f*motion + .20f*swirl);
        float current = motion*.037f + .019f + .029f*focus;
        static constexpr float rotation[] = {0,.17f,-.22f,.31f,-.09f,.39f,-.31f,.09f};
        for (int i=0; i<8; ++i) {
            float wave = sin(tide + .147f*i);
            float depth = i == 0 ? .25f : .79f + .030f*i;
            float center = rotation[i] * (1 - .36f*grain) +
                           depth * (current*wave + .055f*(warmth-.5f)*swirl);
            float side = ((i&1) ? -1 : 1) * std::min(.131f, spread * depth * (.124f + .036f*wave));
            float a = center + side, b = center - side;
            float magnitude = h[i] * gain;
            Stereo sine{sin(a+.25f)*magnitude, sin(b+.25f)*magnitude};
            Stereo cosine{sin(a)*magnitude, sin(b)*magnitude};
            auto& p = partials[i];
            p.ds = (sine + p.sine * -1) * (1.f / frames);
            p.dc = (cosine + p.cosine * -1) * (1.f / frames);
        }
        float breath = lerp(.035f, c.air, c.mix);
        // A fast LFO can keep motion near maximum for an entire phrase.
        // Preserve its pitched stereo motion while tucking the noise band
        // below the harmonics even at that sustained maximum.
        float wash = breath * (.032f + .097f*motion + .11f*transient + .058f*grain) * clamp(norm*10);
        airWidth = .64f * width;
        airStep = (wash - air) / frames;
        lowRate = 1 - std::exp(-tau * (420 + 970*warmth) / rate);
        highRate = 1 - std::exp(-tau * (2500 + 4100*focus) / rate);
    }

    Stereo process(const SineTable& sine, float step, float noise) {
        float u = sine(phase), v = sine(phase + .25f);
        phase = wrap(phase + step);
        float s = u, t = v;
        Stereo out;
        for (auto& p : partials) {
            p.sine = p.sine + p.ds;
            p.cosine = p.cosine + p.dc;
            out = out + p.sine*s + p.cosine*t;
            float next = s*v + t*u;
            t = t*v - s*u;
            s = next;
        }
        air += airStep;
        high = lerp(high, noise, highRate);
        mid = lerp(mid, high, highRate);
        low = lerp(low, mid, lowRate);
        float wave = (mid-low)*air;
        return {out.l + (.45f + airWidth)*wave, out.r + (.45f - airWidth)*wave};
    }
};
} // namespace rs
