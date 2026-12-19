#pragma once
#include "Signals.hpp"

namespace rs {

// Short, unpitched Duet voices. Everything that rings belongs to this hit,
// including the shell, wires and grains. Repeated strokes can overlap and
// the same gesture and engine seed produce the same performance offline.
class Drums {
    struct Mode {
        float phase, step, level, loss;
    };
    std::array<Mode, 6> modes{};
    struct Band {
        SVF filter;
        Coeff coefficients{1000, 48000, 1};
        float read(float x) { return filter.process<true>(x, coefficients); }
    };
    Band shell, brush, edge, width;
    int patch = 0, remaining = 0;
    uint32_t random = 1;
    float amplitude = 0, noiseGain = 0, brightness = 0, grainRate = 0;
    float tension = 0, relax = 0, contact = 1, lift = 0;
    float rise = 1, riseBy = 0, wash = 1, washBy = 0;

    float noise() {
        random ^= random << 13;
        random ^= random >> 17;
        random ^= random << 5;
        return int32_t(random) * (1.f / 2147483648.f);
    }

    // Reserve headroom when a rim transient and several wire or grain
    // impulses coincide. Normal strokes stay linear.
    static float headroom(float x) {
        float over = std::abs(x) - .72f;
        return over <= 0 ? x : std::copysign(.72f + over / (1 + 3.6f*over), x);
    }

public:
    void start(int number, float rate, float velocity, float slide, uint32_t seed) {
        *this = Drums{};
        patch = number;
        random = seed | 1;
        remaining = int(.78f * rate);
        float v = clamp(velocity);
        amplitude = v * (1.12f + .49f*v);
        // Slide moves toward the rim. Vary the impact point and tension
        // slightly to avoid identical transients on an ostinato.
        brightness = clamp(.54f*v + .46f*slide + .07f*noise());
        const float b = brightness;
        float tuning = 1 + noise() * (number == 19 ? .008f : .025f);
        noiseGain = std::sqrt(rate/48000.f);
        auto mode = [&](int i, float hz, float level, float seconds) {
            float step = hz*tuning/rate;
            float antiAlias = clamp((.46f-step)*12);
            modes[i] = {noise()*(i ? .19f : .024f), step, level*antiAlias, decay(seconds,rate)};
        };
        auto envelope = [&](float pitch, float fall, float onset, float tip, float tail) {
            tension = pitch;
            relax = decay(fall,rate);
            riseBy = decay(onset,rate);
            lift = decay(tip,rate);
            washBy = decay(tail,rate);
        };
        auto bands = [&](float low, float middle, float high, float damping) {
            shell.coefficients = Coeff(low,rate,damping);
            brush.coefficients = Coeff(middle,rate,damping);
            edge.coefficients = Coeff(high,rate,damping*.71f);
            width.coefficients = Coeff(high*.81f,rate,damping*.95f);
        };

        switch (patch) {
        case 19: // Felt beater, two heads and a short wooden knock.
            mode(0, 57, .50f, .093f);
            mode(1, 99, .155f, .059f);
            mode(2, 133, .098f, .043f);
            mode(3, 185, .073f, .022f);
            mode(4, 291, .047f, .014f);
            mode(5, 476, .043f*b, .009f);
            envelope(.55f+.55f*v, .012f, .0011f, .006f, .024f);
            bands(330, 870, 1950+850*b, .90f);
            break;
        case 20: // Short snare, with a brush that settles into the wires.
            mode(0, 182, .17f, .041f);
            mode(1, 278, .102f, .030f);
            mode(2, 335, .072f, .031f);
            mode(3, 476, .068f, .021f);
            mode(4, 873, .10f*b, .016f);
            mode(5, 1620, .12f*b, .010f);
            envelope(.09f*v, .016f, .00042f+.0035f*(1-b)*(1-b), .010f, .060f);
            bands(640, 1460+800*b, 3500+1900*b, .84f);
            break;
        case 21: // Closed pair of plates. Only the stick tip has a clear ring.
            mode(0, 3130, .027f, .007f);
            mode(1, 4085, .033f, .013f);
            mode(2, 4589, .034f, .016f);
            mode(3, 5673, .041f, .021f);
            mode(4, 6891, .037f, .014f);
            mode(5, 8674, .032f, .019f);
            envelope(0, .010f, .00027f, .006f, .020f+.014f*b);
            bands(3600, 5660, 8030+1800*b, .43f);
            break;
        case 22: // Open palm. Higher membrane modes die into the air cavity.
            mode(0, 109+9*b, .34f-.07f*b, .069f);
            mode(1, 169+14*b, .23f+.05f*b, .065f);
            mode(2, 231, .103f, .039f);
            mode(3, 265, .085f, .045f);
            mode(4, 347, .12f*b, .024f);
            mode(5, 510, .14f*b, .018f);
            envelope(.17f+.15f*v, .009f, .00080f, .007f, .019f);
            bands(520, 1220, 2730+1650*b, .83f);
            break;
        case 23: // Fingertips at the rim. A hollow tap with a woody slap.
            mode(0, 273+53*b, .18f, .023f);
            mode(1, 407+62*b, .14f, .022f);
            mode(2, 624, .122f, .024f);
            mode(3, 955, .11f, .016f);
            mode(4, 1397, .18f*b, .013f);
            mode(5, 2250, .15f*b, .010f);
            envelope(.083f+.103f*v, .006f, .00034f, .006f, .014f);
            bands(880, 1540, 2950+1350*b, .83f);
            break;
        default: // Seeds travelling across a thin shell, then settling.
            envelope(0, .010f, .012f, .025f, .051f+.022f*b);
            bands(1590, 3470, 6430+1350*b, .39f);
            grainRate = std::min(.94f, (1850+3750*b)/rate);
            // The number of collisions per second is constant. At higher
            // rates compensate for the shorter, sparser impulses too.
            noiseGain *= 3.28f*std::sqrt(std::max(1.f, rate/48000.f));
            break;
        }
    }

    Stereo next(const SineTable& sin) {
        if (remaining <= 0) return {};
        --remaining;
        float mid = 0, side = 0;
        if (patch != 24) {
            // The initial membrane stretch falls away faster than its tone.
            for (auto& m : modes) {
                mid += m.level*sin(m.phase);
                m.phase = wrap(m.phase + m.step*(1+tension));
                m.level *= m.loss;
            }
            tension *= relax;
        }
        float n = noise()*noiseGain;
        float b = brightness;
        if (patch == 24) {
            // Sparse collisions rather than a steady burst of white noise.
            // Independent grains hit the far wall for the stereo component.
            float probability = grainRate*(.18f+.82f*wash);
            float x = std::abs(noise()) < probability ? n : 0;
            mid = (.17f*shell.read(x) + .34f*brush.read(x) + .41f*edge.read(x))*wash;
            side = .21f*width.read(std::abs(noise()) < probability ? noise()*noiseGain : 0)*wash;
        } else {
            float body = shell.read(n), skin = brush.read(n), air = edge.read(n);
            if (patch == 19) {
                mid += .14f*body*wash + (.22f*skin+.28f*b*air)*contact;
            } else if (patch == 20) {
                float wires = wash*(.81f+.91f*std::abs(mid));
                mid += (.25f*body+.49f*skin+(.31f+.31f*b)*air)*wires + .22f*b*air*contact;
                side = .21f*width.read(noise()*noiseGain)*wires;
            } else if (patch == 21) {
                mid += (.10f*body+.20f*skin+.26f*air)*wash + .13f*air*contact;
                side = .11f*width.read(noise()*noiseGain)*wash;
            } else {
                float tap = (.33f*body+.37f*skin+.33f*b*air)*wash + .36f*air*contact;
                mid += tap * (patch == 22 ? 1.f : 1.55f);
                side = .14f*width.read(noise()*noiseGain)*wash;
            }
        }
        rise *= riseBy;
        contact *= lift;
        wash *= washBy;
        float gain = amplitude*(1-rise)*std::min(1.f,remaining/256.f);
        return {headroom((mid+side)*gain), headroom((mid-side)*gain)};
    }
};

} // namespace rs
