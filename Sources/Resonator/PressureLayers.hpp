#pragma once
#include "Signals.hpp"

namespace rs {

// Two continuous resonances attached to an existing voice. Both share its
// instantaneous pitch, expression and pan, but sustain independently after
// a tine or mallet has decayed. Never allocate or retrigger another voice.
struct PressureLayers {
    float phase = 0, body = 0, air = 0, db = 0, da = 0;
    bool sounding() const { return body > 0 || air > 0; }

    bool prepare(const RSColor& c, int patch, float transient, bool held, float seconds, int frames) {
        float warm = c.bodyLayer, high = c.airLayer;
        // After a hammer or plectrum lets go, continuous pressure can
        // sustain its resonance without starting a second attack. Keep
        // space for each click stage and never exceed its full travel.
        if (c.aftertouch > 0 && (patch == 2 || patch == 3 || patch == 5 || patch == 10)) {
            float lean = c.aftertouch * (1 - transient);
            warm += (1 - warm) * .56f * lean;
            high += (1 - high) * .42f * lean * c.aftertouch;
        }
        if (!sounding() && (!held || (warm == 0 && high == 0))) return false;
        auto ramp = [&](float& x, float to, float rise, float fall) {
            if (!held) to = 0;
            if (to == 0 && x < .00001f) x = 0;
            float change = 1 - std::exp(-seconds / (x < to ? rise : fall));
            return (to - x) * change / frames;
        };
        db = ramp(body, warm, .018f, .043f);
        da = ramp(air, high, .029f, .054f);
        return true;
    }

    Stereo next(const SineTable& sin, int patch, float step, float shade, float swirl) {
        body += db;
        air += da;
        float p = phase;
        phase = wrap(p + step);
        // Octave weight and balance of odd vs. even upper modes. Follow the
        // native voice's character, from woody bars to reeds and blown air.
        struct Voicing { float octave, odd; };
        constexpr static Voicing voice[] = {
            {.34f,.40f}, {.50f,.22f}, {.24f,.36f}, {.44f,.61f}, // Halo through Koto
            {.30f,.49f}, {.19f,.16f}, {.41f,.64f}, {.55f,.52f}, // Drift through Nova
            {.15f,.70f}, {.48f,.72f}, {.63f,.23f}, {.26f,.39f}, // Low Tide through Bloom
            {.39f,.65f}, {.48f,.57f}, {.26f,.68f}, {.21f,.24f}, // Acoustic
            {.43f,.46f}                                         // Undertow
        };
        const auto& v = voice[patch];
        auto partial = [&](int n, float offset) {
            return sin(p*n + offset) * clamp((.48f - step*n) * 9);
        };
        float spread = .04f*swirl;
        float octave = partial(2, .10f + spread);
        float warm = (1 - .45f*v.octave)*partial(1, .21f) + v.octave*octave;
        float upper = v.odd*partial(3, .37f - spread) + (1-v.odd)*partial(4, .21f + spread);
        float sheen = (.15f + .23f*shade)*partial(6, .22f - spread);
        float center = .125f*body*warm + .093f*air*(upper + .29f*octave + sheen);
        float side = .016f*body*partial(2, .35f + spread) + .029f*air*partial(4, .46f + spread);
        return {center + side, center - side};
    }
};

} // namespace rs
