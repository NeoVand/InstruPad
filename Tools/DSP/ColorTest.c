#include "Resonator.h"
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include <string.h>

enum { rate = 48000, block = 4800 };
static const double tau = 6.28318530717958647692;
static RSColor prediction(void) {
    return (RSColor){
        .mix = 1, .energy = .57f, .focus = .62f, .grain = .3f, .air = .4f,
        .width = .76f, .vibrato = .33f, .body = .6f, .h1 = 1, .h2 = .55f,
        .h3 = .34f, .h4 = .26f, .h5 = .2f, .h6 = .14f, .h7 = .08f, .h8 = .1f
    };
}

static float rms(const float *x, int n) {
    double power = 0;
    for (int i = 0; i<n; ++i) {
        assert(isfinite(x[i]) && fabs(x[i]) <= .94);
        power += x[i]*x[i];
    }
    return sqrt(power/n);
}

static float amplitude(const float *x, int n, float hz) {
    double a = 0, b = 0;
    for (int i = 0; i<n; ++i) {
        double phase = i*tau*hz/rate;
        a += x[i]*sin(phase);
        b += x[i]*cos(phase);
    }
    return 2*hypot(a,b)/n;
}

// Bypass must leave oscillator phase, noise sequence, tails and FX untouched.
static void bypass(void) {
    RSynth *dry = rsCreate(rate), *bypass = rsCreate(rate), *colored = rsCreate(rate);
    RSColor c = prediction();
    float l[block], r[block], a[block], b[block];
    for (int patch=0; patch<=16; ++patch) {
        if (patch >= 12 && patch < 16) continue;
        RSynth *engines[] = {dry, bypass, colored};
        for (int i=0; i<3; ++i) {
            rsPanic(engines[i]);
            rsOn(engines[i], 1, patch, 62, .83f, .63f, .55f, .75f, 0);
        }
        c.mix = 0;
        c.bloom = c.speed = c.tremolo = c.pulse = 1;
        c.motionTone = c.motionPan = c.motionPulse = -1;
        rsColor(bypass,1,c);
        c = prediction();
        rsColor(colored,1,c);
        rsRender(dry,l,r,block);
        rsRender(bypass,a,b,block);
        assert(memcmp(l,a,sizeof l) == 0 && memcmp(r,b,sizeof r) == 0);
        rsRender(colored,a,b,block);
        assert(rms(a,64) > 1e-5f);
        float ratio = rms(a,block)/rms(l,block);
        assert(ratio > .36f && ratio < 2.8f);
        for (int i=0; i<block; ++i) a[i] -= l[i];
        assert(rms(a,block) > .001f);
    }
    rsDestroy(dry);
    rsDestroy(bypass);
    rsDestroy(colored);
}

static void spectrum(void) {
    RSynth *s = rsCreate(rate);
    assert(rsRenderStats(s).count == 0);
    RSControls controls = rsDefaults();
    controls.reverb = controls.delay = controls.vibrato = controls.drive = controls.compression = 0;
    rsSet(s, controls);
    float wave[1200], l[block], r[block];
    for (int i=0; i<1200; ++i) wave[i] = .17f*sin(tau*440*i/rate);
    assert(rsAddSample(s, 12, 69, rate, wave, 1200, 0, 0, 1200));
    rsRender(s,l,r,block);
    rsOn(s,1,12,69,.75f,.55f,.55f,.70f,-1);
    rsOn(s,2,12,69,.75f,.55f,.55f,.70f, 1);
    RSColor c = {.mix = 1, .energy = .52f, .focus = .55f, .body = .5f, .h1 = 1};
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    float before = amplitude(l,block,1760);
    assert(amplitude(l,block,440) > .04f && before < .0001f);
    assert(rsRenderStats(s).count == 3);
    float last = l[block-1];
    c.h1 = .2f;
    c.h4 = 1;
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    assert(fabs(l[0]-last) < .03);
    for (int i=1; i<block; ++i) assert(fabs(l[i]-l[i-1]) < .035);
    rsRender(s,l,r,block);
    float after = amplitude(l,block,1760);
    assert(after > .02f && amplitude(r,block,1760) < .0001f);
    assert(amplitude(l,block,440) > .05f);
    printf("H4 isolated on left note: %.4f -> %.4f, right note %.4f\n",
           before, after, amplitude(r,block,1760));

    c.h4 = 0;
    c.h7 = 1;
    rsMove(s,1,81,.63f,.8f);
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    assert(amplitude(l,block,7*880) > .01f && amplitude(l,block,880) > .05f);
    assert(amplitude(r,block,440) > .05f);
    c.energy = .03f;
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    float soft = rms(l,block);
    c.energy = 1;
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    assert(rms(l,block) > 1.70f*soft);
    rsPanic(s);
    rsRender(s,l,r,block);
    assert(rms(l,block) == 0 && rms(r,block) == 0);
    rsDestroy(s);
}

static void undertow(void) {
    RSynth *s = rsCreate(rate);
    RSControls controls = rsDefaults();
    controls.reverb = controls.delay = controls.vibrato = controls.drive = controls.compression = 0;
    rsSet(s,controls);
    float l[block], r[block], wave[1200], silent[1200] = {0};
    for (int i=0; i<1200; ++i) wave[i] = .17f*sin(tau*440*i/rate);
    // A deliberately silent second dynamic should mute the sax at full force,
    // but playing instrument 16 should never read that sample bank.
    assert(rsAddSample(s,12,69,rate,wave,1200,0,0,1200));
    assert(rsAddSample(s,16,69,rate,silent,1200,0,0,1200));
    rsRender(s,l,r,block);
    rsOn(s,1,12,69,.8f,1,.5f,.6f,0);
    rsRender(s,l,r,block);
    assert(rms(l,block) == 0);
    rsPanic(s);
    rsOn(s,1,16,69,.8f,.6f,.5f,.6f,0);
    rsRender(s,l,r,block);
    assert(amplitude(l,block,440) > .06f);
    RSColor c = {.mix=1, .energy=.65f, .focus=.58f, .width=.9f, .body=.6f,
                 .h1=1, .h3=.70f, .h5=.42f, .h8=.25f};
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    float f0 = amplitude(l,block,440);
    float h3 = amplitude(l,block,1320)/f0;
    float h5 = amplitude(l,block,2200)/f0;
    float h8 = amplitude(l,block,3520)/f0;
    printf("Undertow H3/H5/H8 target 0.70/0.42/0.25, measured %.3f/%.3f/%.3f\n",h3,h5,h8);
    assert(fabs(h3-.70) < .03 && fabs(h5-.42) < .03 && fabs(h8-.25) < .03);
    assert(amplitude(l,block,880) < .002f);
    for (int i=0; i<block; ++i) r[i] -= l[i];
    assert(rms(r,block) > .01f);
    // A complete off/on transition should preserve pitch phase and level.
    c.h3 = c.h5 = c.h8 = 0;
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    for (int toggle=0; toggle<4; ++toggle) {
        float last = l[block-1];
        c.mix = toggle%2;
        rsColor(s,1,c);
        rsRender(s,l,r,block);
        assert(fabs(l[0]-last) < .04);
        for (int i=1; i<block; ++i) assert(fabs(l[i]-l[i-1]) < .04);
        assert(amplitude(l,block,440) > .055f);
    }
    rsOff(s,1);
    rsDestroy(s);
}

static RSynth *dryEngine(void) {
    RSynth *s = rsCreate(rate);
    RSControls controls = rsDefaults();
    controls.reverb = controls.delay = controls.vibrato = controls.drive = controls.compression = 0;
    rsSet(s,controls);
    float wave[1200], l[block], r[block];
    for (int i=0; i<1200; ++i) wave[i] = .22f*sin(tau*440*i/rate);
    for (int patch=12; patch<=15; ++patch)
        assert(rsAddSample(s,patch,69,rate,wave,1200,0,0,1200));
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    return s;
}

static void bloom(void) {
    RSynth *s = dryEngine();
    RSColor c = {.mix=1, .energy=.37f, .focus=.5f, .body=.5f, .h1=1};
    float l[block], r[block];
    rsOn(s,1,16,69,.68f,.40f,.5f,.62f,0);
    rsColor(s,1,c);
    for (int i=0; i<18; ++i) rsRender(s,l,r,block);
    float before = rms(l,block);
    assert(amplitude(l,block,1320) < .001f);
    for (int i=0; i<180; ++i) {
        c.bloom = (i+1)/180.f;
        rsColor(s,1,c);
        rsRender(s,l,r,400);
    }
    rsRender(s,l,r,block);
    float after = rms(l,block);
    float upper = amplitude(l,block,1320)/amplitude(l,block,440);
    assert(after > 1.25f*before && upper > .12f);
    for (int i=0; i<block; ++i) r[i] -= l[i];
    assert(rms(r,block) > .05f*after);
    printf("Undertow pressure bloom: %+.1f dB RMS, H3 %.3f of fundamental\n",
           20*log10(after/before), upper);
    rsDestroy(s);
}

// 24 measured positions per 5 Hz oscillation. Average repeated crests and
// troughs so the instrument's own envelope and stereo motion do not dominate.
static float strokeContrast(RSynth *s, int patch, float force, float speed) {
    rsPanic(s);
    RSColor c = prediction();
    c.tremolo = 1;
    c.vibrato = 0;
    c.bloom = .86f;
    c.speed = speed;
    float l[block], r[block];
    rsOn(s,1,patch,69,.70f,force,.62f,.44f,0);
    rsColor(s,1,c);
    for (int i=0; i<14; ++i) rsRender(s,l,r,block);
    double crest = 0, trough = 0;
    for (int i=0; i<24*6; ++i) {
        c.pulse = .5f - .5f*cos(tau*i/24);
        rsColor(s,1,c);
        rsRender(s,l,r,400);
        if (i%24 == 12) crest += rms(l,400) + rms(r,400);
        if (i%24 == 0) trough += rms(l,400) + rms(r,400);
    }
    assert(crest > .025 && trough > 0);
    return 20*log10(crest/trough);
}

static void tremolo(void) {
    RSynth *s = dryEngine(), *reference = dryEngine();
    float l[block], r[block], a[block], b[block];
    RSColor c = prediction();
    c.vibrato = 0;
    c.bloom = .62f;
    c.speed = .55f;
    rsOn(s,1,16,69,.7f,.5f,.6f,.5f,0);
    rsOn(reference,1,16,69,.7f,.5f,.6f,.5f,0);
    rsColor(reference,1,c);
    for (int i=0; i<16; ++i) {
        c.pulse = i%2;
        rsColor(s,1,c);
        rsRender(s,l,r,block);
        rsRender(reference,a,b,block);
        assert(!memcmp(l,a,sizeof l) && !memcmp(r,b,sizeof r));
    }
    rsDestroy(reference);
    float minimum = 100;
    for (int patch=0; patch<=16; ++patch) {
        float db = strokeContrast(s,patch,.65f,.75f);
        if (db < minimum) minimum = db;
        assert(db > 9);
    }
    float light = strokeContrast(s,16,.28f,.10f);
    float firm = strokeContrast(s,16,.87f,.10f);
    float fast = strokeContrast(s,16,.87f,.94f);
    assert(light+1 < firm && firm+1 < fast);
    printf("5 Hz tremolo crest/trough RMS: minimum %.1f dB across 17 patches, "
           "Undertow light/firm/fast %.1f/%.1f/%.1f dB\n", minimum,light,firm,fast);

    // No internal repetition after the hand stops. Releasing at a trough must
    // leave a quiet tail instead of rebounding to the unmodulated loudness.
    c.pulse = 0;
    c.tremolo = 1;
    rsColor(s,1,c);
    rsRender(s,l,r,block);
    rsRender(s,l,r,block);
    float still = rms(l,block);
    for (int i=0; i<6; ++i) {
        rsRender(s,l,r,block);
        assert(fabs(rms(l,block) / still - 1) < .1f);
    }
    rsOff(s,1);
    rsRender(s,l,r,block);
    assert(rms(l,block) < still);
    rsDestroy(s);
}

// Render matched voices so the difference isolates each pressure stage.
static void pressureLayers(void) {
    RSynth *s[3] = {rsCreate(rate),rsCreate(rate),rsCreate(rate)};
    float l[3][block], r[3][block], wave[1200], difference[block];
    RSControls controls = rsDefaults();
    controls.delay = controls.reverb = controls.compression = controls.drive = 0;
    for (int i=0; i<1200; ++i) wave[i] = .17f*sin(tau*440*i/rate);
    for (int i=0; i<3; ++i) {
        for (int patch=12; patch<=15; ++patch)
            assert(rsAddSample(s[i],patch,69,rate,wave,1200,0,0,1200));
        rsSet(s[i],controls);
        for (int j=0; j<4; ++j) rsRender(s[i],l[i],r[i],block);
    }
    float minimum[2] = {1,1};
    for (int mix=0; mix<=1; ++mix) for (int patch=0; patch<=16; ++patch) {
        RSColor c = prediction();
        c.mix = mix;
        for (int i=0; i<3; ++i) {
            rsPanic(s[i]);
            rsTouchOn(s[i],1,patch,69,.7f,.8f,.5f,.76f,0,0);
            c.bodyLayer = c.airLayer = 1;
            rsColor(s[i],1,c);
            rsRender(s[i],l[i],r[i],block);
            assert(rms(l[i],block) == 0 && rms(r[i],block) == 0);
            c.bodyLayer = c.airLayer = 0;
            rsColor(s[i],1,c);
            rsTouchMove(s[i],1,69,.8f,.5f,.75f);
            for (int j=0; j<5; ++j) rsRender(s[i],l[i],r[i],block);
            c.bodyLayer = i >= 1 ? .7f : 0;
            c.airLayer = i == 2 ? .58f : 0;
            rsColor(s[i],1,c);
            for (int j=0; j<2; ++j) rsRender(s[i],l[i],r[i],block);
        }
        for (int i=0; i<2; ++i) {
            for (int j=0; j<block; ++j) difference[j] = l[i+1][j] - l[i][j];
            float amount = rms(difference,block);
            minimum[i] = fminf(minimum[i],amount);
            assert(amount > .0007f && amount < .10f);
        }
    }
    printf("Stage differences across 17 patches, including bypass: body >= %.5f RMS, air >= %.5f RMS\n",
           minimum[0], minimum[1]);
    for (int i=0; i<3; ++i) rsDestroy(s[i]);
}

// Compare identically seeded performances, including the four sample paths.
// Measure each 25 ms window so a dip cannot hide in the long-term average.
static void motionSweep(void) {
    RSynth *a = dryEngine(), *b = dryEngine();
    float l[block], r[block], x[block], y[block];
    double minChange = 1, largestSwing = 0;
    for (int patch=0; patch<=16; ++patch) {
        RSColor c = prediction();
        c.bloom = .77f;
        c.speed = .42f;
        c.mix = .9f;
        c.manual = 1;
        rsPanic(a);
        rsPanic(b);
        rsOn(a,1,patch,69,.70f,.65f,.62f,.42f,0);
        rsOn(b,1,patch,69,.70f,.65f,.62f,.42f,0);
        rsColor(a,1,c);
        rsColor(b,1,c);
        for (int i=0; i<4; ++i) {
            rsRender(a,l,r,block);
            rsRender(b,x,y,block);
            assert(!memcmp(l,x,sizeof l) && !memcmp(r,y,sizeof r));
        }
        double energy = 0, diff = 0;
        for (int i=0; i<32; ++i) {
            for (int j=0; j<3; ++j) {
                c.motionTone = sin(tau * (3*i+j)/24);
                rsColor(b,1,c);
                rsRender(a,l+400*j,r+400*j,400);
                rsRender(b,x+400*j,y+400*j,400);
            }
            double ref = hypot(rms(l,1200),rms(r,1200));
            double mod = hypot(rms(x,1200),rms(y,1200));
            assert(ref > 1e-5 && mod > 1e-5);
            largestSwing = fmax(largestSwing, fabs(20*log10(mod/ref)));
            for (int j=0; j<1200; ++j) {
                energy += l[j]*l[j] + r[j]*r[j];
                diff += (x[j]-l[j])*(x[j]-l[j]) + (y[j]-r[j])*(y[j]-r[j]);
            }
        }
        minChange = fmin(minChange, sqrt(diff/energy));
    }
    printf("5 Hz tone across 17 patches: minimum %.1f%% RMS difference, max 25 ms level shift %.2f dB\n",
           minChange*100,largestSwing);
    assert(minChange > .04 && largestSwing < 3.5);
    rsDestroy(a);
    rsDestroy(b);
}

static void motionDestinations(void) {
    RSynth *s = dryEngine();
    float l[block], r[block];
    for (int patch=12; patch<=16; patch+=4) {
        RSColor c = prediction();
        c.manual = 1;
        c.air = c.grain = c.width = 0;
        float preview[8];
        float original[] = {c.h1, c.h2, c.h3, c.h4, c.h5, c.h6, c.h7, c.h8};
        rsMotionSpectrum(c,preview);
        assert(!memcmp(original,preview,sizeof preview));
        c.motionTone = 1;
        c.mix = 0;
        rsMotionSpectrum(c,preview);
        assert(!memcmp(original,preview,sizeof preview));
        c.motionTone = 0;
        c.mix = 1;
        rsPanic(s);
        rsOn(s,1,patch,69,.67f,.6f,.56f,.46f,0);
        rsColor(s,1,c);
        for (int i=0; i<9; ++i) rsRender(s,l,r,block);
        double reference = hypot(rms(l,block),rms(r,block));
        double upper[2];
        for (int i=0; i<2; ++i) {
            float sign = i ? 1 : -1;
            c.motionPan = sign;
            rsColor(s,1,c);
            for (int j=0; j<2; ++j) rsRender(s,l,r,block);
            double left = rms(l,block), right = rms(r,block);
            assert((i ? right/left : left/right) > 3);
            assert(fabs(hypot(left,right) / reference - 1) < .08);
            c.motionPan = 0;
            c.motionPulse = sign;
            rsColor(s,1,c);
            for (int j=0; j<2; ++j) rsRender(s,l,r,block);
            double level = hypot(rms(l,block),rms(r,block))/reference;
            assert(fabs(level - (i ? 1.15 : .56)) < .08);
            c.motionPulse = 0;
            c.motionTone = sign;
            rsColor(s,1,c);
            for (int j=0; j<2; ++j) rsRender(s,l,r,block);
            double fundamental = amplitude(l,block,440);
            assert(fundamental > .025);
            upper[i] = hypot(amplitude(l,block,2200),amplitude(l,block,2640)) / fundamental;
            rsMotionSpectrum(c,preview);
            assert(preview[0] == c.h1);
            if (patch == 16) {
                // The direct oscillator shares its partials with the display.
                double predicted = hypot(preview[4],preview[5]) / preview[0];
                assert(fabs(upper[i] - predicted) < .04);
            }
            c.motionTone = 0;
        }
        printf("Patch %d motion tone, H5+H6 relative to fundamental: %.3f to %.3f\n",
               patch,upper[0],upper[1]);
        assert(upper[1] > 3*upper[0] && upper[1] > .08);
    }
    rsDestroy(s);
}

void testColor(void) {
    motionSweep();
    motionDestinations();
    pressureLayers();
    bypass();
    spectrum();
    undertow();
    bloom();
    tremolo();
}
