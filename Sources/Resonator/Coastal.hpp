#pragma once
#include "Signals.hpp"

namespace rs {

// Native versions of the owner's calibrated Prism, Dissolve, Hard Sync and
// Simple voices, plus the resonant Bandpasser stand-in. All phase is in turns.
struct Coastal {
    using Dials = std::array<float,4>;
    float phase = 0, upper = 0, sideL = 0, sideR = 0, hpL = 0, hpR = 0, low = 0;
    float skew = 0, spread = 0, tilt = 0, ratio = 0, width = 0, second = 0, depth = 0;
    float pole = 0, drive = 0, feedback = 0, swarm = 0, sub = 0, hiss = 0, level = 1;
    float syncRatio = 1, syncIncrement = 0;
    SVF left, right;
    Coeff body{900,48000,1};
    struct Carrier {
        float phase = 0, prev = 0, prior = 0, scatter = 0, before = 0;
        // Average the hard clip across the sample interval. The midpoint
        // fallback avoids cancellation on the flat portions of the wave.
        static float integral(float x) {
            float a = std::abs(x);
            return a <= 1 ? .5f*a*a : a-.5f;
        }
        float tick(const SineTable& sin, float dt, float beta, float gain) {
            phase = wrap(phase+dt);
            float x = gain*sin(phase + beta*(prev+prior));
            float y = std::abs(x-before) < .001f ? clamp(.5f*(x+before),-1,1)
                        : (integral(x)-integral(before))/(x-before);
            before = x;
            prior = prev; prev = y;
            return y;
        }
    } a,b;
    void prepare(int patch, const SineTable& sin, const Dials& k, float step, float rate,
                 float shade, float lean, float motion, float hit, float age, float drift, int count) {
        const float bright = shade - .5f;
        const float speed = sin(drift);
        switch (patch) {
        case 25: case 32: {
            bool twin = patch == 25;
            float shape = clamp(k[0] + bright*.21f + .09f*lean);
            tilt = clamp(shape*(twin ? 2.f : 1.f));
            width = twin ? .5f - .385f*clamp((shape-.7f)/.3f) : .5f-.44f*k[1];
            second = .5f-.387f*clamp((shape-.50f)/.30f);
            depth = clamp(k[3]+.16f*motion);
            spread = (.004f+.0047f*depth)*(.44f+.55f*speed);
            ratio = k[1]*9;
            skew = .5f * std::exp2((15*k[2]+1.7f*speed*depth)/1200);
            pole = 1 - std::exp(-tau*(815-325*depth)/rate);
            level = 1 / (1 + .57f*tilt + .16f*depth);
            float noise = twin ? 0 : k[2];
            hiss = noise*noise*noise * (.25f + .30f*shade);
            sub = 1 - .82f*clamp((noise - .60f)*2.5f);
            break;
        }
        case 30: {
            // The feedback pair is evaluated at twice the output rate.
            float top = clamp((.34f-step)*5);
            drive = 1 + top*clamp(k[1]+.29f*lean)*(.44f+.46f*k[1]);
            feedback = (.686f/(2*tau))*clamp(k[2]+.31f*lean+.16f*bright)*top;
            swarm = (.003f+.10f*k[0]*k[0])*(1+.37f*motion);
            pole = 1 - std::exp(-tau*50.f/rate);
            depth = swarm*std::sqrt(3*(2-pole)/pole);
            skew = std::exp2(k[3]*34.3f/1200);
            level = .56f / (1+.28f*(drive-1)+.20f*k[0]);
            break;
        }
        case 31: {
            float formant = clamp(k[0] + .22f*bright + .24f*lean + .20f*hit);
            float to = std::max(1.f,std::min(1+7*formant,.205f/std::max(step,.00001f)));
            if (age==0) syncRatio = to;
            syncIncrement = (to-syncRatio)/count;
            sub = 2*std::pow(k[1],.8f);
            hiss = k[2]*k[2]*(.042f + .16f*hit + .05f*motion);
            pole = 1-std::exp(-tau*(10+8155*k[3]*k[3])/rate);
            level = .88f/std::sqrt(1+sub*sub+.45f*sub);
            break;
        }
        default: { // Bandpasser
            float hz = step*rate;
            float f = hz*(1.3f+6.4f*k[0])*std::exp2(1.45f*bright+.57f*lean);
            body = Coeff(f, rate, 1.75f-1.51f*k[1]);
            depth = k[3]; spread = .0008f+.008f*depth;
            float t = .075f + 2.2f*k[2]*k[2];
            level = 1 - .73f*k[2]*std::exp(-age/t);
            break;
        }
        }
    }

    static float shaped(float x, float dt, float k, float duty) {
        if (dt >= .475f) return 0;
        duty = std::max(dt, duty);
        return lerp(ramp(x,dt),-pulse(x,dt,duty),k)*clamp((.475f-dt)*11);
    }

    // Band-limit both normal saw resets and the fractional jump at the
    // master's boundary. Remove the exact mean of the last partial cycle.
    static float synced(float p, float dt, float ratio) {
        float cycles = p*ratio, q = wrap(cycles), slave = dt*ratio;
        float remainder = wrap(ratio);
        float sample = 2*q-1 + remainder*(1-remainder)/ratio;
        float since = q/slave, until = (1-q)/slave;
        if (since < 1) sample += (1-since)*(1-since);
        if (until < 1 && cycles + (1-q) <= ratio) sample -= (1-until)*(1-until);
        if (p < dt && remainder > 0) {
            float t = 1-p/dt;
            sample -= (1-remainder)*t*t;
            // The preceding full saw reset may also lie inside the kernel.
            t -= remainder/slave;
            if (t>0) sample += t*t;
        }
        if (p > 1-dt && remainder > 0) {
            float t = 1-(1-p)/dt;
            sample -= remainder*t*t;
        }
        return sample;
    }

    Stereo process(int patch, const SineTable& sin, float dt, float noise) {
        float p = phase;
        phase = wrap(p+dt);
        if (patch == 30) {
            a.scatter = lerp(a.scatter,noise,pole);
            b.scatter = lerp(b.scatter,2*std::abs(noise)-1,pole);
            float up = .5f*dt*skew*clamp(1+depth*a.scatter,.6f,1.4f);
            float down = .5f*dt/skew*clamp(1+depth*b.scatter,.6f,1.4f);
            float u = a.tick(sin,up,feedback,drive);
            float v = b.tick(sin,down,feedback,drive);
            u = .5f*(u+a.tick(sin,up,feedback,drive));
            v = .5f*(v+b.tick(sin,down,feedback,drive));
            return {(u+.53f*v)*level,(.89f*u+.68f*v)*level};
        }
        if (patch == 31) {
            syncRatio += syncIncrement;
            float x = level * (synced(p,dt,syncRatio)+sub*ramp(p,dt));
            low = lerp(low,x,pole);
            return mono(x - .96f*low + hiss*noise);
        }
        sideL = wrap(sideL + dt*(1-spread));
        sideR = wrap(sideR + dt*(1+spread));
        if (patch == 33) {
            float base = .61f*ramp(p,dt) + .18f*sin(p+.25f) + .06f*noise;
            float l = left.process<true>(base+.5f*ramp(sideL,dt),body);
            float r = right.process<true>(base+.5f*ramp(sideR,dt),body);
            float core = -.47f*sin(p);
            return {(core + 1.12f*l)*level,(core + 1.12f*r)*level};
        }
        float main = shaped(p,dt,tilt,width);
        float l = shaped(sideL,dt,tilt,width), r = shaped(sideR,dt,tilt,width);
        hpL = lerp(hpL,l,pole); hpR = lerp(hpR,r,pole);
        if (patch == 25) {
            static constexpr int harmonics[] = {1,2,3,4,6,8,12,16,24,32};
            int lo = std::min(8,int(ratio));
            auto tone = [&](int index) {
                float h = harmonics[index];
                return shaped(wrap(upper*h),dt*skew*h,tilt,second);
            };
            main = .73f*main + (.55f-.016f*ratio)*lerp(tone(lo),tone(lo+1),ratio-lo);
            upper = wrap(upper + skew*dt);
        } else main = .88f*main*sub + noise*hiss;
        return {(main + .48f*depth*(l-hpL))*level,(main + .48f*depth*(r-hpR))*level};
    }
};
} // namespace rs
