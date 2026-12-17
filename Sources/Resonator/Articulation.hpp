#pragma once
#include "Signals.hpp"

namespace rs {

// One contact at control rate. The performance clock supplies both the
// measured pressure waveform and the motion oscillator.
struct Articulation {
    float bloom, speed, depth, pulse, glow, tone, aftertouch;

    explicit Articulation(const RSColor& c)
        : bloom(c.mix * c.bloom), speed(c.mix * c.speed),
          depth(c.mix * c.tremolo), pulse(c.pulse), tone(c.mix * c.motionTone),
          aftertouch(c.aftertouch) {
        glow = bloom * (.86f + .44f * speed) + .28f * speed + .16f * depth * pulse;
    }

    // A shallow lean brings out the octave and fifth. Transfer emphasis
    // to the upper register as the finger sinks further. Both synthesis
    // paths normalize these amplitudes and taper them at Nyquist.
    void press(float (&h)[8]) const {
        if (aftertouch == 0) return;
        float high = aftertouch * aftertouch;
        float low = aftertouch * (2 - aftertouch);
        float body = .75f * h[0] + .25f * h[1];
        h[1] += body * (.39f * low - .19f * high);
        h[2] += body * .27f * low;
        h[3] += body * .33f * high;
        h[4] += body * .17f * high;
        h[5] += body * .19f * high;
    }

    float tremolo(float pressure) const {
        // Ease through the actual turnarounds so brief strokes still carve
        // audible troughs. The peak is only slightly above the unmodulated level.
        float wave = pulse * pulse * (3 - 2 * pulse);
        float amount = depth * (2 - depth) * (.66f + .17f * speed + .16f * pressure);
        return 1 + amount * (1.12f * wave - .97f);
    }

    // Move a broad resonance from the octave through the sixth harmonic.
    // The tilt makes the two halves of the cycle distinct even at low depth.
    // Keep the fundamental's phase and raw strength intact. Both renderers
    // apply their Nyquist taper and normalize the resulting spectrum.
    void sweep(float (&h)[8]) const {
        if (tone == 0) return;
        constexpr float tilt[] = {0, .24f, .49f, .71f, .83f, .87f, .89f, .9f};
        float center = 3.85f + 2.05f * tone;
        float reach = 5 * tone * tone / (1 + 4 * tone * tone);
        for (int i=1; i<8; ++i) {
            float delta = i + 1 - center;
            float band = reach / (1 + 1.55f * delta * delta);
            h[i] += tone * tilt[i] * h[i] + band * (.42f * h[i] + .29f * h[0]);
        }
    }

    // Sympathetic upper modes follow the gesture. Keep them on integer
    // harmonics and upstream of the bank's anti-alias taper and normalization.
    void resonate(float (&h)[8], float focus) const {
        if (glow == 0) return;
        float center = 2.15f + .55f * bloom + 1.63f * speed + .65f * focus;
        for (int n=2; n<=8; ++n) {
            float delta = n - center;
            float band = 1 / (1 + 1.6f * delta * delta);
            h[n-1] += glow * ((.21f + .44f * band) * h[n-1] +
                              (.019f + .158f * band) * h[0]);
        }
    }
};
} // namespace rs
