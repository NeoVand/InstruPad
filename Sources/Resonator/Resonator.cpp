#include "Voice.hpp"
#include "Space.hpp"
#include "Soundboard.hpp"
#include <atomic>
#include <mach/mach_time.h>
#include <os/lock.h>

using namespace rs;

namespace {
enum class Action { On, Move, Level, Off, Ring, Panic, Set, Color, Shape, Grid };
struct Command {
    Action action;
    int id = 0, patch = 0;
    float velocity = 0; // Strike strength for On, damper opening for Ring.
    Expression e{};
    RSControls settings{};
    RSColor color{};
    bool finger = false;
    int hand = -1;
    float link = 0;
    RSPart part = RSLead;
    RSShape shape = neutralShape;
    double position = 0;
};

// Producers serialize writes. The audio thread takes a bounded snapshot.
// Preserve queue room for note-offs even during an extreme gesture flood.
class Queue {
    static constexpr unsigned size = 4096;
    Command events[size]{};
    alignas(64) std::atomic<unsigned> head{0};
    alignas(64) std::atomic<unsigned> tail{0};
    std::atomic<bool> reset{false};
    alignas(64) os_unfair_lock writeLock = OS_UNFAIR_LOCK_INIT;
    void enqueue(const Command& event) {
        unsigned h = head.load(std::memory_order_relaxed);
        unsigned used = h - tail.load(std::memory_order_acquire);
        if (used >= size-128 && (event.action == Action::Move || event.action == Action::Level ||
                                 event.action == Action::Color || event.action == Action::Shape))
            return;
        if (used >= size) {
            reset.store(true, std::memory_order_release);
            return;
        }
        events[h % size] = event;
        head.store(h + 1, std::memory_order_release);
    }
public:
    void push(const Command& event) {
        os_unfair_lock_lock(&writeLock);
        enqueue(event);
        os_unfair_lock_unlock(&writeLock);
    }
    template<typename F> void drain(F apply) {
        unsigned t = tail.load(std::memory_order_relaxed);
        unsigned until = head.load(std::memory_order_acquire);
        if (reset.exchange(false, std::memory_order_acq_rel)) {
            // A producer may have filled the queue after our first snapshot.
            // Drop the entire overrun, including any unmatched note-ons.
            until = head.load(std::memory_order_acquire);
            apply(Command{Action::Panic});
        } else {
            for (; t != until; ++t) apply(events[t % size]);
        }
        tail.store(until, std::memory_order_release);
    }
};
static_assert(std::atomic<unsigned>::is_always_lock_free && std::atomic<float>::is_always_lock_free);

// The render callback publishes one timestamp delta. The reader performs
// statistics on its own stack. An extra half-ring allows for concurrent writes.
struct RenderHistory {
    static constexpr unsigned window = 256;
    std::atomic<float> history[window * 2]{};
    std::atomic<uint64_t> sequence{0};
    double framesPerTick;
    explicit RenderHistory(float rate) {
        mach_timebase_info_data_t scale;
        mach_timebase_info(&scale);
        framesPerTick = 1e-9 * rate * scale.numer / scale.denom;
    }
    void record(uint64_t start, int frames) {
        float ratio = float((mach_absolute_time() - start) * framesPerTick / frames);
        auto n = sequence.load(std::memory_order_relaxed);
        history[n % (2*window)].store(ratio, std::memory_order_relaxed);
        sequence.store(n+1, std::memory_order_release);
    }
    RSRenderStats snapshot() const {
        auto n = sequence.load(std::memory_order_acquire);
        unsigned count = unsigned(std::min<uint64_t>(n, window));
        if (!count) return {};
        float values[window], sum = 0;
        for (unsigned i=0; i<count; ++i) {
            values[i] = history[(n-1-i) % (2*window)].load(std::memory_order_relaxed);
            sum += values[i];
        }
        float current = values[0];
        std::sort(values, values+count);
        return {current, sum/count, values[count-1], values[(95*count-1)/100], count};
    }
};
static_assert(std::atomic<uint64_t>::is_always_lock_free && std::atomic<double>::is_always_lock_free);

// One writer, independent display channels. Keep the atomics outside the
// inner render loops and never wait for a reader to catch up.
struct LightMeters {
    RSLights levels{};
    unsigned phase = 0;
    std::atomic<float> published[6]{};

    void decayPeaks(float scale) {
        levels.a *= scale;
        levels.b *= scale;
        levels.c *= scale;
        levels.echo *= scale;
        levels.reverb *= scale;
        // The compressor already has a release envelope.
    }
    void publish() {
        const float values[] = {levels.a, levels.b, levels.c, levels.echo, levels.reverb, levels.compression};
        // Let the display settle to exact silence after a feedback tail.
        for (int i=0; i<6; ++i)
            published[i].store(values[i] < 1.e-7f ? 0.f : values[i], std::memory_order_relaxed);
    }
    RSLights read() const {
        auto get = [&](unsigned i) { return published[i].load(std::memory_order_relaxed); };
        return {get(0), get(1), get(2), get(3), get(4), get(5)};
    }
};
} // namespace

struct RSynth {
    const float rate;
    SineTable sine;
    Queue queue;
    std::atomic<float> meter{0};
    std::atomic<float> resonance{0};
    Soundboard board;
    LightMeters lights;
    std::atomic<bool> rendering{false};
    float peak = 0, beat = 0;
    double grid = 0, gridError = 0;
    std::atomic<double> gridMeter{0};
    Space effects;
    RenderHistory timing;
    std::vector<Sample> samples;
    std::array<Voice, 48> voices;
    // A full replacement chord can displace every slot in a single callback.
    // Preserve all short fades even on 10-finger, three-layer rearticulations.
    std::array<Voice, 48> stealing;
    uint32_t seed = 382937, nextSteal = 0;
    bool configured = false;
    RSControls controls = rsDefaults(), target = rsDefaults();

    explicit RSynth(float rate) : rate(rate), effects(rate), timing(rate) {}

    void noteOn(int id, int patch, float midi, float velocity, float pressure,
                float slide, float gain, float pan, float touchLevel = -1, RSPart part = RSLead) {
        Command c{Action::On, id, std::max(0,patch), clamp(velocity),
            {clamp(midi,0,127), clamp(pressure), clamp(slide), clamp(gain), clamp(pan,-1,1), touchLevel}};
        c.part = part;
        queue.push(c);
    }
    void move(int id, float midi, float pressure, float slide, float touchLevel = -1) {
        queue.push({Action::Move, id, 0, 0,
            {clamp(midi,0,127), clamp(pressure), clamp(slide), 0, 0, touchLevel}});
    }

    Voice *find(int id) {
        for (auto &v : voices) if (v.active && v.held && v.id == id) return &v;
        return nullptr;
    }
    Voice& allocate() {
        Voice *victim = nullptr;
        for (auto &v : voices) {
            if (!v.active) return v;
            if (!victim || (victim->held && !v.held) ||
                (victim->held == v.held && (v.held ? v.age > victim->age : v.peak < victim->peak)))
                victim = &v;
        }
        // Let a stolen note die away for a few ms instead of cutting at an
        // arbitrary point in its waveform.
        Voice &fade = stealing[nextSteal++ % stealing.size()];
        fade = *victim;
        fade.held = false;
        return *victim;
    }

    void command(const Command &c) {
        switch (c.action) {
        case Action::On: {
            // Only this finger's strings share a damper. Other layers,
            // other hands and the replay of the same passage stay separate.
            for (auto& v : voices)
                if (v.active && v.id == c.id && v.ringMix >= 0) v.crossing(c.e.midi);
            bool patchChange = false;
            if (auto *v = find(c.id)) {
                patchChange = v->patch != c.patch;
                v->held = false;
                v->restruck = true;
            }
            seed = seed * 1664525u + 1013904223u;
            Voice &next = allocate();
            next.start(c.id, c.patch, c.e, c.velocity, seed, rate, samples);
            next.patchChange = patchChange;
            next.shaper.set(c.shape, true);
            next.part = c.part;
            board.connect(int(&next - voices.data()), c.hand, c.link, true);
            if (c.finger) next.express(c.color, true);
            break;
        }
        case Action::Move:
            if (auto *v = find(c.id)) {
                v->target.midi = c.e.midi;
                if (c.e.touchLevel >= 0 && (!c.finger || c.hand >= 0)) v->retarget(c.e.midi, samples);
                if (c.finger) {
                    v->target.gain = c.e.gain;
                    v->target.pan = c.e.pan;
                    v->express(c.color, v->age == 0);
                    board.connect(int(v - voices.data()), c.hand, c.link, false);
                }
                v->target.force = c.e.force;
                v->target.slide = c.e.slide;
                if (v->target.touchLevel >= 0 && c.e.touchLevel >= 0)
                    v->target.touchLevel = c.e.touchLevel;
            }
            break;
        case Action::Level:
            if (auto *v = find(c.id)) {
                v->target.gain = c.e.gain;
                v->target.pan = c.e.pan;
            }
            break;
        case Action::Shape:
            if (auto *v = find(c.id)) v->shaper.set(c.shape, false);
            break;
        case Action::Color:
            if (auto *v = find(c.id)) v->express(c.color, v->age == 0);
            break;
        case Action::Off:
            if (auto *v = find(c.id)) v->held = false;
            break;
        case Action::Ring:
            if (auto *v = find(c.id)) v->ring(c.velocity);
            break;
        case Action::Panic:
            for (auto &v : voices) v.active = false;
            for (auto &v : stealing) v.active = false;
            effects.clear();
            board.clear();
            resonance.store(0, std::memory_order_relaxed);
            lights.levels = {};
            beat = peak = 0;
            grid = gridError = 0;
            break;
        case Action::Grid:
            grid = c.position;
            gridError = 0;
            break;
        case Action::Set:
            target = c.settings;
            if (!configured) {
                controls.chords = target.chords;
                controls.duet = target.duet;
                configured = true;
            }
            break;
        }
    }

    float follow(float a, float b, float k) {
        return std::abs(a-b) < 1e-5f ? b : lerp(a,b,k);
    }
    void smooth(float k) {
        controls.master = follow(controls.master, target.master, k);
        controls.tone = follow(controls.tone, target.tone, k);
        controls.attack = follow(controls.attack, target.attack, k);
        controls.release = follow(controls.release, target.release, k);
        controls.vibrato = follow(controls.vibrato, target.vibrato, k);
        controls.reverb = follow(controls.reverb, target.reverb, k);
        controls.delay = follow(controls.delay, target.delay, k);
        controls.feedback = follow(controls.feedback, target.feedback, k);
        controls.compression = follow(controls.compression, target.compression, k);
        controls.drive = follow(controls.drive, target.drive, k);
        controls.chords = follow(controls.chords, target.chords, k);
        controls.duet = follow(controls.duet, target.duet, k);
        controls.delaySeconds = target.delaySeconds;
        controls.bpm = target.bpm;
    }
};

RSControls rsDefaults(void) {
    return {.76f, .56f, .20f, .42f, .20f, .29f, .18f, .37f, .33f, .09f, .375f, 1.f, 1.f, 96.f};
}

RSynth *rsCreate(double sampleRate) {
    if (!std::isfinite(sampleRate) || sampleRate < 8000 || sampleRate > 384000) return nullptr;
    return new RSynth(float(sampleRate));
}

void rsDestroy(RSynth *s) { delete s; }
int32_t rsLatencyFrames(RSynth *s) { return s ? s->effects.latency() : 0; }
RSRenderStats rsRenderStats(RSynth *s) { return s ? s->timing.snapshot() : RSRenderStats{}; }

bool rsAddSample(RSynth *s, int32_t patch, float rootMIDI, double sampleRate,
                 const float *mono, int32_t count, int32_t start, int32_t loopStart, int32_t loopEnd) {
    if (!s || s->rendering.load() || patch < 12 || !mono || start < 0 || count <= start ||
        !std::isfinite(rootMIDI) || rootMIDI < -1 || rootMIDI > 128 ||
        !std::isfinite(sampleRate) || sampleRate < 8000 || sampleRate > 384000) return false;
    if (!loopStart && !loopEnd) loopStart = loopEnd = count;
    else if (loopEnd <= loopStart || loopEnd > count || loopStart < start) return false;
    Sample sample{patch, start, loopStart, loopEnd, rootMIDI, float(sampleRate), {}};
    sample.data.reserve(count);
    for (int i=0; i<count; ++i) sample.data.push_back(clamp(mono[i], -1, 1));
    s->samples.push_back(std::move(sample));
    return true;
}

void rsPartOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
              float pressure, float slide, float gain, float pan, RSPart part) {
    if (s) s->noteOn(id, patch, midi, velocity, pressure, slide, gain, pan, -1, part);
}

void rsOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity, float pressure,
          float slide, float gain, float pan) {
    if (s) s->noteOn(id, patch, midi, velocity, pressure, slide, gain, pan);
}
void rsMove(RSynth *s, int32_t id, float midi, float pressure, float slide) {
    if (s) s->move(id, midi, pressure, slide);
}
void rsTouchOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity, float pressure,
               float slide, float gain, float pan, float level) {
    if (s) s->noteOn(id, patch, midi, velocity, pressure, slide, gain, pan, clamp(level));
}
void rsTouchMove(RSynth *s, int32_t id, float midi, float pressure, float slide, float level) {
    if (s) s->move(id, midi, pressure, slide, clamp(level));
}
static RSColor normalized(RSColor c) {
    return {
        clamp(c.mix), clamp(c.energy), clamp(c.focus), clamp(c.grain),
        clamp(c.air), clamp(c.width), clamp(c.vibrato), clamp(c.body),
        clamp(c.h1), clamp(c.h2), clamp(c.h3), clamp(c.h4),
        clamp(c.h5), clamp(c.h6), clamp(c.h7), clamp(c.h8),
        clamp(c.bloom), clamp(c.speed), clamp(c.tremolo), clamp(c.pulse), clamp(c.manual),
        clamp(c.bodyLayer), clamp(c.airLayer),
        clamp(c.motionTone, -1, 1), clamp(c.motionPan, -1, 1), clamp(c.motionPulse, -1, 1),
        clamp(c.aftertouch), clamp(c.bowPitch, 0, 127), clamp(c.windPitch, 0, 127)};
}
void rsSynthOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
               float pressure, float slide, float gain, float pan, float level,
               RSShape shape, RSPart part, bool shaped, RSColor color, int32_t hand, float link) {
    if (!s) return;
    Command c{Action::On, id, patch, clamp(velocity),
        {clamp(midi,0,127), clamp(pressure), clamp(slide), clamp(gain), clamp(pan,-1,1),
         level < 0 ? -1.f : clamp(level)}, {}, normalized(color), shaped, hand,
         hand >= 0 ? clamp(link) : 0.f, part};
    c.shape = shape;
    s->queue.push(c);
}
void rsShape(RSynth *s, int32_t id, RSShape shape) {
    if (!s) return;
    Command c{Action::Shape, id};
    c.shape = shape;
    s->queue.push(c);
}
void rsColor(RSynth *s, int32_t id, RSColor c) {
    if (s) s->queue.push({Action::Color, id, 0, 0, {}, {}, normalized(c)});
}
void rsFinger(RSynth *s, int32_t id, bool strike, int32_t patch, float midi, float velocity,
              float pressure, float slide, float gain, float pan, float level,
              RSColor color, int32_t hand, float link) {
    if (!s) return;
    s->queue.push({strike ? Action::On : Action::Move, id, std::max(0,patch), clamp(velocity),
        {clamp(midi,0,127), clamp(pressure), clamp(slide), clamp(gain), clamp(pan,-1,1), clamp(level)},
        {}, normalized(color), true, hand, hand >= 0 ? clamp(link) : 0.f});
}
void rsMotionSpectrum(RSColor c, float *outEight) {
    if (!outEight) return;
    c.mix = clamp(c.mix);
    c.motionTone = clamp(c.motionTone, -1, 1);
    c.aftertouch = clamp(c.aftertouch);
    float h[] = {c.h1, c.h2, c.h3, c.h4, c.h5, c.h6, c.h7, c.h8};
    const Articulation art(c);
    art.sweep(h);
    art.press(h);
    std::copy_n(h, 8, outEight);
}
void rsLevel(RSynth *s, int32_t id, float gain, float pan) {
    if (s) s->queue.push({Action::Level, id, 0, 0, {0,0,0,clamp(gain),clamp(pan,-1,1)}});
}
void rsOff(RSynth *s, int32_t id) {
    if (s) s->queue.push({Action::Off, id});
}
void rsRing(RSynth *s, int32_t id, float openness) {
    if (s) s->queue.push({Action::Ring, id, 0, clamp(openness)});
}
void rsPanic(RSynth *s) {
    if (s) s->queue.push({Action::Panic});
}
void rsGrid(RSynth *s, double beat) {
    if (!s || !std::isfinite(beat)) return;
    Command c{Action::Grid};
    c.position = std::fmod(beat, gridPeriod);
    if (c.position < 0) c.position += gridPeriod;
    if (c.position >= gridPeriod) c.position = 0;
    s->queue.push(c);
}
double rsGridBeat(RSynth *s) { return s ? s->gridMeter.load(std::memory_order_relaxed) : 0; }
void rsSet(RSynth *s, RSControls c) {
    if (s) s->queue.push({Action::Set, 0, 0, 0, {}, {
        clamp(c.master), clamp(c.tone), clamp(c.attack), clamp(c.release), clamp(c.vibrato),
        clamp(c.reverb), clamp(c.delay), clamp(c.feedback), clamp(c.compression), clamp(c.drive),
        clamp(c.delaySeconds, .03f, 1.5f), clamp(c.chords), clamp(c.duet), clamp(c.bpm, 20, 300)}});
}
float rsPeak(RSynth *s) { return s ? s->meter.load(std::memory_order_relaxed) : 0; }
float rsResonance(RSynth *s) { return s ? s->resonance.load(std::memory_order_relaxed) : 0; }
RSLights rsLights(RSynth *s) { return s ? s->lights.read() : RSLights{}; }

void rsRender(RSynth *s, float *left, float *right, int32_t frames) {
    if (!s || !left || !right || frames <= 0) return;
    uint64_t start = mach_absolute_time();
    s->rendering.store(true, std::memory_order_release);
    s->queue.drain([s](const Command& c) { s->command(c); });
    s->board.prepare(s->voices);
    float ring = rsResonance(s) * std::exp(-frames / (.08f * s->rate));
    std::fill_n(left, frames, 0.f);
    std::fill_n(right, frames, 0.f);
    s->peak *= std::exp(-frames / (.18f * s->rate));
    auto& lights = s->lights.levels;
    s->lights.decayPeaks(std::exp(-frames / (.10f * s->rate)));
    for (int i=0; i<frames; i+=16) {
        const int n = std::min(16, frames-i);
        s->smooth(1 - std::exp(-n / (.010f * s->rate)));
        // Sample a rotating frame in each slice without reordering the mix
        // or rendering a second time. ID = 4 * signed hit ID + layer, even
        // on loop playback. Slot 3 collects the metronome (-1) separately.
        const int tap = i + std::min(n - 1, int(s->lights.phase));
        s->lights.phase = (s->lights.phase + 5) & 15;
        Stereo layer[4]{};
        s->board.begin(n);
        auto render = [&](Voice& v, bool stealing) {
            const Stereo before{left[tap], right[tap]};
            if (!stealing && s->board.linked(int(&v - s->voices.data()))) {
                float dl[16]{}, dr[16]{};
                v.render(dl, dr, n, s->rate, s->sine, s->controls, s->beat, false, s->samples, s->grid);
                s->board.capture(int(&v - s->voices.data()), left+i, right+i, dl, dr, n);
            } else {
                v.render(left+i, right+i, n, s->rate, s->sine, s->controls, s->beat, stealing, s->samples, s->grid);
            }
            auto& sum = layer[unsigned(v.id) & 3];
            sum.l += left[tap] - before.l;
            sum.r += right[tap] - before.r;
        };
        for (auto &v : s->voices) if (v.active) render(v, false);
        for (auto &v : s->stealing) if (v.active) render(v, true);
        ring = std::max(ring, s->board.mix(s->voices, s->sine, s->rate, left+i, right+i, n));
        auto peak = [](Stereo p) { return std::max(std::abs(p.l), std::abs(p.r)); };
        lights.a = std::max(lights.a, peak(layer[0]));
        lights.b = std::max(lights.b, peak(layer[1]));
        lights.c = std::max(lights.c, peak(layer[2]));
        for (int j=i; j<i+n; ++j) {
            Stereo out = s->effects.process({left[j],right[j]}, s->rate, s->sine, s->controls, lights);
            left[j] = out.l; right[j] = out.r;
            s->peak = std::max({s->peak, std::abs(out.l), std::abs(out.r)});
        }
        s->beat += n / (s->rate * s->controls.delaySeconds);
        if (s->beat >= 8) s->beat -= 8;
        // Carry sub-ULP increments across blocks after long seeks. This
        // clock runs even in silence and is independent of the echo delay.
        const double add = double(n) * s->controls.bpm / (60.0 * s->rate) - s->gridError;
        const double next = s->grid + add;
        s->gridError = (next - s->grid) - add;
        s->grid = next >= gridPeriod ? next - gridPeriod : next;
    }
    s->meter.store(s->peak, std::memory_order_relaxed);
    s->gridMeter.store(s->grid, std::memory_order_relaxed);
    s->resonance.store(ring < 1.e-7f ? 0 : ring, std::memory_order_relaxed);
    s->lights.publish();
    s->timing.record(start, frames);
}
