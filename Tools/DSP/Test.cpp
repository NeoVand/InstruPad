// Standalone checks. Run Tools/DSP/test.sh from a checkout.
#include "Resonator.h"
#include <algorithm>
#include <array>
#include <cassert>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <thread>
#include <vector>

extern "C" void testColor(void);

namespace {
constexpr int rate = 48000;
constexpr int chunk = 128;
struct Measurement {
    float peak = 0;
    double squares = 0, left = 0, right = 0;
    int n = 0, crossings = 0;
    float last = 0;
    void add(float l, float r) {
        assert(std::isfinite(l) && std::isfinite(r));
        peak = std::max({peak, std::abs(l), std::abs(r)});
        assert(peak <= .94f);
        left += l*l;
        right += r*r;
        squares += (l*l + r*r) * .5;
        if (last <= 0 && l > 0) ++crossings;
        last = l;
        ++n;
    }
    float rms() const { return std::sqrt(squares/n); }
    float hz() const { return float(crossings) * rate / n; }
};

Measurement render(RSynth *s, int frames) {
    Measurement m;
    std::array<float, chunk> l, r;
    while (frames > 0) {
        int n = std::min(chunk, frames);
        rsRender(s, l.data(), r.data(), n);
        for (int i=0; i<n; ++i) m.add(l[i],r[i]);
        frames -= n;
    }
    return m;
}

void voices() {
    RSynth *s = rsCreate(rate);
    for (int patch=0; patch<12; ++patch) {
        rsOn(s, 1, patch, 60, .7f, .58f, .52f, .85f, 0);
        auto held = render(s, rate/2);
        rsOff(s, 1);
        auto tail = render(s, rate/3);
        std::printf("patch %2d   RMS %5.1f dB   peak %5.1f dB   tail %5.1f dB\n",
                    patch, 20*std::log10(held.rms()), 20*std::log10(held.peak), 20*std::log10(tail.rms()));
        assert(held.rms() > .015f && held.rms() < .3f);
        assert(tail.peak > .002f);
        rsPanic(s);
        assert(render(s, chunk).peak == 0 && rsPeak(s) == 0);
    }
    // A quick tap entirely within one audio buffer must still sound.
    rsOn(s, 3, 0, 60, .7f, .58f, .52f, .85f, 0);
    rsOff(s, 3);
    assert(render(s, 3101).peak > .02f);
    rsDestroy(s);
}

void sampler() {
    auto *s = rsCreate(rate);
    float sample[1200];
    for (int i=0; i<1200; ++i) sample[i] = .17f * std::sin(2*M_PI*440*i/rate);
    assert(!rsAddSample(s, 12, 69, rate, sample, 1200, 0, 1200, 1201));
    assert(rsAddSample(s, 12, 69, rate, sample, 1200, 0, 0, 1200));
    std::fill_n(sample, 1200, 0.f);
    auto c = rsDefaults();
    c.reverb = c.delay = c.vibrato = c.drive = c.compression = 0;
    rsSet(s,c);
    render(s, rate/4);
    assert(!rsAddSample(s, 12, 69, rate, sample, 1200, 0, 0, 1200));

    rsOn(s, 33, 12, 69, .8f, .25f, .5f, .9f, 0);
    render(s, 2400);
    auto quiet = render(s, rate/2);
    assert(std::abs(quiet.hz() - 440) <= 2.f);
    rsMove(s, 33, 81, .95f, .9f);
    render(s, 3000);
    auto loud = render(s, rate/2);
    assert(std::abs(loud.hz() - 880) <= 2.f && loud.rms() > 1.75f * quiet.rms());
    rsLevel(s, 33, .5f, -1);
    render(s, rate/5);
    auto panned = render(s, rate/5);
    assert(panned.left > .01 && panned.right < 1e-6);
    rsOff(s, 33);
    render(s, rate);
    assert(render(s, rate/10).peak < 1e-4f);

    // Compare the same sustained sample at identical ages. Changing level
    // must preserve the range of a quiet strike all the way up to forte.
    auto swell = [&](float velocity) {
        rsPanic(s);
        rsTouchOn(s, 34, 12, 69, velocity, .75f, .5f, .9f, 0, .01f);
        assert(render(s, 64).peak > 0);
        render(s, rate/10);
        auto soft = render(s, rate/10);
        rsTouchMove(s, 34, 69, .75f, .5f, 1);
        render(s, rate/10);
        auto full = render(s, rate/10);
        assert(full.rms() > .05f && full.rms() > 90 * soft.rms());
        rsTouchMove(s, 34, 69, .75f, .5f, 0);
        render(s, rate/5);
        assert(render(s, rate/10).peak < 1e-6f);
        return full.rms();
    };
    auto gentle = swell(.01f);
    auto firm = swell(1);
    assert(std::abs(gentle - firm) < .001f);

    // Even full energy, bloom and modulation cannot lift a silent contact.
    rsPanic(s);
    rsTouchOn(s, 35, 16, 60, 1, 1, 1, 1, 0, 0);
    rsColor(s, 35, {1,1,1,1,1,1,1,1,1,.7f,.5f,.4f,.3f,.2f,.2f,.1f,1,1,1,1,1,1,1,1,1,1,1,55,64});
    assert(render(s, rate/10).peak == 0);
    rsTouchMove(s, 35, 60, 1, 1, .5f);
    assert(render(s, rate/10).peak > .01f);
    rsDestroy(s);
}

void spentMallet() {
    auto *s = rsCreate(rate);
    auto c = rsDefaults();
    c.reverb = c.delay = c.drive = c.compression = 0;
    rsSet(s,c);
    render(s,rate/4);
    rsTouchOn(s,1,5,60,.7f,.8f,.4f,.8f,0,.7f);
    render(s,4*rate);
    assert(render(s, rate/10).peak < 1e-5f);
    RSColor layer{};
    layer.bodyLayer = 1;
    rsColor(s,1,layer);
    assert(render(s,rate/8).rms() > .005f);
    rsOff(s,1);
    render(s,rate);
    assert(render(s,rate/8).peak < 1e-5f);
    rsDestroy(s);
}

void gridClock() {
    auto *s = rsCreate(rate);
    auto c = rsDefaults();
    c.reverb = c.delay = c.drive = c.compression = c.vibrato = 0;
    c.bpm = 120;
    c.delaySeconds = .117f;
    rsSet(s, c);
    rsGrid(s, 12.125);
    assert(rsGridBeat(s) == 0);
    assert(render(s, rate/8).peak == 0);
    assert(std::abs(rsGridBeat(s) - 12.375) < 1e-10);
    c.bpm = 97.125f;
    rsSet(s, c);
    render(s, 127);
    assert(std::abs(rsGridBeat(s) - (12.375 + 127.0*c.bpm/(60*rate))) < 1e-10);
    const double far = 400000000.375;
    rsGrid(s, far);
    render(s, rate);
    assert(std::abs(rsGridBeat(s) - (far + c.bpm/60.0)) < 1e-7);
    c.bpm = 120;
    rsSet(s, c);
    rsGrid(s, -.125);
    rsGrid(s, INFINITY);
    render(s, rate/8);
    assert(std::abs(rsGridBeat(s) - .125) < 1e-7);

    // A pulse on pan: a fresh strike starts right, but the shared clock
    // is in its left half. Edit the running note, then seek under it.
    RSShape shape{.5f,.5f,.5f,.5f,0,.68f,.16f,.5f,2,1,1,1,0};
    auto strike = [&] {
        rsSynthOn(s, 24, 5, 60, .75f, .7f, .5f, .6f, 0, -1, shape, RSLead, false, {}, -1, 0);
    };
    rsGrid(s, .625);
    strike();
    auto local = render(s, rate/20);
    assert(local.right > local.left * 20);
    shape.grid = 1;
    rsShape(s, 24, shape);
    render(s, rate/20);
    auto synced = render(s, rate/20);
    assert(synced.left > synced.right * 20);
    rsGrid(s, .125);
    render(s, rate/20);
    auto moved = render(s, rate/20);
    assert(moved.right > moved.left * 20);

    // Panic wins in queue order. Rests advance the grid before note-on.
    rsGrid(s, .5);
    rsPanic(s);
    render(s, 3*rate/8);
    assert(std::abs(rsGridBeat(s) - .75) < 1e-10);
    strike();
    auto late = render(s, rate/20);
    assert(late.left > late.right * 20);
    rsDestroy(s);
}

void stress() {
    auto *s = rsCreate(rate);
    auto c = rsDefaults();
    c.master = c.reverb = c.feedback = c.delay = c.drive = 1;
    c.delaySeconds = .03f;
    rsSet(s, c);
    for (int i=0; i<48; ++i) rsOn(s,i,0,42+i,1,1,1,1,0);
    auto now = [] { return std::chrono::steady_clock::now(); };
    auto before = now();
    auto audio = render(s, 2*rate);
    double ratio = std::chrono::duration<double>(now() - before).count() / 2;
    std::printf("48 simultaneous Halo voices, 128-frame buffers, %.1f%% of realtime, peak %.3f\n",
                ratio * 100, audio.peak);
    assert(audio.rms() > .01f);
    for (int i=0; i<12000; ++i) rsOn(s, i, i%12, 62, .85f, 1, .9f, 1, 0);
    assert(render(s, chunk).peak == 0);

    // Two concurrent producers with independent note IDs and a stats reader.
    auto produce = [&](int offset) {
        for (int i=0; i<50000; ++i) {
            rsOn(s,offset+i, i%12, i%160, 1, 1, 1, .8f, 0);
            rsMove(s,offset+i,i%128,-1.0f, .4f);
            rsColor(s,offset+i, {1,2,-1,1,1,1,1,1,.7f,1,1,.8f,1,1,.2f,1,1,1,1,2,2,2,-1,2,-2,2,2,-1,155});
            rsOff(s,offset+i-40);
        }
    };
    std::thread gestures(produce,100), keyboard(produce,100000);
    std::thread reader([&] {
        for (int i=0; i<1000; ++i) {
            auto stats = rsRenderStats(s);
            assert(stats.count == 256 && stats.current <= stats.peak && stats.p95 <= stats.peak);
        }
    });
    render(s, rate/4);
    gestures.join();
    keyboard.join();
    reader.join();
    rsPanic(s);
    assert(render(s, chunk).peak == 0);
    rsDestroy(s);
}

// Time only rsRender (including queue drain), with 120 Hz note updates and
// example prediction vectors. Does not include inference, Core Audio or UI.
enum class Workload { Original, Spectral, Undertow, Note, Grid };
void benchmark(int size, Workload workload) {
    const bool color = workload != Workload::Original;
    const bool direct = workload == Workload::Undertow;
    const bool grid = workload == Workload::Grid;
    const bool editor = grid || workload == Workload::Note;
    const char* label = grid ? "synth+Grid" : editor ? "synth+LFO" : direct ? "Undertow" :
                        color ? "spectral" : "original";
    using Clock = std::chrono::steady_clock;
    auto *s = rsCreate(rate);
    std::array<float, chunk> l, r;
    std::vector<double> ratios;
    double total = 0;
    constexpr int pitches[] = {38,45,49,52,57,62,66,69,74,78};
    constexpr int patches[] = {2,0,10};
    int nextUpdate = 0, nextClock = 0;
    for (int t=0; t<rate*8; t+=size) {
        // Worst case for clock traffic: a phase correction for every
        // MIDI tick. Dotted and triplet waves also cross one-bar wraps.
        if (grid && t >= nextClock) {
            constexpr int quarter = rate * 60 / 96;
            rsGrid(s, (t % (4*quarter)) / double(quarter));
            nextClock += quarter / 24;
        }
        if (t >= nextUpdate) {
            for (int finger=0; finger<10; ++finger) {
                float phase = .75f*finger + 3.1f*t/rate;
                float pressure = .57f + .33f*std::sin(phase);
                float slide = .54f + .38f*std::cos(phase);
                float midi = pitches[finger] + .4f*std::sin(phase*3);
                for (int layer=0; layer<3; ++layer) {
                    int id = 3*finger + layer;
                    float note = midi + (layer == 2 ? 12 : 0);
                    if (!t && editor) {
                        RSShape shape{.4f,.3f,.62f,.57f,2,.53f,.43f,.64f,1,0,.32f,.75f,0};
                        if (grid) {
                            shape.grid = 1;
                            shape.wave = layer == 0 ? 4 : layer == 1 ? 5 : 1;
                            shape.target = layer == 0 ? 3 : layer == 1 ? 1 : 0;
                            shape.beats = layer == 0 ? 1.f / 3.f : layer == 1 ? .75f : 4.f;
                        }
                        rsSynthOn(s,id,25+id%9,note,.75f,pressure,slide,.4f,0,-1,shape,RSLead,false,{},0,0);
                    } else if (!t) rsOn(s,id,direct ? 16 : patches[layer],note,.75f,pressure,slide,.4f,0);
                    else rsMove(s,id,note,pressure,slide);
                    if (color) rsColor(s,id,{.93f,pressure,slide,.3f,.35f,.72f,.3f,.52f,
                                             1,slide,.44f,pressure,.21f,.15f,.09f,.08f,
                                             std::min(1.f,t/(rate*1.5f)), slide, .8f,
                                             .5f + .5f*std::sin(phase*10), slide, pressure, slide,
                                             std::sin(phase*10), .5f*std::cos(phase*10), .25f*std::sin(phase*10),
                                             .5f + .5f*std::sin(phase*2),
                                             finger == 5 ? 57.f : 0.f, finger == 5 ? 66.f : 0.f});
                }
            }
            nextUpdate += rate/120;
        }
        auto start = Clock::now();
        rsRender(s,l.data(),r.data(),size);
        double ratio = std::chrono::duration<double>(Clock::now()-start).count()*rate/size;
        total += ratio;
        ratios.push_back(ratio);
        for (int j=0; j<size; ++j) assert(std::isfinite(l[j]) && std::isfinite(r[j]));
    }
    const auto worst = std::max_element(ratios.begin(), ratios.end());
    const double worstAt = double(worst - ratios.begin()) * size / rate;
    const auto misses = std::count_if(ratios.begin(), ratios.end(), [](double x) { return x > 1; });
    const double first = ratios.front();
    std::sort(ratios.begin(), ratios.end());
    auto stats = rsRenderStats(s);
    assert(stats.count == 256 && stats.average > 0 && stats.peak >= stats.p95);
    double avg = total / ratios.size();
    double p95 = ratios[(ratios.size()*95 - 1) / 100];
    std::printf("30 voices %3d frames %s   avg %5.2f%%  p95 %5.2f%%  max %6.2f%%  "
                "(avg %.1f us, p95 %.1f us, onset %.1f us, worst at %.3fs, %lld over deadline)\n", size, label,
                100*avg, 100*p95, 100*ratios.back(), 1e6*avg*size/rate, 1e6*p95*size/rate,
                1e6*first*size/rate, worstAt, static_cast<long long>(misses));
    rsDestroy(s);
}
} // namespace

int main() {
    assert(!rsCreate(0));
    voices();
    sampler();
    testColor();
    spentMallet();
    gridClock();
    stress();
    for (int n : {64,128}) {
        for (auto workload : {Workload::Original, Workload::Spectral, Workload::Undertow,
                              Workload::Note, Workload::Grid})
            benchmark(n, workload);
    }
    std::puts("Passed");
}
