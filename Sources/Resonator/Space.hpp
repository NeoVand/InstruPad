#pragma once
#include "Signals.hpp"
#include "Master.hpp"

namespace rs {

// Each line owns a fixed amount of memory. Reset invalidates old samples in O(1).
class Line {
    std::vector<float> samples;
    int cursor = 0, valid = 0;
public:
    void prepare(float size) { samples.resize(int(size) + 4); }
    void clear() { valid = 0; }
    void write(float x) {
        samples[cursor] = x;
        if (++cursor == int(samples.size())) cursor = 0;
        valid += valid < int(samples.size());
    }
    float read(float offset) const {
        int distance = int(offset);
        if (distance > valid) return 0;
        int p = cursor - distance;
        if (p < 0) p += int(samples.size());
        int q = p > 0 ? p-1 : int(samples.size())-1;
        return lerp(samples[p], distance == valid ? 0 : samples[q], offset-distance);
    }
};

class Echo {
    Line l, r;
    Stereo dark, rumble;
    float smooth = 0, low = 0, newTime = 0, oldTime = 0, progress = 1, xFade = 0;
    // Leave ordinary repeats linear. Bound the feedback line only when
    // an unusually hot transient lands on top of an existing echo.
    static float store(float x) {
        float over = std::abs(x) - 1.f;
        return over <= 0 ? x : std::copysign(1 + over / (1 + over), x);
    }
public:
    explicit Echo(float rate) {
        l.prepare(1.51f * rate);
        r.prepare(1.51f * rate);
        smooth = 1 - std::exp(-tau * 5100 / rate);
        low = 1 - std::exp(-tau * 126 / rate);
        xFade = 1.f / (.042f * rate);
    }
    void clear() {
        l.clear(); r.clear();
        dark = rumble = {};
        progress = 1;
        newTime = 0;
    }
    Stereo process(Stereo in, float frames, float wet, float feedback) {
        // Changing the subdivision doesn't sweep the pitch of existing repeats.
        if (newTime == 0) newTime = frames;
        if (progress >= 1 && std::abs(frames - newTime) > .5f) {
            oldTime = newTime;
            newTime = frames;
            progress = 0;
        }
        Stereo tap{l.read(newTime), r.read(newTime)};
        if (progress < 1) {
            tap.l = lerp(l.read(oldTime), tap.l, progress);
            tap.r = lerp(r.read(oldTime), tap.r, progress);
            progress += xFade;
        }
        dark = dark * (1 - smooth) + tap * smooth;
        rumble = rumble * (1 - low) + dark * low;
        Stereo filtered = dark + rumble * -.76f;
        l.write(store(in.l * .90f + filtered.r * (feedback * .94f)));
        r.write(store(in.r * .42f + filtered.l * (feedback * .94f)));
        return filtered * wet;
    }
};

// Unequal all-pass cascades diffuse each attack before it feeds the room.
// They have unit magnitude and do not delay the dry playing surface.
struct Diffuser {
    Line line;
    float delay = 0;
    void prepare(float rate, float time) {
        delay = std::round(rate * time);
        line.prepare(delay);
    }
    float process(float x) {
        constexpr float gain = .63f;
        float y = line.read(delay) - gain * x;
        line.write(x + gain * y);
        return y;
    }
};

class Room {
    static constexpr int n = 8;
    Line path[n], predelayL, predelayR;
    Diffuser diffusion[6];
    float phase[n]{}, step[n]{}, length[n]{}, damp[n]{}, bass[n]{};
    float absorb, low, pre, wander;
public:
    explicit Room(float rate) {
        // Unequal paths, independently modulated to break up metallic modes.
        static constexpr float times[] = {.0277f,.0311f,.0379f,.0421f,.0437f,.0473f,.0539f,.0613f};
        for (int i=0; i<n; ++i) {
            path[i].prepare((times[i] + .002f) * rate);
            phase[i] = i * .125f;
            step[i] = (.219f + .0504f * i) / rate;
            length[i] = rate * times[i];
        }
        constexpr float timesIn[] = {.00313f,.00479f,.00817f,.00269f,.00557f,.00713f};
        for (int i=0; i<6; ++i) diffusion[i].prepare(rate, timesIn[i]);
        pre = rate * .014f;
        predelayL.prepare(pre);
        predelayR.prepare(pre);
        absorb = 1 - std::exp(-tau * 5100 / rate);
        low = 1 - std::exp(-tau * 160 / rate);
        wander = rate * .00038f;
    }
    void clear() {
        for (int i=0; i<n; ++i) {
            path[i].clear();
            bass[i] = damp[i] = 0;
        }
        predelayL.clear(); predelayR.clear();
        for (auto& d : diffusion) d.line.clear();
    }
    Stereo process(Stereo in, const SineTable &sin, float wet) {
        float a = predelayL.read(pre), b = predelayR.read(pre);
        predelayL.write(in.l); predelayR.write(in.r);
        for (int i=0; i<3; ++i) {
            a = diffusion[i].process(a);
            b = diffusion[i+3].process(b);
        }
        float x[n];
        for (int i=0; i<n; ++i) {
            float tap = path[i].read(length[i] + wander * sin(phase[i]));
            phase[i] = wrap(phase[i] + step[i]);
            damp[i] = lerp(damp[i], tap, absorb);
            bass[i] = lerp(bass[i], damp[i], low);
            x[i] = damp[i] - .17f * bass[i];
        }
        Stereo out{x[0]+x[1]-x[3]+x[5]-x[7], x[2]-x[4]+x[6]+x[7]-x[1]};
        // Energy-preserving Hadamard scattering followed by loss per pass.
        for (int stride=1; stride<n; stride*=2) {
            for (int i=0; i<n; i+=2*stride) {
                for (int j=i; j<i+stride; ++j) {
                    float t = x[j];
                    x[j] = t + x[j+stride];
                    x[j+stride] = t - x[j+stride];
                }
            }
        }
        float reflection = (.838f + .092f * wet) * .35355339f;
        for (int i=0; i<n; ++i) {
            float source = (i & 1) ? a : b;
            path[i].write(x[i] * reflection + source * ((i & 2) ? .227f : -.227f));
        }
        return out * (.68f * wet);
    }
};

class Space {
    Echo echo;
    Room room;
    MixGain bus;
    PeakGuard guard;
    float dcCut;
    Stereo dc;
public:
    explicit Space(float rate) : echo(rate), room(rate), bus(rate), guard(rate) {
        dcCut = 1 - std::exp(-tau * 19 / rate);
    }
    int latency() const { return guard.latency(); }
    void clear() {
        echo.clear(); room.clear();
        bus.clear(); guard.clear(); dc = {};
    }
    Stereo process(Stereo in, float rate, const SineTable& sin, const RSControls& c, RSLights& lights) {
        dc = dc * (1 - dcCut) + in * dcCut;
        in = bus.process(in + dc * -1, c.compression, lights.compression);
        float amount = c.drive * c.drive;
        float drive = 1 + amount * 4;
        Stereo hot{sat(in.l * drive), sat(in.r * drive)};
        in = in * (1 - amount) + hot * (amount / (1 + 1.9f * amount));
        Stereo delayed = echo.process(in, c.delaySeconds * rate, c.delay, c.feedback);
        Stereo space = room.process(in + delayed * .53f, sin, c.reverb);
        lights.echo = std::max({lights.echo, std::abs(delayed.l), std::abs(delayed.r)});
        lights.reverb = std::max({lights.reverb, std::abs(space.l), std::abs(space.r)});
        Stereo mix = in * (1 - .25f * c.reverb) + delayed + space;
        return guard.process(mix * c.master);
    }
};

} // namespace rs
