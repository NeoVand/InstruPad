// Standalone checks on the voices before the master, effects and limiter.
// clang++ -std=c++17 -O3 -ISources/Resonator Tools/DSP/VoiceClean.cpp -o /tmp/voice-clean && /tmp/voice-clean
#include "Voice.hpp"
#include <cstdio>
#include <cassert>

namespace {
constexpr int rate = 48000;
constexpr int block = 16;
constexpr int duration = 2 * rate;
using namespace rs;

void layerClock() {
    SineTable sine;
    auto sample = [&](int wave, double period, double beat, float noise, int grid = 1) {
        LayerShaper layer;
        RSShape s = neutralShape;
        s.depth = 1;
        s.wave = wave;
        s.beats = float(period);
        s.grid = grid;
        layer.set(s, true);
        layer.prepare(sine, noise, rate, block, 120, 0, .5f, .5f, 0, true, beat);
        return layer.smooth;
    };
    // Even a triplet late in a long performance starts at its exact phase.
    constexpr double start = 24.0 * 1000000;
    for (double period : {.125, .25, 1.0/3, .5, .75, 1., 1.5, 2., 4., 8.}) {
        assert(std::abs(sample(0, period, start + .25*period, 0) - 1) < 1e-5f);
        assert(std::abs(sample(0, period, start + .75*period, 0) + 1) < 1e-5f);
    }
    for (int wave=0; wave<=6; ++wave) {
        // Grid starts agree even on voices with different noise seeds.
        assert(sample(wave, 1, 23.6, -.9f) == sample(wave, 1, 23.6, .8f));
        // A key-triggered layer ignores the shared clock entirely.
        assert(sample(wave, 1, 0, .2f, 0) == sample(wave, 1, 23.6, .2f, 0));
    }
    const float a = sample(4, 1, start + .01, 0);
    const float b = sample(4, 1, start + 1, 0);
    assert(a == sample(4, 1, start + .99, 1));
    assert(a != b && a != sample(4, 1, start + 24, 0));
    assert(std::abs(sample(5, 1, start + 1.5, 0) - (a+b)*.5f) < 1e-6f);
    assert(sample(5, 1, 0, 0) == sample(4, 1, gridPeriod - .5, 0));
}

struct HighPass {
    SVF stages[3];
    Coeff coeff[3]{{8500, rate, .517638f}, {8500, rate, 1.414214f}, {8500, rate, 1.931852f}};
    float operator()(float sample) {
        // A sixth-order high-pass above the top learned partial for this note.
        for (int i=0; i<3; ++i) {
            const Coeff &c = coeff[i];
            SVF &s = stages[i];
            float previous = s.b;
            float lp = s.process(sample, c);
            sample -= lp + c.k * .5f * (s.b + previous);
        }
        return sample;
    }
};

struct Reading {
    double total = 0, top = 0, onsetTop = 0, onset = 0, side = 0;
    float peak = 0;
    double treble() const { return 10 * std::log10(top / total); }
    double attack() const { return 10 * std::log10(onsetTop / onset); }
    double rms() const { return 10 * std::log10(total / (2*duration)); }
    double width() const { return 10 * std::log10(side / (2*total)); }
};

Reading probe(int patch) {
    // A bright, fully pressed note with both pressure layers. Exercise the
    // extremes of the tone sweep at 5 Hz and a changing stroke speed.
    SineTable sine;
    Voice voice[3];
    RSControls controls{};
    controls.attack = .20f;
    controls.release = .65f;
    controls.tone = .70f;
    constexpr int glass[] = {1, 4, 3};
    constexpr float gains[] = {.61f, .52f, .29f};
    int n = patch < 0 ? 3 : 1;
    for (int j=0; j<n; ++j) {
        Expression touch{62, .96f, .78f, n == 1 ? .7f : gains[j], j == 2 ? .2f : 0, 1};
        voice[j].start(j, n == 1 ? patch : glass[j], touch, .92f, 49387 + j * 17, rate, {});
    }
    HighPass hp[2];
    Reading stats;
    for (int i=0; i<duration; i+=block) {
        float l[block]{}, r[block]{};
        if (i % 400 == 0) {
            float pulse = std::sin(5 * tau * i / rate);
            RSColor color{};
            color.mix = 1;
            color.energy = .86f;
            color.focus = .87f;
            color.grain = .83f;
            color.air = .50f;
            color.width = .67f;
            color.body = .65f;
            color.h1 = .91f;
            color.h2 = .65f;
            color.h3 = .50f;
            color.h4 = .43f;
            color.h5 = .31f;
            color.h6 = .18f;
            color.h7 = .24f;
            color.h8 = .21f;
            color.bloom = clamp(float(i) / (rate * 1.3f));
            color.speed = std::abs(pulse);
            color.motionTone = .8f * pulse;
            color.bodyLayer = .65f;
            color.airLayer = .55f;
            for (int j=0; j<n; ++j) voice[j].color.set(color, i == 0);
        }
        for (int j=0; j<n; ++j) voice[j].render(l, r, block, rate, sine, controls, 0);
        for (int j=0; j<block; ++j) {
            float a = hp[0](l[j]), b = hp[1](r[j]);
            stats.peak = std::max({stats.peak,std::abs(l[j]),std::abs(r[j])});
            stats.total += l[j]*l[j] + r[j]*r[j];
            stats.side += (l[j]-r[j]) * (l[j]-r[j]);
            stats.top += a*a + b*b;
            if (i+j < rate/40) {
                stats.onsetTop += a*a + b*b;
                stats.onset += l[j]*l[j] + r[j]*r[j];
            }
        }
    }
    return stats;
}

// Hold a pure sine at reference energy with only the fundamental requested.
// Its third harmonic reveals unrequested drive inside the neural processor.
double grainH3() {
    Color color;
    RSColor c{};
    c.mix = c.grain = c.h1 = 1;
    c.focus = c.body = .5f;
    color.set(c, true);
    SineTable sine;
    double real[2]{}, imag[2]{};
    constexpr float hz = 375, trim = .52f;
    constexpr int frames = 16384;
    for (int i=0; i<2*frames; ++i) {
        if (i % block == 0) {
            color.prepare(Articulation(c), hz, rate, trim, 1, 0, 0, 1, false, block, 1, i == 0);
        }
        float phase = i * hz / rate;
        Stereo dry = mono(.265f * 1.414214f / trim * sine(phase));
        float value = color.process(dry, sine, hz / rate).l;
        if (i >= frames) {
            for (int j=0; j<2; ++j) {
                float angle = (1+2*j)*phase;
                real[j] += value * sine(angle);
                imag[j] += value * sine(angle+.25f);
            }
        }
    }
    return 20*std::log10(std::hypot(real[1],imag[1]) / std::hypot(real[0],imag[0]));
}
}
int main() {
    layerClock();
    double h3 = grainH3();
    std::printf("Full-grain sine H3 relative to the fundamental %.2f dB\n", h3);
    assert(h3 < -36);
    for (int patch : {1, 4, 3, -1, 16}) {
        Reading a = probe(patch);
        const char *name = patch == 1 ? "Prism" : patch == 4 ? "Drift" : patch == 3 ? "Koto"
                                 : patch < 0 ? "Pacific Glass" : "Undertow";
        std::printf("%13s peak %.3f rms %.2f dB high %.2f dB attack high %.2f dB side %.2f dB\n",
                    name, a.peak, a.rms(), a.treble(), a.attack(), a.width());
        assert(a.treble() < -33 && a.attack() < -32);
        // Keep the voice bright enough to carry stereo modulation and
        // retain its attack energy after cleaning the top octave.
        assert(a.width() > -16 && a.rms() > -17 && a.peak < 1.7f);
    }
}
