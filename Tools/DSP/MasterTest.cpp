#include "Space.hpp"
#include <cassert>
#include <cstdio>

using namespace rs;

static void bursts(int rate) {
    PeakGuard guard(rate);
    int latency = guard.latency();
    assert(latency > 0 && latency <= rate * .00125);
    // An arbitrarily timed peak on one channel must move both channels
    // together, preserve the sign of an inverted side, and leave no flat top.
    for (int i=0; i<rate; ++i) {
        float s = .06f * std::sin(i * .115f);
        if (i % 787 == 0) s = 18;
        if (i % 787 == 1) s = -21;
        Stereo out = guard.process({s, -.25f*s});
        assert(std::isfinite(out.l) && std::abs(out.l) <= .78001f);
        assert(out.r == -.25f * out.l);
        if (i < latency) assert(!out.l);
        if (i == latency) assert(out.l > .3f);
    }
    guard.clear();
    for (int i=0; i<2*latency; ++i) assert(!guard.process({}).l);

    // Quarter-rate sine with peaks halfway between the samples. Check its
    // reconstructed level instead of declaring a sample ceiling sufficient.
    float peak = 0;
    for (int i=0; i<rate/2; ++i) {
        float x = (i % 4 < 2 ? 1.f : -1.f) * .70710678f;
        auto out = guard.process({0, x});
        if (i > rate/4) peak = std::max(peak, std::abs(out.r));
    }
    assert(peak > .5f && peak * std::sqrt(2.f) < .795f);
}

static void transparency() {
    constexpr int rate = 48000;
    SineTable sine;
    Space fx(rate);
    assert(fx.latency() == 30);
    RSControls controls{};
    controls.master = 1;
    controls.compression = .33f;
    controls.drive = .09f;
    controls.delaySeconds = .375f;
    double prev = 0;
    for (float input : {.04f, .12f, .24f, .5f, 1.f, 2.f, 5.f}) {
        fx.clear();
        RSLights lights{};
        double power = 0, u = 0, v = 0;
        for (int i=0; i<rate*2; ++i) {
            double angle = i * 2 * 3.141592653589793 * 439 / rate;
            auto out = fx.process(mono(input * float(std::sin(angle))), rate, sine, controls, lights);
            if (i >= rate) {
                power += double(out.l) * out.l;
                u += out.l * std::cos(angle);
                v += out.l * std::sin(angle);
            }
        }
        power /= rate;
        double fundamental = 2 * (u*u + v*v) / rate / rate;
        double residual = std::max(1e-15, (power - fundamental) / power);
        assert(power > prev && residual < 1.e-7);
        if (input == 1) std::printf("439 Hz master residual at unity input %.1f dB\n", 10*std::log10(residual));
        prev = power;
    }
}

int main() {
    for (int hz : {8000, 44100, 48000, 96000, 192000, 384000}) bursts(hz);
    transparency();
}
