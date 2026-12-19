#pragma once
#include "Signals.hpp"
#include "Color.hpp"
#include "Undertow.hpp"
#include "Silk.hpp"
#include "Coastal.hpp"
#include "SpectrumKeys.hpp"
#include "LayerShaper.hpp"
#include "Drums.hpp"
#include "PressureLayers.hpp"
#include "Legato.hpp"

namespace rs {

struct Patch {
    float attack, tail, sustain, decayTime, transientTime;
    float cutoff, damping, trim, vibrato;
};

// Time values are in seconds. A transient envelope, independent of level ADSR,
// excites the upper partials so a held note changes color as it settles.
constexpr Patch patches[] = {
//    atk     tail    sus   decay transient   Hz    k    trim   vib
    {.061f, .310f, .80f, .45f, .15f,  1750, 1.35f, .69f, .43f}, // Halo
    {.085f, .320f, .71f, .85f, .36f,  4300, 1.30f, .34f, .93f}, // Prism
    {.002f, .122f, .01f, 1.65f,.22f,  3800, 1.42f, .43f, .23f}, // Velvet
    {.002f, .141f, .00f, .66f, .18f,  5400, 1.22f, .40f, .57f}, // Koto
    {.195f, .420f, .84f, .58f, .35f,  1300, 1.51f, .61f, .33f}, // Drift
    {.001f, .133f, .00f, .36f, .050f, 7600, 1.20f, .51f, .12f}, // Marimba
    {.004f, .113f, .82f, .42f, .125f, 1850,  .88f, .58f, .20f}, // Pulse
    {.012f, .090f, .71f, .21f, .080f, 2300,  .85f, .47f, .92f}, // Nova
    {.004f, .054f, .72f, .21f, .100f,  760,  .89f, .43f, .17f}, // Low Tide
    {.028f, .107f, .72f, .25f, .099f, 1950, 1.08f, .48f, .70f}, // Ember
    {.002f, .284f, .00f, 1.20f,.33f,  6900, 1.23f, .40f, .23f}, // Celeste
    {.170f, .380f, .91f, .32f, .42f,  3500, 1.33f, .63f, .58f}, // Bloom
    {.006f, .058f, .97f, .31f, .12f,  5900, 1.36f,1.58f,1.24f}, // Sax
    {.007f, .092f, .96f, .46f, .24f,  6800, 1.42f,1.46f,1.21f}, // Violin
    {.009f, .135f, .93f, .44f, .34f,  6200, 1.38f,1.56f, .94f}, // Cello
    {.006f, .075f, .95f, .35f, .19f,  7900, 1.39f,1.52f,1.03f}, // Flute
    {.006f, .334f, .83f, .44f, .16f, 14000, 1.41f, .36f, .55f}, // Undertow
    {.003f, .157f, 1.0f, .53f, .23f,  3700, 1.44f,1.82f,    0}, // Upright, decay in recording
    {.003f, .182f, 1.0f, .61f, .18f,  5400, 1.39f, .48f, .31f}, // Silk
};

constexpr Patch editable[] = {
//    atk     tail    sus   decay transient   Hz    k    trim   vib
    {.009f, .155f, .78f, .45f, .17f, 4100, 1.23f, .51f, .39f}, // Twin Prism
    {.002f, .163f, .05f, 1.58f,.20f, 6800, 1.36f, .56f, .15f}, // EP
    {.006f, .121f, .94f, .32f, .13f, 6200, 1.42f, .51f, .22f}, // Organ
    {.023f, .247f, .83f, .74f, .36f, 6800, 1.36f, .57f, .42f}, // Wavetable
    {.066f, .294f, .88f, .52f, .36f, 6100, 1.38f, .52f, .69f}, // Axis
    {.013f, .194f, .81f, .52f, .16f, 4600, 1.31f, .49f, .45f}, // Dissolve
    {.005f, .114f, .65f, .27f, .18f, 5300, 1.16f, .51f, .54f}, // Hard sync
    {.006f, .169f, .78f, .35f, .19f, 4200, 1.32f, .49f, .55f}, // Simple
    {.076f, .370f, .95f, .62f, .41f, 6000, 1.34f, .56f, .32f}, // Bandpasser
};
inline bool isDrum(int id) { return id >= 19 && id <= 24; }
inline bool isEditable(int id) { return id >= 25 && id < 25 + int(std::size(editable)); }

struct Expression {
    float midi, force, slide, gain, pan;
    float touchLevel = -1; // Unset for typing keys and previously recorded notes.
};
struct Voice {
    bool active = false, held = false;
    bool restruck = false;
    bool patchChange = false;
    int id = 0, patch = 0;
    RSPart part = RSLead;
    Drums drums;
    Expression current{}, target{};
    float velocity = 0, age = 0;
    uint32_t noiseState = 1;
    float attack = 0, decayLevel = 1, release = 1, transient = 1, click = 1;
    float decayBy = 1, transientBy = 1, clickBy = 1;
    float step = 0, vibratoPhase = 0, driftPhase = 0, speed = 0;
    float phase[8]{};
    SVF lowL, lowR, formants[3];
    Color color;
    Undertow undertow;
    Silk silk;
    Coastal coastal;
    SpectrumKeys keys;
    LayerShaper shaper;
    PressureLayers layers;
    Section section;
    Stereo sectionAmp;
    bool sourceFinished = false;
    Stereo amp;
    Legato recording;
    float acousticLow = 0, acousticFollow = 0;
    float peak = 0;
    float strokeGain = 1;
    bool expressiveHold = false;
    float contactNoise = 0, noiseFollow = 0;
    float ringMix = -1; // Negative for ordinary releases and patch switches.
    int crossings = 0;

    void ring(float openness) {
        // Detach now so subsequent bends, pressure and lift affect only
        // the newly struck string, even on the same audio boundary.
        held = false;
        ringMix = openness * std::sqrt(openness);
    }

    void crossing(float pitch) {
        // Returning through the same string stops its previous vibration.
        // Keep at most seven open pitches behind a continuous sweep, then
        // damp the oldest smoothly before the shared voice pool fills.
        if (!restruck && (++crossings >= 8 || std::abs(target.midi - pitch) < .5f))
            restruck = true;
    }

    float stringTail(float natural, float knob) const {
        if (restruck) return .010f;
        // Preserve the shorter resonance of e.g. a reed or a muted bass.
        // Silk spans 350–600 ms at full opening, even at maximum Release.
        const float open = (.35f + .25f * knob) * (.5f + .5f * clamp(natural / .182f));
        return lerp(.035f, open, ringMix);
    }

    float noise() {
        uint32_t n = noiseState;
        n ^= n << 13; n ^= n >> 17; n ^= n << 5;
        noiseState = n;
        return static_cast<int32_t>(n) * (1.f / 2147483648.f);
    }

    float impact() {
        contactNoise = lerp(contactNoise, noise(), noiseFollow);
        return contactNoise;
    }

    void retarget(float midi, const std::vector<Sample>& all) {
        if (recording) recording.retarget(midi, all);
    }

    void express(RSColor c, bool strike) {
        section.set(c);
        // Old takes keep their original fundamental and upper partials.
        // Continuous aftertouch remains playable between physical clicks.
        if (c.bowPitch > 0 || c.windPitch > 0) c.bodyLayer = c.airLayer = 0;
        color.set(c, strike);
    }

    void start(int noteID, int number, Expression e, float strike, uint32_t seed,
               float rate, const std::vector<Sample>& all) {
        *this = Voice{};
        id = noteID; current = target = e; velocity = strike;
        if (isDrum(number)) {
            patch = number;
            active = held = true;
            drums.start(number, rate, strike, e.slide, seed);
            return;
        }
        patch = ((number >= 0 && number < int(std::size(patches))) || isEditable(number)) ? number : 15;
        active = held = true;
        noiseState = seed | 1;
        // Sample banks 16/17 belong to the forte sax and violin. Use
        // Velvet as a playable fallback if the upright bank is missing.
        if (patch == 17) {
            recording.start(18, e.midi, all);
            if (!recording) patch = 2;
        } else if (number >= 12 && number <= 15) {
            recording.start(number, e.midi, all);
        }
        if (recording) {
            // Break frequencies of the reed, bow, cello and air shelves.
            constexpr float edge[] = {1410, 2270, 860, 1960};
            float shelf = patch == 17 ? 1250 : edge[patch - 12];
            acousticFollow = 1 - std::exp(-tau * shelf / rate);
        }
        const Patch &p = isEditable(patch) ? editable[patch-25] : patches[patch];
        decayBy = decay(p.decayTime, rate);
        transientBy = decay(p.transientTime, rate);
        clickBy = decay(.012f, rate);
        noiseFollow = 1 - std::exp(-tau * 4900 / rate);

        vibratoPhase = wrap(noise());
        driftPhase = wrap(noise());
        speed = 5.33f + .37f * noise();
        step = 440 * std::exp2((e.midi - 69) / 12) / rate;
        // Independent free-running oscillators, but reset mallet partials at impact.
        if (patch == 0 || patch == 4 || patch == 7 || patch == 11)
            for (auto &q : phase) q = wrap(noise());
    }

    // All oscillators use turns. High partials roll off before the Nyquist limit.
    float ph(int i, float relative = 1.f) {
        float p = phase[i];
        phase[i] = wrap(p + step * relative);
        return p;
    }
    float roll(float ratio) const {
        return clamp((.48f - step * ratio) * 8.f);
    }
    float saw(int i, float relative = 1.f) {
        return ramp(ph(i,relative), step * relative);
    }

    Stereo source(const SineTable& sin, float shade, float swirl, float gate,
                  const std::array<Coeff, 3>& vowel) {
        const float hit = velocity * transient;
        const RSColor& prediction = color.c;
        if (recording) {
            float x = recording.read(step);
            const float lean = prediction.aftertouch;
            // Raise the recording's own reed, rosin or breath texture,
            // including on a note that began on the loudest sample.
            acousticLow = lerp(acousticLow, x, acousticFollow);
            return mono(x + lean * (.59f * (x - acousticLow) - .055f * x));
        }

        switch (patch) {
        case 0: { // Six-string ensemble. Pairwise contrary detuning retains the center.
            float a = saw(0), width = .0036f + .0025f * shade;
            float b = saw(1, 1 - width), c = saw(2, 1 + width);
            float d = saw(3, 1 + width * 1.72f), e = saw(4, 1 - width * 1.72f);
            float shimmer = sin(ph(5, 2.001f)) * (.08f + .22f * shade + .22f * hit) * roll(2);
            float body = sin(ph(6, 1.0008f)) * .34f + shimmer + .32f * a;
            return {body + .48f*b + .35f*d + .15f*c, body + .48f*c + .35f*e + .15f*b};
        }
        case 1: { // Bent glass with an airy, drifting fifth partial.
            float p = ph(0), index = (.017f + .088f * shade + .061f * hit) * roll(7);
            if (color.active) index *= 1 + prediction.mix * (1.4f * prediction.grain - .29f);
            float q = sin(ph(1, 3.0015f)) * index;
            float r = sin(ph(2, 5.003f)) * shade * .19f * roll(5);
            float s = sin(ph(3, 2.002f)) * (.23f + .10f * swirl) * roll(2);
            float body = .88f * sin(p + q) + r;
            return {body + s + .19f * sin(ph(4,.997f)),
                    body + .25f * sin(ph(5,2.004f)) * roll(2) + .19f * sin(ph(6,1.003f))};
        }
        case 2: { // Tine: nonlinear key strike, pickup growl, decaying metallic edge.
            float p = ph(0);
            float m = sin(ph(1, 1.001f)) * (.052f + .16f * hit) * shade * roll(4);
            float h = sin(ph(2, 6.98f)) * hit * (.070f + .09f * shade) * roll(10);
            if (color.active) {
                m *= 1 + prediction.mix * (prediction.grain - .28f);
                h *= 1 + prediction.mix * (.9f * prediction.energy - .31f);
            }
            float key = .85f * sin(p + m + h) + .24f * sin(ph(3,2.0014f)) * roll(2);
            key += .053f * click * velocity * impact();
            return {key * (1 - .10f * swirl), key * (1 + .10f * swirl)};
        }
        case 3: { // Plucked string: stretched partials with distinct decay lengths.
            float a = sin(ph(0));
            float b = sin(ph(1,2.0025f)) * .55f * roll(2);
            float c = sin(ph(2,3.009f)) * .52f * roll(3);
            float d = sin(ph(3,4.021f)) * .33f * roll(4);
            float e = sin(ph(4,6.068f)) * .29f * roll(6);
            float f = sin(ph(5,8.138f)) * .22f * roll(8);
            float edge = velocity * .14f * click * impact();
            if (color.active) {
                // Vary the virtual pluck point with the contact's weight.
                // A mode with a node at that point is only weakly excited.
                float position = .037f + .149f * prediction.body;
                auto node = [&](float harmonic) {
                    return lerp(1, 1.27f * std::abs(sin(harmonic * position)), prediction.mix);
                };
                b *= node(2); c *= node(3); d *= node(4); e *= node(6); f *= node(8);
                edge *= 1 + .45f * prediction.mix * (prediction.grain + prediction.energy);
            }
            float body = .73f*a + (b + c) * (.13f + .69f * transient) * (.4f + shade) + edge;
            float sparkle = shade * hit * (d + e + f);
            return {body + sparkle, body + .67f * sparkle + .17f * sin(ph(6,1.005f))};
        }
        case 4: { // Soft tape chorus with slow pulse width motion.
            if (part == RSDuet) {
                // A bowed glass choir. A stable core keeps the chord clear in
                // mono. The outer partials drift through each other in stereo.
                const float width = .0017f + .0008f * swirl;
                const float a = ph(0), b = ph(1, 1-width), c = ph(2, 1+width);
                const float breath = (.12f + .22f * shade) * (1 - .25f * transient);
                const float top = breath * (.48f + .28f * swirl) * roll(4);
                const float octave = breath * roll(2);
                const float third = (.074f + .14f * shade) * roll(3);
                const float glint = .062f * shade * roll(6);
                const float core = .44f * sin(a) + .12f * sin(2*a + .17f) * roll(2);
                const float halo = glint * sin(ph(7, 6.002f));
                const float left = .32f * sin(b) + octave * sin(ph(3, 1.997f))
                    + third * sin(3*b) + top * sin(ph(5, 4.006f));
                const float right = .32f * sin(c) + octave * sin(ph(4, 2.003f))
                    + third * sin(3*c) + top * sin(ph(6, 3.994f));
                return {core + left + halo, core + right - halo};
            }
            float w = .39f + .14f * swirl;
            float a = .37f * pulse(ph(0), step, w) + .23f * sin(ph(1,.9987f));
            float b = .26f * sin(ph(2,2.0009f)) * roll(2);
            float c = .13f * saw(3,1.006f) + .010f * impact();
            if (color.active) {
                float blend = prediction.mix * prediction.body;
                a = lerp(a, .56f * sin(phase[0]), blend);
                b *= 1 + blend * (.57f + .38f * swirl);
            }
            return {a + b + c + .39f * saw(4,.995f), a + b + c + .39f * saw(5,1.003f)};
        }
        case 5: { // Wooden bar with damped high modes and a short mallet pulse.
            float a = .91f * sin(ph(0));
            float b = .50f * sin(ph(1,4.012f)) * roll(4);
            float c = .29f * sin(ph(2,9.87f)) * roll(10);
            float d = .15f * sin(ph(3,14.75f)) * roll(15);
            if (color.active) {
                float hardness = 1 + prediction.mix * (prediction.energy + prediction.grain - .52f);
                c *= hardness; d *= hardness;
            }
            return mono(a + (.3f + shade) * hit * (b + c + d) + .13f * click * impact());
        }
        case 6: {
            float width = .37f + .11f * swirl;
            if (color.active) width += .31f * prediction.mix * (prediction.width - .5f);
            float a = pulse(ph(0), step, width);
            float b = sin(ph(1,2)) * .22f * shade * roll(2);
            return Stereo{.55f * a + b + .43f * saw(2, .996f),
                          .55f * a + b + .43f * saw(3,1.004f)} * gate;
        }
        case 7: {
            float body = .75f * saw(0) + .28f * pulse(ph(1, .999f), step, .26f + .1f * swirl);
            return {body + .61f * saw(2, .992f), body + .61f * saw(3,1.008f)};
        }
        case 8: {
            float a = sin(ph(0));
            float growl = pulse(ph(1, .9997f), step, .49f) * .25f;
            if (color.active) growl *= 1 + prediction.mix * (1.7f * prediction.grain - .5f);
            float b = saw(2,2) * roll(2) * (.25f + shade * .47f);
            return mono(sat(1.38f * a + growl + b) - .11f * saw(3));
        }
        case 9: {
            float a = saw(0) + .33f * sin(ph(1,2)) * roll(2);
            return {a + .49f * saw(2, .995f), a + .49f * saw(3,1.005f)};
        }
        case 10: { // Two offset bell modes beating against the fundamental.
            float index = hit * (.06f + .14f * shade) * roll(14);
            if (color.active) index *= 1 + prediction.mix * (.42f + .53f * prediction.focus);
            float a = .82f * sin(ph(0) + index * sin(ph(1,3.498f)));
            float b = .31f * sin(ph(2,2.001f)) * roll(2);
            float c = .44f * sin(ph(3,5.39f)) * roll(6) * shade * transient;
            return {a + b + c, a + .31f * sin(ph(4,2.006f)) * roll(2) + .7f * c};
        }
        default: { // Vowel bank, also used as a fallback reed if samples are absent.
            float a = saw(0), b = saw(1,.997f), c = saw(2,1.004f);
            float source = .52f*a + .26f*(b+c) + .038f * impact();
            float vowelBody = 1.60f * formants[0].process<true>(source, vowel[0])
                            + 1.27f * formants[1].process<true>(source, vowel[1])
                            +  .87f * formants[2].process<true>(source, vowel[2]);
            float body = vowelBody - .32f * sin(ph(3));
            return {body + .19f*b, body + .19f*c};
        }
        }
    }

    void render(float *l, float *r, int count, float rate, const SineTable& sin,
                const RSControls& controls, float beat, bool stealing = false,
                const std::vector<Sample>& bank = {}, double grid = 0) {
        const float trim = part == RSChord ? controls.chords : part == RSDuet ? controls.duet : 1.f;
        float seconds = count / rate;
        float pitchFollow = 1 - std::exp(-seconds / .0024f);
        const bool ambient = part == RSDuet && patch == 4;
        float follow = 1 - std::exp(-seconds / (ambient ? .165f : .007f));
        current.midi = lerp(current.midi, target.midi, pitchFollow);
        current.force = lerp(current.force, target.force, follow);
        current.slide = lerp(current.slide, target.slide, follow);
        current.gain = lerp(current.gain, target.gain, follow);
        current.pan = lerp(current.pan, target.pan, follow);

        if (isDrum(patch)) {
            // A drum has its own attack, pitch drop and decay. The lead's
            // attack and vibrato controls must never smear the groove.
            const float pan = .125f * (current.pan + 1);
            const float level = trim * current.gain * .99f;
            const Stereo aim{level * sin(.25f - pan), level * sin(pan)};
            const float tail = ringMix >= 0 ? stringTail(0, controls.release) : .017f;
            const float loss = held ? 1 : decay(stealing ? .00085f : tail, rate);
            Stereo delta{(aim.l - amp.l) / count, (aim.r - amp.r) / count};
            peak *= .98f;
            for (int i = 0; i < count; ++i) {
                const Stereo x = drums.next(sin);
                amp.l += delta.l;
                amp.r += delta.r;
                release *= loss;
                l[i] += x.l * amp.l * release;
                r[i] += x.r * amp.r * release;
                peak = std::max(peak, std::abs(x.l * amp.l * release));
            }
            age += seconds;
            if (release < 1e-4f || age > 1.4f) active = false;
            return;
        }
        const Patch &p = isEditable(patch) ? editable[patch-25] : patches[patch];
        color.follow(follow, held);
        // Remove bow pressure once the finger has gone past. The string
        // modes keep their original phase and evolve freely underneath.
        if (ringMix >= 0 && color.c.aftertouch > 0)
            color.c.aftertouch *= std::exp(-seconds / .065f);
        const RSColor& c = color.c;
        const bool layered = layers.prepare(c, patch, transient, held, seconds, count);
        const bool ensemble = section.sounding() && section.prepare(held, rate, count, bank);
        const Articulation art(c);
        const bool shaped = isEditable(patch) || shaper.active || shaper.target.filter ||
                            shaper.target.depth > 0 || shaper.gain != 1 || shaper.pan != 0;
        if (shaped)
            shaper.prepare(sin,shaper.target.depth > 0 ? noise() : 0.f,rate,count,controls.bpm,
                           transient,current.force,current.slide,c.aftertouch,age==0,grid);
        float shade = clamp(.56f * current.slide + .22f * current.force
                          + .44f * controls.tone - .151f);
        float swirl = sin(driftPhase);
        float vibrato = sin(vibratoPhase) * p.vibrato * controls.vibrato
                      * clamp(age * 4.2f) * (.21f + .41f * current.force);
        if (color.active) {
            shade = clamp(shade + c.mix * (.47f * (c.focus - .5f) +
                          .12f * (c.energy - .5f) - .08f * (c.body - .5f)));
            vibrato += .17f * c.mix * c.vibrato * clamp(age * 6) * sin(vibratoPhase);
        }
        // Shift oscillator balance, FM index and vowel formants without
        // adding vibrato, changing the velocity or retriggering a voice.
        if (c.aftertouch > 0 && !recording && patch != 16) {
            shade += (1 - shade) * c.aftertouch * (patch == 1 ? .80f : .39f);
        }
        vibrato *= 1 - c.manual;
        float bend = vibrato + (patch == 4 ? .069f : .011f) * swirl;
        if (patch == 16) bend = vibrato;
        if (ambient) bend = .014f * swirl;
        // Let the recording's strings beat naturally. Manual expression
        // remains in current.midi, independent of automatic pitch motion.
        if (patch == 17) bend = 0;
        if (patch == 9) bend -= .39f * transient * transient;
        if (patch == 3) bend += .21f * velocity * click;
        if (patch == 5) bend += .14f * click;

        float hz = 440.f * std::exp2((current.midi + bend - 69.f) / 12);
        float stepDelta = (std::min(.42f, hz / rate) - step) / count;
        if (recording) {
            float t = clamp((current.force - .24f) / .62f);
            if (color.active) t = clamp(t + .74f * c.mix * (c.energy - .5f));
            t += (1 - t) * .78f * c.aftertouch;
            if (patch == 17) {
                float weight = clamp(1.38f * (current.force - .28f) + .48f * velocity);
                t = weight * (.26f + .74f * transient);
            }
            recording.prepare(rate, age, step, target.midi, t, held);
        }
        float dynamic;
        if (current.touchLevel >= 0) {
            // Start directly at the requested level. Follow pressure on moves
            // through the same 7 ms smoothing and stereo ramp as other controls.
            // A piano string keeps ringing while the player unloads the
            // key. Keep the attack immediate and let the damper take over
            // at lift, even if the last pressure reading is almost silent.
            float weight = follow;
            if (patch == 17 && target.touchLevel < current.touchLevel)
                weight = held ? 1 - std::exp(-seconds / .145f) : 0;
            if (patch == 18 && target.touchLevel < current.touchLevel)
                weight = held ? 1 - std::exp(-seconds / .070f) : 0;
            current.touchLevel = lerp(current.touchLevel, target.touchLevel, weight);
            dynamic = 1.14f * current.touchLevel;
            if (patch == 18) {
                // More usable travel at everyday playing pressure. Keep the
                // quiet linear toe and full-pressure ceiling of the calibration.
                float x = current.touchLevel;
                dynamic *= 1 + .74f * (1-x) * x / (.09f + x);
            }
        } else {
            dynamic = (.24f + .89f * current.force) * (.45f + .65f * velocity);
        }
        if (color.active) dynamic *= 1 + .78f * c.mix * (c.energy - .5f);
        const float fallback = !recording && patch >= 12 && patch < 16 ? .38f : 1.f;
        dynamic *= fallback;
        float sustain = p.sustain;
        if (art.glow > 0 || art.depth > 0 || strokeGain != 1) {
            expressiveHold = true;
            // Interpolate via the voice's stereo gain ramp below. Releasing at
            // a trough cannot make the tail jump back to full volume.
            float stroke = art.tremolo(current.force);
            strokeGain = held ? stroke : std::min(strokeGain, stroke);
            float lift = art.bloom * (.17f + .46f * (1-clamp(dynamic)) + .08f*art.speed);
            dynamic *= (1 + lift + .055f*art.speed) * strokeGain;
            // Sustain a quiet resonating body after the original strike dies.
            sustain = std::max(p.sustain, art.bloom*(.34f + .09f*art.speed)
                                       + .14f*art.depth + .05f*art.speed);
        }

        // Ease the per-finger pulse from 0.56 to 1.15, crossing unity at
        // zero. The existing per-sample stereo ramp handles both targets.
        float pulse = c.mix * c.motionPulse;
        dynamic *= 1 + pulse * (.296f - .145f * pulse);
        float sweep = c.mix * c.motionPan;
        float positionPan = current.pan + .76f * (sweep - std::abs(sweep) * current.pan);
        if (shaped) {
            dynamic *= shaper.gain;
            positionPan += shaper.pan - std::abs(shaper.pan) * positionPan;
        }
        float pan = .125f * (1 + positionPan);
        float volume = trim * current.gain * p.trim * dynamic * 1.4142f;
        Stereo aim{volume * sin(.25f - pan), volume * sin(pan)};
        Stereo increment{(aim.l - amp.l) / count, (aim.r - amp.r) / count};
        Stereo sectionDelta;
        if (ensemble) {
            // The first physical click can arrive at the unchanged AppKit
            // contact level. Give the new part its own soft dynamic curve.
            float d = std::max(0.f,dynamic/fallback);
            float gain = trim * current.gain * 1.4142f * (.30f*d + .70f*std::sqrt(d));
            Stereo center{gain*sin(.25f-pan), gain*sin(pan)};
            sectionDelta = (center + sectionAmp * -1.f) * (1.f/count);
        } else sectionAmp = {};
        if (sourceFinished && !layered && !ensemble) {
            // Retain just the touch identity for a later click on a spent
            // pluck. Its original dry signal has reached its normal endpoint.
            active = held;
            step = std::min(.42f, hz / rate);
            amp = aim;
            age += seconds;
            return;
        }

        float gate = 1;
        float cutoff = p.cutoff * std::exp2(4.5f * (shade - .53f) + .60f * (controls.tone - .56f));
        if (patch == 6) {
            static constexpr float accents[] = {1, .39f, .61f, .9f, .34f, .96f, .68f, .40f};
            float phase = wrap(beat);
            float stroke = clamp(phase * 24) * (1 - phase) * (1 - phase);
            gate = .24f + .98f * std::max(accents[int(beat) & 7] * stroke, click);
            cutoff *= .40f + 1.55f * gate;
        }
        if (patch == 8 || patch == 7) cutoff *= .58f + 2.10f * transient * velocity;
        if (patch == 9) cutoff *= .25f + 4.1f * (1 - transient) * transient + .58f * (1 - transient);
        if (patch == 0 || patch == 4) cutoff *= 1 + .20f * swirl;
        if (patch == 16) cutoff = p.cutoff * std::exp2(5.f * (controls.tone - .56f));
        if (patch == 17) {
            cutoff *= .83f + .68f * velocity * velocity;
            cutoff = std::max(cutoff, (1650 + 2950 * velocity) * transient);
        }
        // Give the darker analog patches more filter travel. The shared
        // high-frequency shoulder below still limits extreme combinations.
        if (c.aftertouch > 0 && (patch == 0 || patch == 4 || (patch >= 6 && patch <= 9)))
            cutoff *= 1 + c.aftertouch * (patch == 8 ? 1.4f : .86f);
        float damping = p.damping;
        if (art.glow > 0) {
            cutoff *= 1 + 1.38f*art.glow;
            damping *= 1 - .13f*art.glow;
        }
        if (art.tone != 0) {
            // Move the upper edge of the original acoustic or oscillator
            // signal as well. Leave space around the fundamental on dips.
            float floor = std::min(cutoff, 2.5f * hz);
            cutoff = std::max(floor, cutoff * std::exp2(art.tone * (1.12f - .35f * art.tone)));
        }
        // A departing string loses its high harmonics before its body.
        if (ringMix >= 0) cutoff *= .46f + .54f * release;
        // Tone, pressure, speed and the LFO all open the same filter.
        // Give their combined sweep a smooth shoulder instead of parking
        // the filter near Nyquist for most of a bright moving note.
        float excess = std::max(0.f, cutoff - 4800.f);
        cutoff = std::min(cutoff, 4800.f) + excess / (1 + excess / 5800.f);
        Coeff tone(std::max(cutoff, hz * 1.34f), rate, damping);
        std::array<Coeff, 3> formant{tone,tone,tone};
        if (patch >= 11 && patch <= 15 && !recording) {
            formant[0] = Coeff(295 + 515 * shade, rate, .25f);
            formant[1] = Coeff(870 + 905 * shade, rate, .17f);
            formant[2] = Coeff(2350 + 500 * shade, rate, .12f);
        }

        const bool keyboard = patch >= 26 && patch <= 29;
        if (keyboard) {
            keys.prepare(patch, sin, step, shade, current.force, current.slide, c.aftertouch, art.speed,
                         velocity, transient, age, rate, driftPhase, shaper.knobs, count);
        } else if (isEditable(patch)) {
            coastal.prepare(patch, sin, shaper.knobs, step, rate, shade, c.aftertouch, art.speed,
                            transient*velocity, age, driftPhase, count);
        }
        float swell = std::max(0.f, controls.attack - .20f);
        float attackTime = p.attack * (.16f + 4.2f * controls.attack) + 1.55f * swell * swell;
        if (color.active) {
            // Retain long user-selected swells, shorten the natural attack
            // when a firm touch requests a crisp onset.
            attackTime -= p.attack * (.16f + 4.2f * controls.attack)
                        * c.mix * (.22f + .69f * c.energy);
        }
        if (patch == 16) {
            undertow.prepare(c, art, sin, count, rate, hz, shade, transient, velocity,
                             swirl, driftPhase, age == 0);
        } else if (patch == 18) {
            silk.prepare(c, art, sin, count, rate, hz, shade, transient, velocity,
                         swirl, driftPhase, age == 0);
        } else if (color.active) {
            color.prepare(art, hz, rate, p.trim, patch, transient, click, gate,
                          bool(recording), count, noiseState, age == 0);
        }
        // A new timbre on a held note fades in over the outgoing voice's
        // short release, even for slow swells and near-instant plucks.
        if (ambient) attackTime = .47f;
        if (patchChange) attackTime = .023f;
        float attackStep = 1.f / std::max(32.f, attackTime * rate);
        float tailTime = p.tail * std::exp2((controls.release - .42f) * 4.3f);
        // Overlapping attacks of a dragged pluck belong to one finger.
        // Let go of the previous pitch without accumulating a stack of
        // full release tails. A genuine lift still gets the chosen decay.
        if (ambient) tailTime = .32f + .19f * controls.release;
        // Keep the old harmony from muddying quick number-key changes
        // even when the lead has a very long release.
        if (part == RSChord) tailTime = std::min(tailTime, .17f);
        if (restruck) tailTime = std::min(tailTime, patch == 17 || patch == 18 ? .069f : .014f);
        if (ringMix >= 0) tailTime = stringTail(p.tail, controls.release);
        float releaseBy = held ? 1 : decay(stealing ? .00085f : tailTime, rate);
        // On an extremely short tap the note-on and note-off may arrive
        // together. Give the attack at least 15 ms before freezing its level.
        if (!held && age >= .015f) attackStep = 0;
        // Equalize the two resonances across patches before the voice's
        // shared gain ramp. Acoustic fallback has its own gain compensation.
        float layerTrim = layered ? gate * (.83f + .17f*velocity) / p.trim : 0;
        if (!recording && patch >= 12 && patch < 16) layerTrim /= .38f;
        for (int i=0; i<count; ++i) {
            step += stepDelta;
            amp = amp + increment;
            attack = std::min(1.f, attack + attackStep);
            release *= releaseBy;
            float env = (attack * (2 - attack)) * release * lerp(sustain, 1, decayLevel);
            if (!sourceFinished) {
                Stereo x;
                if (patch == 16) x = undertow.process(sin, step, noise());
                else if (patch == 18) x = silk.process(sin, step, noise());
                else {
                    if (keyboard) x = keys.process(patch, sin, step, noise());
                    else if (isEditable(patch)) x = coastal.process(patch, sin, step, noise());
                    else x = source(sin, shade, swirl, gate, formant);
                    if (color.active) x = color.process(x, sin, step);
                }
                if (ensemble) env *= section.solo();
                Stereo filtered = shaper.process({lowL.process(x.l, tone),lowR.process(x.r, tone)});
                l[i] += filtered.l * env * amp.l;
                r[i] += filtered.r * env * amp.r;
            }
            if (layered) {
                Stereo y = layers.next(sin, patch, step, shade, swirl);
                float envelope = attack * (2 - attack) * release * layerTrim;
                l[i] += y.l * envelope * amp.l;
                r[i] += y.r * envelope * amp.r;
            }
            if (ensemble) {
                sectionAmp = sectionAmp + sectionDelta;
                Stereo y = section.read(sin, shade);
                l[i] += y.l * sectionAmp.l * release;
                r[i] += y.r * sectionAmp.r * release;
            }
            if (attack >= 1) decayLevel *= decayBy;
            transient *= transientBy;
            click *= clickBy;
        }
        amp = aim;
        peak = attack * release * lerp(sustain, 1, decayLevel) * volume;
        age += seconds;
        driftPhase = wrap(driftPhase + seconds * (patch == 2 ? 3.37f : .188f + .021f * speed));
        vibratoPhase = wrap(vibratoPhase + seconds * speed);
        if ((sustain < .0001f && decayLevel < .0001f && !(expressiveHold && held))
            || recording.finished()) sourceFinished = true;
        if (release < 1e-4f || (sourceFinished && !layers.sounding() && !section.sounding()
                               && !(held && current.touchLevel >= 0)))
            active = false;
    }
};

} // namespace rs
