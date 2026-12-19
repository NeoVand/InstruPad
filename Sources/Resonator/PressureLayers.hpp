#pragma once
#include "Signals.hpp"
#include "Legato.hpp"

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
        if (c.aftertouch > 0 && (patch == 2 || patch == 3 || patch == 5 || patch == 10 || patch == 26)) {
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
            {.43f,.46f}, {.31f,.30f}, {.34f,.43f}               // Undertow, Upright, Silk
        };
        static constexpr Voicing synth[] = {
            {.37f,.52f}, {.23f,.41f}, {.47f,.65f}, {.59f,.35f}, {.48f,.57f},
            {.37f,.56f}, {.53f,.61f}, {.32f,.73f}, {.31f,.39f}
        };
        const auto& v = patch >= 25 && patch < 25 + int(std::size(synth)) ? synth[patch-25]
                         : voice[patch >= 0 && patch < int(std::size(voice)) ? patch : 0];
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

// The physical switch starts a section in its own register. Heads belong
// to this touch (no global note IDs or extra slots in the polyphony pool).
// A held chord change crossfades between two players at fixed pitches. A
// pull bends the soloist against them, like bending over a held accompaniment.
class Section {
    struct Head {
        Legato sample;
        float step = 0, phase = 0, companion = 0, low = 0, filter = 0;
        float attack = 0, loss = 0;
        void start(int patch, float note, float rate, const std::vector<Sample>& all, bool accent) {
            *this = Head{};
            sample.start(patch, note, all);
            float hz = 440.f * std::exp2((note - 69.f) / 12);
            step = std::min(.41f, hz / rate);
            filter = 1 - std::exp(-tau * (patch == 14 ? 1050.f : 2600.f) / rate);
            attack = accent ? 1 : 0;
            loss = decay(patch == 14 ? .135f : .210f, rate);
        }

        Stereo read(const SineTable& sin, bool upper, float color) {
            // A second vibrating string just off the recording, and a
            // struck glass overtone at the start of a deep accent. The
            // same oscillators can carry a missing or unavailable bank.
            phase = wrap(phase + step);
            companion = wrap(companion + step*(upper ? 1.0017f : .9978f));
            float a = sin(phase), b = sin(companion + .19f);
            float octave = sin(2*companion + .08f)*clamp((.46f-2*step)*12);
            float ring = sin(3*phase + .29f)*clamp((.46f-3*step)*12);
            float x = sample ? sample.read(step) : .19f*a + .09f*octave;
            low = lerp(low, x, filter);
            float main = low + (x-low)*(.08f + .21f*color);
            float center, side;
            if (upper) {
                center = 1.04f*main + .052f*b + attack*(.14f*a + .084f*octave + .051f*ring);
                side = -.13f*center + .034f*b - .019f*octave;
            } else {
                center = 1.32f*main + .091f*b + (.028f + .043f*attack)*octave;
                side = .12f*center - .055f*b + .017f*octave;
            }
            attack *= loss;
            return {center - side, center + side};
        }
    };

    struct Part {
        Head head, previous;
        float pitch = 0, wanted = 0, target = 0, level = 0, delta = 0;
        float fade = 0, fadeBy = 0, minimum = 0, accent = 0;
        bool fresh = false;
        bool sounding() const { return target > 0 || level > 0 || minimum > 0; }

        void set(float note, float gain, bool upper) {
            // Latch even a complete click between successive callbacks.
            if (gain > 0) {
                wanted = note;
                if (target == 0) {
                    minimum = upper ? .045f : .031f;
                    accent = gain;
                    fresh = true;
                }
            }
            target = gain;
        }

        void prepare(bool upper, bool held, float rate, int count, const std::vector<Sample>& all) {
            float dt = count / rate;
            if (!held) minimum = target = 0;
            float aim = minimum > 0 ? std::max(accent,target) : target;
            minimum = std::max(0.f, minimum - dt);
            if (aim > 0 && (wanted != pitch || fresh) && fade <= 0) {
                if (level > .0001f) {
                    previous = head;
                    fade = 1;
                    fadeBy = 1.f / ((fresh ? .012f : .032f)*rate);
                }
                pitch = wanted;
                head.start(upper ? 15 : 14, pitch, rate, all, fresh);
                fresh = false;
            }
            if (aim == 0 && level < .00001f) {
                level = fade = delta = 0;
                return;
            }
            float time = aim > level ? (upper ? .014f : .029f) : (upper ? .095f : .099f);
            delta = (aim - level) * (1 - std::exp(-dt / time)) / count;
        }

        Stereo read(const SineTable& sin, bool upper, float color) {
            level += delta;
            Stereo x = head.read(sin, upper, color);
            if (fade > 0) {
                float t = fade*fade*(3 - 2*fade);
                x = x*(1-t) + previous.read(sin,upper,color)*t;
                fade -= fadeBy;
            }
            return x*level;
        }
    };
    Part bow, wind;
    bool lower = false, upper = false;
public:
    bool sounding() const { return bow.sounding() || wind.sounding(); }
    void set(const RSColor& c) {
        bow.set(c.bowPitch, c.bowPitch > 0 ? c.bodyLayer : 0, false);
        wind.set(c.windPitch, c.windPitch > 0 ? c.airLayer : 0, true);
    }

    bool prepare(bool held, float rate, int count, const std::vector<Sample>& all) {
        if (bow.sounding()) bow.prepare(false, held, rate, count, all);
        if (wind.sounding()) wind.prepare(true, held, rate, count, all);
        lower = bow.sounding();
        upper = wind.sounding();
        return lower || upper;
    }

    // Rebalance the lead gently as the section grows. Don't duck a dry
    // note just because its player clicked with the section faders at zero.
    float solo() const { return 1 - .21f*bow.level - .16f*wind.level; }
    Stereo read(const SineTable& sin, float color) {
        Stereo result;
        if (lower) result = bow.read(sin, false, color)*.52f;
        if (upper) result = result + wind.read(sin, true, color)*.71f;
        return result;
    }
};

} // namespace rs
