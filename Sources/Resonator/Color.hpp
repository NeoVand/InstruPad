#pragma once
#include "Signals.hpp"
#include "Articulation.hpp"

namespace rs {

// A causal harmonic bank for one touch, running in the same pitch domain as
// the source. Each partial measures the in-phase and quadrature components of
// the original sound. Reusing their phases keeps the attack, bow movement,
// unison beating and expressive bends when replacing the amplitude spectrum.
// There is no FFT window, lookahead or model evaluation on the audio thread.
class Color {
    struct Partial {
        float real = 0, imag = 0, r2 = 0, i2 = 0;
        float a = 0, b = 0, da = 0, db = 0;
    };
    std::array<Partial,8> partials{};
    RSColor target{};
    float phase = 0, tracker = 0, power = 0, powerFollow = 0;
    float reference = 0, replacement = 0, drySide = 1, spreadWidth = 0;
    float chest = 0, chestFollow = 0, warmth = 0;
    float grit = 0, drive = 0, driveGain = 0, airLevel = 0;
    float whistle = 0, hiss = 0, breath = 0, airLow = 0, airHigh = 0;
    uint32_t rng = 1;
public:
    RSColor c{};
    bool active = false;

    void set(RSColor color, bool atStrike) {
        // Already smoothed per contact, and independent of spectral bypass.
        c.manual = color.manual;
        c.bodyLayer = color.bodyLayer;
        c.airLayer = color.airLayer;
        target.aftertouch = color.aftertouch;
        if (!active && color.mix == 0) return;
        target = color;
        if (atStrike || !active) {
            float pressure = c.aftertouch;
            c = color;
            c.aftertouch = pressure;
            if (!atStrike) c.mix = 0;
        }
        active = true;
    }
    void follow(float k, bool held) {
        // Pressure works even in spectral bypass. Keep its own smooth
        // trajectory through a change in neural depth and freeze at lift.
        if (held && c.aftertouch != target.aftertouch) {
            c.aftertouch = lerp(c.aftertouch, target.aftertouch, k);
            if (std::abs(c.aftertouch - target.aftertouch) < .00001f) c.aftertouch = target.aftertouch;
        }
        if (!active) return;
        c.mix = lerp(c.mix, target.mix, k);
        if (target.mix == 0 && c.mix < .0001f) {
            c.mix = 0;
            active = false;
            return;
        }
        c.energy = lerp(c.energy, target.energy, k);
        c.focus = lerp(c.focus, target.focus, k);
        c.grain = lerp(c.grain, target.grain, k);
        c.air = lerp(c.air, target.air, k);
        c.width = lerp(c.width, target.width, k);
        c.vibrato = lerp(c.vibrato, target.vibrato, k);
        c.body = lerp(c.body, target.body, k);
        c.h1 = lerp(c.h1, target.h1, k);
        c.h2 = lerp(c.h2, target.h2, k);
        c.h3 = lerp(c.h3, target.h3, k);
        c.h4 = lerp(c.h4, target.h4, k);
        c.h5 = lerp(c.h5, target.h5, k);
        c.h6 = lerp(c.h6, target.h6, k);
        c.h7 = lerp(c.h7, target.h7, k);
        c.h8 = lerp(c.h8, target.h8, k);
        c.bloom = lerp(c.bloom, held ? target.bloom : 0, held ? k : .064f*k);
        c.speed = lerp(c.speed, held ? target.speed : 0, held ? k : .21f*k);
        c.tremolo = lerp(c.tremolo, held ? target.tremolo : 0, held ? k : .20f*k);
        // Half the usual smoothing time for the gesture waveform (~3.5 ms).
        c.pulse = lerp(c.pulse, target.pulse, k * (2-k));
        // Follow the contact oscillator on the same 7 ms time base as the
        // spectrum. Freeze the tail at lift, including a quiet pulse trough.
        if (held) {
            auto followMotion = [k](float current, float aim) {
                return aim == 0 && std::abs(current) < .00001f ? 0.f : lerp(current, aim, k);
            };
            c.motionTone = followMotion(c.motionTone, target.motionTone);
            c.motionPan = followMotion(c.motionPan, target.motionPan);
            c.motionPulse = followMotion(c.motionPulse, target.motionPulse);
        }
    }

    // Recalculate the target vector at control rate (<=16 frames). Interpolate
    // the Cartesian coefficients, never the wrapped phase angles.
    void prepare(const Articulation& art, float hz, float rate, float trim, int patch, float transient, float click,
                 float gate, bool sampled, int frames, uint32_t seed, bool attack) {
        reference = .265f / trim;
        if (attack) {
            rng = seed | 1;
            power = sampled ? 0 : reference * reference;
        }
        auto pole = [rate](float freq) { return 1 - std::exp(-tau * freq / rate); };
        tracker = pole(clamp(.19f * hz, 8, 67));
        powerFollow = pole(21);
        chestFollow = pole(std::min(1350.f, 185 + 1.19f*hz));
        airLow = pole(690 + 840*c.focus);
        airHigh = pole(3400 + 3200*c.focus);
        warmth = .65f * (c.body - .5f);
        // Grain rises with force and motion. Keep that articulation gentle
        // on full strokes so even a wide, bright chord retains a clean core.
        grit = c.grain * .24f;
        drive = (.345f + .145f * c.grain * c.grain) / reference;
        driveGain = (1 + .11f * c.grain) / drive;
        // Dry stereo beating already carries the width of ensemble patches.
        // Let the pitched partials supply most of the extra width on bloom.
        drySide = .68f + .59f * c.width;
        spreadWidth = c.width;
        if (art.glow > 0) {
            drySide += .07f * art.glow;
            spreadWidth += (.53f - .28f * c.width) * art.glow;
        }

        // Levels follow the real instrument envelope. Avoid pre-echo on a
        // recording whose reed or string takes a few milliseconds to start.
        float sourceLevel = std::sqrt(power) / reference;
        float contour = sampled ? clamp(sourceLevel, 0, 1.45f)
                                : lerp(gate, clamp(sourceLevel, .18f, 1.5f), .35f);
        airLevel = reference * contour * c.air * (.26f + .74f*c.air) *
                   (.10f + .10f * transient + .20f * click);

        float h[] = {c.h1,c.h2,c.h3,c.h4,c.h5,c.h6,c.h7,c.h8};
        art.resonate(h, c.focus);
        art.sweep(h);
        art.press(h);
        float norm = 0;
        for (int i=0; i<8; ++i) {
            float frequency = (i+1) * hz / rate;
            float tilt = (i / 7.f) * (c.focus - .68f + .3f * transient);
            h[i] *= (1 + tilt) * clamp((.458f - frequency) * 10);
            norm += h[i] * h[i];
        }
        float scale = 1.4142f * contour * reference / std::sqrt(.005f + norm);
        // Leave room for the independent attack of a hammer, tine or pluck.
        // The spectral layer blooms underneath as that transient decays.
        bool struck = patch == 2 || patch == 3 || patch == 5 || patch == 10;
        float amount = struck ? .43f - .31f * transient : .49f;
        if (sampled) amount = .36f - .13f * transient;
        // Leave the felt hammer and inharmonic string beating intact.
        if (patch == 17) amount = .20f - .16f * transient;
        // Keep the engine's fingerprint through a pressure swell.
        if (patch >= 25) amount *= patch == 26 ? .39f : .55f;
        amount += .12f * art.glow;
        replacement = amount * clamp(norm * 5);

        // A weak fixed phase prior keeps absent harmonics playable. Different
        // initial phases spread peaks over a period instead of stacking them.
        static constexpr float startS[] = {1, .60f,-.80f,0, .80f,-1,.60f,0};
        static constexpr float startC[] = {0,-.80f, .60f,1,-.60f, 0,.80f,-1};
        float floor = .043f * reference;
        for (int i=0; i<8; ++i) {
            auto& p = partials[i];
            float x = p.r2 + floor * startS[i], y = p.i2 + floor * startC[i];
            float weight = scale * h[i] / std::sqrt(x*x + y*y + .18f * floor*floor);
            p.da = (weight*x - p.a) / frames;
            p.db = (weight*y - p.b) / frames;
        }
    }

    Stereo process(Stereo dry, const SineTable& sine, float step) {
        float mid = .5f * (dry.l + dry.r);
        float side = .5f * (dry.l - dry.r);
        power = lerp(power, mid*mid + side*side, powerFollow);
        float u = sine(phase), v = sine(phase + .25f);
        phase = wrap(phase + step);
        float s = u, t = v, rebuilt = 0, spread = 0;
        static constexpr float width[] = {.14f,-.47f,.56f,-.61f,.64f,-.68f,.72f,-.73f};
        for (int i=0; i<8; ++i) {
            auto& p = partials[i];
            p.real = lerp(p.real, mid*s, tracker);
            p.imag = lerp(p.imag, mid*t, tracker);
            p.r2 = lerp(p.r2, p.real, tracker);
            p.i2 = lerp(p.i2, p.imag, tracker);
            p.a += p.da;
            p.b += p.db;
            rebuilt += p.a*s + p.b*t;
            spread += width[i] * (p.a*t - p.b*s);
            // The analytic oscillator advances by one harmonic, with no
            // independent drift or detuning in the learned partials.
            float next = s*v + t*u;
            t = t*v - s*u;
            s = next;
        }

        float colored = mid * (1 - .82f*replacement) + rebuilt * replacement;
        chest = lerp(chest, colored, chestFollow);
        colored += warmth * (1.55f*chest - .68f*colored);
        colored = lerp(colored, driveGain * sat(colored * drive), grit);

        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5;
        float noise = static_cast<int32_t>(rng) * (1.f / 2147483648.f);
        hiss = lerp(hiss, noise, airHigh);
        breath = lerp(breath, hiss, airHigh);
        whistle = lerp(whistle, breath, airLow);
        float air = (breath - whistle) * airLevel;
        float stereo = side*drySide + spreadWidth * (spread*replacement + .3f*air);
        colored += air;
        return {lerp(dry.l, colored + stereo, c.mix), lerp(dry.r, colored - stereo, c.mix)};
    }
};
} // namespace rs
