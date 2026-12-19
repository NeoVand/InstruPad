#pragma once
#include "Signals.hpp"

// Native adaptations of the tine, drawbar, table and feedback models in
// NeoVand's OP-XY Agent (src/lib/sound and src/lib/sound/synth/engines).
// The same four controls are independent on every note of every layer.
namespace rs {
namespace frames {

// Store the spectrum, not the samples of a single cycle. This lets each
// finger shed just the partials that approach Nyquist as it bends up.
constexpr int partials = 16;
using Frame = std::array<float, partials>;
using Bank = std::array<std::array<Frame, 8>, 9>;

// sin(pi * turns), only used to build the pulse spectra at compile time.
constexpr float pulseWeight(float turns) {
    float x = turns - 2 * int(turns * .5f);
    float y = (x > 1 ? x - 1 : x);
    float q = y * (1 - y);
    return (x > 1 ? -16 : 16) * q / (5 - 4 * q);
}

constexpr float bump(float distance) {
    float q = 1 + distance * distance;
    return 1 / (q * q);
}

constexpr float partial(int table, int frame, int n) {
    float x = frame / 7.f;
    float saw = 1.f / n;
    float square = n % 2 ? saw : 0;
    float triangle = square * (n % 4 == 1 ? saw : -saw);
    float root = n == 1 ? 1.f : 0.f;
    switch (table) {
    case 0: // Triangle through square and falling saw, rounding into a sine.
        if (frame < 3) return triangle + (square - triangle) * frame / 2;
        if (frame < 5) return square + (saw - square) * (frame - 2) / 2;
        return root + (saw - root) * (7 - frame) * (7 - frame) / 9;
    case 1: { // An opening spectrum with a little seeded high-end grain.
        float grain = ((31 * n + 11 * frame + 19 * n * frame) % 41 - 20) / 20.f;
        float edge = 1.5f + x * x * 24.f;
        return root + (1 - root) * (saw + x * x * grain * .21f) * bump(n / edge);
    }
    case 2: { // Ah, eh, ee, oh, oo. Keep the sung pitch under the vowels.
        constexpr int vowel[8][3] = {
            {800,1150,2900}, {600,1375,2800}, {400,1600,2700}, {350,2300,3000},
            {400,1550,2915}, {450,800,2830}, {385,750,2680}, {325,700,2530}
        };
        float f = n * 160.f;
        return .47f * root + .08f * saw + bump((f-vowel[frame][0])/167.f)
             + .56f * bump((f-vowel[frame][1])/211.f) + .26f * bump((f-vowel[frame][2])/290.f);
    }
    case 3: { // Hollow odd ranks open into the primes.
        bool prime = n == 3 || n == 5 || n == 7 || n == 11 || n == 13;
        return square * (prime ? .6f + 1.75f * x : 1.f - .85f * x) + root * .85f * x;
    }
    case 4: // Glassy bells, sliding the overtones in pairs.
        return root + (n == 3 + frame ? .54f : 0.f) + (n == 7 + 2 * frame ? .36f : 0.f)
             + (n == 13 + 3 * frame ? .21f : 0.f);
    case 5: { // A rising sync peak and its second octave.
        float center = 1 + frame * .82f;
        return .55f * root + .21f * saw + bump((n-center) * .95f)
             - .42f * bump((n-2*center) * .86f);
    }
    case 6: { // Centered pulse so that scanning width doesn't move the note.
        constexpr float width[8] = {.5f,.42f,.34f,.27f,.20f,.14f,.09f,.05f};
        return pulseWeight(n * width[frame]) * saw + .15f * root;
    }
    case 7: { // Drawbars tilt from the low pipes toward the mixtures.
        constexpr int bars[] = {1,2,3,4,6,8,10,12,16};
        for (int i = 0; i < 9; ++i) if (bars[i] == n)
            return .5f * root + bump((i - 8*x) * .35f);
        return 0;
    }
    default: { // Interleave the Fibonacci ranks with a sparse metal spectrum.
        constexpr int fib[] = {2,3,5,8,13};
        float value = root;
        for (int i = 0; i < 5; ++i) if (n == fib[i] && i <= frame)
            value = (1.f - .52f * x) / (2 + i);
        if (n >= 3 && (n * 13 + frame * 7) % 17 < 2 * frame)
            value += ((n + frame) % 3 ? .26f : -.32f) * x;
        return value;
    }
    }
}

constexpr Bank bank() {
    Bank result{};
    for (int t = 0; t < 9; ++t)
        for (int f = 0; f < 8; ++f)
            for (int i = 0; i < partials; ++i)
                result[t][f][i] = partial(t, f, i+1);
    return result;
}
inline constexpr auto spectra = bank();
} // namespace frames

struct SpectrumKeys {
private:
    // Gesture controls and the four dials already glide at control rate.
    // Ramp actual coefficients, including register and frame crossfades,
    // over the block so no change can step a held note's waveform.
    struct Ramp {
        float value = 0, increment = 0;
        void aim(float target, float inverse) {
            if (inverse == 0) value = target;
            increment = (target - value) * inverse;
        }
        float next() { return value += increment; }
    };
    using Dials = std::array<float, 4>;
    static float band(float step) { return clamp((.455f - step) * 16); }
    float phase = 0, shimmer = 0, wheel = 0, motor = 0;
    bool started = false;

    // The measured 4:1 tine is the sustained metal. A much shorter 14:1
    // clang from the earlier model marks the hammer at the instant of attack.
    struct Piano {
        Ramp index, tine, hammer, drive3, drive5, pickup, edge, stereo;
        float body = 1, ring = 1;

        void prepare(const Dials& k, float step, float hz, float heat, float after, float speed,
                     float velocity, float age, float seconds, float swirl, float inv) {
            float punch = k[2], strike = velocity * (.30f + .70f * punch);
            float hold = std::max(0.f, .19f - .42f * punch);
            float fast = punch * (.73f + 5.27f * punch);
            if (age >= hold) {
                // Two-slope brightness decay. Altering Punch changes the
                // rate without winding a spent hammer back to the beginning.
                body = std::max(0.f, body - fast * (body > .65f ? 1 : .155f) * seconds);
                ring = std::max(0.f, ring - 4.66f * fast * seconds);
            }
            float key = clamp(460 / (hz + 350), .21f, 1.12f);
            float bark = std::exp(-age * (5 + 8 * punch));
            float fm = k[0] * (.78f + .65f * heat) * (.20f + .83f * body + .49f * strike * bark);
            float a = std::min(1.49f, (.045f + fm + .42f * after) * (.55f + .45f * key));
            float b = k[3] * k[3] * (.48f + .94f * velocity) * key;
            a *= band(step * 5);
            b *= band(step * 12);
            index.aim(a / tau, inv);
            tine.aim(b * (.03f + ring * std::exp(-age / 1.9f) + .24f * after) / tau, inv);
            hammer.aim(.085f * k[3] * strike * std::exp(-40 * age) * band(step * 32), inv);
            // Odd harmonics of the pickup at the modulated phase. Limiting
            // their bandwidth separately keeps high-register chords clean.
            float grit = k[1] * (.45f + .55f * key) * (.83f + .17f * heat);
            float bandwidth = step * (1 + 1.55f * a + 5 * b * ring);
            drive3.aim(.29f * grit * band(3 * bandwidth), inv);
            drive5.aim(.135f * grit * grit * band(5 * bandwidth), inv);
            pickup.aim((.038f + .09f * k[3] + .075f * after + .048f * speed) * band(2 * step), inv);
            edge.aim(.052f * strike * std::exp(-165 * age) * band(5 * step), inv);
            stereo.aim(.18f * swirl, inv);
        }
        Stereo play(const SineTable& sin, float p, float detuned, float noise) {
            float fundamental = sin(p);
            float at = p + index.next() * fundamental + tine.next() * sin(4*p);
            float pickupTone = sin(at + hammer.next() * sin(14*p));
            pickupTone += drive3.next() * sin(3*at) + drive5.next() * sin(5*at);
            float glint = pickup.next() * sin(detuned);
            float dry = .57f * pickupTone + .14f * fundamental + edge.next() * noise + glint;
            float side = stereo.next() * (glint + .35f * dry);
            return {dry + side, dry - side};
        }
    } piano;

    struct Organ {
        Ramp rank[9], chorus, drum, horn, angle;
        float celeste = 0;
        void prepare(const Dials& k, float step, float hz, float heat, float after, float velocity,
                     float age, float fastRotor, float slowRotor, float turn, float inv) {
            // Ratios 16', 8', 5 1/3', 4', 2 2/3', 2', 1 3/5', 1 1/3', 1'.
            // Transistor, reed, church, full drawbars and jazz percussion.
            static constexpr float rows[][9] = {
                {.07f,1,0,.52f,.36f,.03f,.21f,.18f,0},
                {.11f,1,0,.63f,.68f,.58f,.39f,.22f,.08f},
                {.40f,1,.07f,.71f,.18f,.50f,.04f,.17f,.35f},
                {.46f,1,.84f,.93f,.84f,.80f,.73f,.67f,.59f},
                {.37f,1,.83f,.075f,.04f,.018f,0,0,0}
            };
            static constexpr float ratio[] = {.5f,1,1.5f,2,3,4,5,6,8};
            float row = clamp(k[0]) * 4;
            int a = std::min(3, int(row));
            float target[9], power = 0;
            float top = clamp(.28f + .58f * heat + .35f * after, .2f, 1.15f);
            float strike = .71f * clamp(row-3) * velocity * std::exp(-age / .22f);
            for (int i = 0; i < 9; ++i) {
                float v = lerp(rows[a][i], rows[a+1][i], row - a);
                if (i == 0) v = (.72f + v) * k[1] * k[1];
                if (i >= 2) v *= lerp(1.f, top, clamp(i * .33f - .4f));
                if (i == 4) v += strike;
                float f = hz * ratio[i];
                v *= f / std::sqrt(f * f + 54.4f * 54.4f);
                v *= band(step * ratio[i]) / (1.f + .000000047f * f * f);
                target[i] = v;
                power += v*v;
            }
            float level = .67f / std::sqrt(.06f + power);
            for (int i = 0; i < 9; ++i) rank[i].aim(target[i] * level, inv);
            chorus.aim((.035f + .16f * k[1]) * target[5] * level, inv);
            float rotor = k[2] * (.64f + .36f * k[2]);
            drum.aim(.20f * slowRotor * rotor, inv);
            horn.aim(.38f * fastRotor * rotor, inv);
            angle.aim(.019f * turn * rotor, inv);
        }
        Stereo play(const SineTable& sin, float p, float step) {
            float turn = angle.next();
            float low = rank[0].next() * sin(p) + rank[1].next() * sin(2*p - .33f * turn);
            float q = p * 2 + turn;
            float high = rank[2].next() * sin(3*p + turn) + rank[3].next() * sin(2*q)
                       + rank[4].next() * sin(3*q) + rank[5].next() * sin(4*q)
                       + rank[6].next() * sin(5*q) + rank[7].next() * sin(6*q)
                       + rank[8].next() * sin(8*q);
            // A slightly sharp second 2' pipe beats against the main rank.
            float mist = chorus.next() * sin(celeste);
            celeste = wrap(celeste + 4.0395f * step);
            float side = horn.next() * high + drum.next() * low + .55f * mist;
            return {low + high + mist + side, low + high + mist - side};
        }
    } organ;

    struct Table {
        Ramp harmonics[frames::partials], warp, rate, width;
        float dc = 0, sideDC = 0, pole = 0;
        void prepare(const Dials& k, float step, float hz, float shade, float slide,
                     float after, float speed, float swirl, float sampleRate, float inv) {
            float table = 8 * clamp(k[0]);
            float scan = k[1] + .38f * (slide - .5f) + .14f * after
                       + (.016f + .105f * k[3] + .04f * speed) * swirl;
            float position = 7 * clamp(scan);
            int a = std::min(7, int(table)), b = std::min(6, int(position));
            // Key-tracked PM. In the lower half, a slow beat between the
            // read head and the note. At the top, a clean half-rate modulator.
            float drift = k[3] * k[3] * k[3];
            float ratio = 1 - .50f * (drift * drift * (3 - 2 * drift));
            float swing = (.123f * k[2] * k[2] + .027f * after + .012f * speed)
                        * clamp(800 / (hz + 460), .25f, 1.f) * band(step * 4);
            float fastest = step * (1 + 1.25f * tau * swing * ratio);
            float values[frames::partials], power = 0;
            for (int i = 0; i < frames::partials; ++i) {
                auto read = [&](int t) {
                    const auto& row = frames::spectra[t];
                    return lerp(row[b][i], row[b+1][i], position-b);
                };
                float v = lerp(read(a), read(a+1), table-a);
                if (i > 0) {
                    float air = shade * .83f + after * .37f;
                    v *= lerp(1.f, .43f + air, clamp(.22f * i));
                    v *= band(fastest * (i+1));
                } else {
                    v = .13f + .87f * v;
                }
                values[i] = v;
                power += v*v;
            }
            float level = .66f / std::sqrt(power + .008f);
            for (int i = 0; i < frames::partials; ++i) harmonics[i].aim(values[i] * level, inv);
            warp.aim(swing, inv);
            rate.aim(ratio, inv);
            width.aim((.08f + .19f * k[3]) * swirl, inv);
            pole = tau * 27.f / sampleRate;
        }
        Stereo play(const SineTable& sin, float p, float& mod, float step) {
            float at = p + warp.next() * sin(mod);
            mod = wrap(mod + step * rate.next());
            // One phasor recurrence evaluates the entire interpolated frame.
            // Alternating phase on the upper ranks supplies stereo shimmer
            // while summing to the same waveform in mono.
            float s = sin(at), c = sin(at + .25f), u = s, v = c;
            float sum = harmonics[0].next() * s, side = 0;
            for (int i = 1; i < frames::partials; ++i) {
                float next = s*v + c*u;
                v = c*v - s*u;
                u = next;
                float gain = harmonics[i].next();
                sum += gain * u;
                side += (i & 1 ? gain : -gain) * v;
            }
            // When drift crosses a harmonic its sideband can approach DC.
            dc += (sum - dc) * pole;
            sum -= dc;
            side *= width.next();
            sideDC += (side - sideDC) * pole;
            side -= sideDC;
            return {sum + side, sum - side};
        }
    } table;

    struct Axis {
        Ramp feedback, square, spread, tremolo, overtone[5], color;
        float phases[3]{}, memory[3]{}, low = 0, pole = 0;
        void prepare(const Dials& k, float step, float heat, float slide, float after, float speed,
                     float age, float sampleRate, float lfo, float inv) {
            // The bow opens feedback over 90 ms, then touch can bring the
            // harmonics forward again without restarting either modulator.
            float bow = 1 - .70f * std::exp(-age / .09f);
            float open = clamp(.045f + .61f * k[0] + .23f * heat + .21f * after + .08f * speed);
            float beta = open * bow * clamp(1.30f - 17 * step);
            feedback.aim(.93f * beta / tau, inv);
            square.aim(clamp(k[2] * k[2] + .18f * (slide - .5f)), inv);
            spread.aim(.20f + .80f * clamp(2*k[1]), inv);
            float strum = clamp((age - .25f) / .30f);
            tremolo.aim(1.f + .27f * k[3] * k[3] * strum * lfo, inv);
            color.aim(.123f * beta, inv);
            // Hold the stack at musical ratios. Crossfade the adjacent
            // partials of a single suboctave phase instead of sweeping
            // its pitch through all of the intervening dissonances.
            constexpr float ratios[] = {1,1.5f,2,3,4};
            constexpr float gain[] = {.28f,.26f,.24f,.21f,.19f};
            float stack = 4 * clamp(2*k[1] - 1);
            for (int i = 0; i < 5; ++i) {
                float mix = clamp(1.f - std::abs(stack - i));
                float roll = band(step * ratios[i] * (1 + 3.9f * beta));
                overtone[i].aim(mix * gain[i] * roll, inv);
            }
            pole = tau * 53.f / sampleRate;
        }
        Stereo play(const SineTable& sin, float p, float step) {
            constexpr float detune[] = {-.005185f, -.002308f, .004632f}; // -9, -4, +8 cents
            constexpr float depth[] = {.79f,.93f,.86f};
            float f = feedback.next(), shape = square.next(), width = spread.next();
            float ranks[3];
            for (int i = 0; i < 3; ++i) {
                // The two feedback paths tilt between a bright saw series
                // and a reed with predominantly odd partials. Keep the
                // highest loop gain below self-oscillation.
                float y = memory[i];
                float mod = f * depth[i] * lerp(y, .78f * y*y, shape);
                ranks[i] = memory[i] = sin(phases[i] + mod);
                phases[i] = wrap(phases[i] + step * (1 + width * detune[i]));
            }
            float pair = color.next();
            float q = 2*p;
            float primary = sin(q);
            float top = overtone[0].next() * sin(q + pair*primary)
                      + overtone[1].next() * sin(3*p + pair*sin(3*p))
                      + overtone[2].next() * sin(4*p + pair*sin(4*p))
                      + overtone[3].next() * sin(6*p + pair*sin(6*p))
                      + overtone[4].next() * sin(8*p + pair*sin(8*p));
            float mid = .225f * (ranks[0] + ranks[2]) + .42f * ranks[1] + top;
            float side = .198f * (ranks[0] - ranks[2]);
            low += pole * (mid - low);
            float level = tremolo.next();
            return {(mid - low + side)*level, (mid - low - side)*level};
        }
    } axis;

public:
    void prepare(int patch, const SineTable& sin, float step, float shade, float pressure, float slide,
                 float aftertouch, float motion, float velocity, float transient, float age, float rate,
                 float driftPhase, const std::array<float,4>& knobs, int count) {
        float dt = count / rate;
        float inv = started ? 1.f / count : 0.f;
        float heat = clamp(.45f * shade + .33f * pressure + .22f * aftertouch + .08f * transient);
        float swirl = sin(driftPhase);
        float hz = step * rate;
        switch (patch) {
        case 26:
            piano.prepare(knobs, step, hz, heat, aftertouch, motion, velocity, age, dt, swirl, inv);
            break;
        case 27: {
            float speed = .60f * std::exp2(3.643856f * knobs[3]);
            wheel = wrap(wheel + speed * dt);
            motor = wrap(motor + speed * .77f * dt);
            organ.prepare(knobs, step, hz, heat, aftertouch, velocity, age, sin(wheel), sin(motor),
                          sin(wheel + .25f), inv);
            break;
        }
        case 28:
            table.prepare(knobs, step, hz, shade, slide, aftertouch, motion, swirl, rate, inv);
            break;
        case 29:
            wheel = wrap(wheel + (5.2f + 5.3f * clamp(2 * knobs[3] - 1)) * dt);
            axis.prepare(knobs, step, heat, slide, aftertouch, motion, age, rate, sin(wheel), inv);
            break;
        }
        started = true;
    }

    Stereo process(int patch, const SineTable& sin, float step, float noise) {
        float p = phase;
        switch (patch) {
        case 26:
            phase = wrap(p + step);
            shimmer = wrap(shimmer + 2.0021f * step);
            return piano.play(sin, p, shimmer, noise);
        case 27:
            phase = wrap(p + .5f * step);
            return organ.play(sin, p, step);
        case 28:
            phase = wrap(p + step);
            return table.play(sin, p, shimmer, step);
        case 29:
            phase = wrap(p + .5011566f * step); // +4 cents, one octave down
            return axis.play(sin, p, step);
        default:
            return {};
        }
    }
};
} // namespace rs
