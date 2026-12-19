#pragma once
#include <stdint.h>
#include <stdbool.h>
#include "Timing.h"

#ifdef __cplusplus
extern "C" {
#endif

typedef struct RSynth RSynth;

// All controls are normalized 0...1 except delaySeconds (0.03...1.5) and bpm.
typedef struct RSControls {
    float master, tone, attack, release, vibrato;
    float reverb, delay, feedback, compression, drive;
    float delaySeconds;
    float chords, duet, bpm;
} RSControls;

// Per-note predictions. Unless indicated, fields are 0...1. The partials are relative
// linear amplitudes. A mix of zero bypasses the spectral processor.
typedef struct RSColor {
    float mix, energy, focus, grain, air, width, vibrato, body;
    float h1, h2, h3, h4, h5, h6, h7, h8;
    // Pressure carried over time, stroke speed, tremolo confidence, and
    // measured stroke waveform (0 trough, 1 crest). All zero for older takes.
    float bloom, speed, tremolo, pulse;
    // Manual pitch expression replaces the patch's automatic vibrato.
    float manual;
    // Independent pressure-stage layers, including in spectral bypass.
    float bodyLayer, airLayer;
    // Separate bipolar modulation targets (-1...1) sampled from the
    // contact's motion oscillator. Zero keeps the original voice unchanged.
    float motionTone, motionPan, motionPulse;
    // Continuous per-note pressure beyond the initial attack. Independent
    // of touch level, the slow pressure bloom and the two click stages.
    float aftertouch;
    // Absolute MIDI notes selected by the hand. Both zero for a take
    // recorded with the earlier unison pressure resonators.
    float bowPitch, windPitch;
} RSColor;

// Fraction of available buffer time used by rsRender, e.g. .05 means 5%.
// Snapshot of the most recent 256 calls. Read outside the audio callback.
typedef struct RSRenderStats {
    float current, average, peak, p95;
    uint32_t count;
} RSRenderStats;

// Display taps, independent of master volume. A/B/C are sampled peaks before
// effects, echo and reverb are stereo wet peaks. Amplitudes are linear and
// can exceed one. Compression is the fraction removed by the user's compressor.
typedef struct RSLights {
    float a, b, c, echo, reverb, compression;
} RSLights;

RSControls rsDefaults(void);
RSynth *rsCreate(double sampleRate);
void rsDestroy(RSynth *s);
// Fixed internal output delay including inter-sample peak detection.
int32_t rsLatencyFrames(RSynth *s);
RSRenderStats rsRenderStats(RSynth *s);

// Before the first render only. Copies count mono frames. Indices are absolute.
// Supply pre-crossfaded [loopStart,loopEnd) sustain loops or zeroes for one-shot.
// The closest root within banks 12...15 and 18 is selected on key down.
// Banks 16 and 17 are higher-pressure sax and violin layers. Banks 18
// and 19 are the upright piano body and hammer, played with patch 17.
bool rsAddSample(RSynth *s, int32_t patch, float rootMIDI, double sampleRate,
                 const float *mono, int32_t count, int32_t start,
                 int32_t loopStart, int32_t loopEnd);

// Multiple control threads may enqueue concurrently. A short producer-only lock
// serializes writes. The audio consumer never takes this lock. Assign each
// active layer/note pair a unique id and one owner. Velocity, pressure,
// slide and gain are 0...1, pan is -1...1. Midi is absolute, including bend.
// Patches: 0 Halo, 1 Prism, 2 Velvet, 3 Koto, 4 Drift, 5 Marimba, 6 Pulse,
// 7 Nova, 8 Low Tide, 9 Ember, 10 Celeste, 11 Bloom, 12 Sax, 13 Violin,
// 14 Cellos, 15 Flute, 16 Undertow (direct additive voice driven by rsColor),
// 17 Upright, 18 Silk (modeled string, independent of sample bank 18).
// 19...24 are unpitched drum and hand percussion strokes.
// 25...33 are the nine editable synths. Pass their four normalized
// controls at note onset for a single atomic strike. A shape edit on a
// held voice glides from its current sound without restarting envelopes.
typedef struct RSShape {
    float a, b, c, d;
    int32_t filter;
    float cutoff, resonance, sweep;
    int32_t wave, target;
    float depth, beats;
    // Zero retriggers the layer LFO on each strike. A nonzero value
    // follows the shared musical grid, including across rests.
    int32_t grid;
} RSShape;
// Independent pre-effects returns for the keyboard chords and Duet.
typedef enum RSPart { RSLead, RSChord, RSDuet } RSPart;
void rsSynthOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
               float pressure, float slide, float gain, float pan, float level,
               RSShape shape, RSPart part, bool shaped, RSColor color, int32_t hand, float link);
void rsShape(RSynth *s, int32_t id, RSShape shape);
void rsPartOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
              float pressure, float slide, float gain, float pan, RSPart part);
void rsOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
          float pressure, float slide, float gain, float pan);
void rsMove(RSynth *s, int32_t id, float midi, float pressure, float slide);
// For a curved touch, level (0...1) drives amplitude throughout the note.
// Velocity and pressure still shape the attack and timbre. Pair these calls
// for a given note and release it as usual with rsOff.
void rsTouchOn(RSynth *s, int32_t id, int32_t patch, float midi, float velocity,
               float pressure, float slide, float gain, float pan, float level);
void rsTouchMove(RSynth *s, int32_t id, float midi, float pressure, float slide, float level);
// Submit a layer of a pressure-sensitive contact and its complete modulation
// as one queue entry. IDs use 4 * signed contact + layer. Hands identify
// simultaneous playing within a single take, -1 preserves legacy sampling.
void rsFinger(RSynth *s, int32_t id, bool strike, int32_t patch, float midi, float velocity,
              float pressure, float slide, float gain, float pan, float level,
              RSColor color, int32_t hand, float link);
// Peak of the actual sympathetic return before effects and master gain.
float rsResonance(RSynth *s);
// Issue immediately after rsOn for the initial spectrum, then on gesture changes.
void rsColor(RSynth *s, int32_t id, RSColor color);
// Write predicted partials with motion and aftertouch for visualization.
// The output is prior to normalization, so values can exceed one.
void rsMotionSpectrum(RSColor color, float *outEight);
void rsLevel(RSynth *s, int32_t id, float gain, float pan);
void rsOff(RSynth *s, int32_t id);
// Lift from one string while crossing to the next. Openness runs from
// damped (0) to freely ringing (1). The next note may reuse id immediately.
void rsRing(RSynth *s, int32_t id, float openness);
void rsPanic(RSynth *s);
void rsSet(RSynth *s, RSControls controls);
// Queue an absolute beat position. Advances at RSControls.bpm until
// another position arrives. Panic returns the grid to beat zero.
void rsGrid(RSynth *s, double beat);
// Beat position at the end of the most recently rendered buffer.
double rsGridBeat(RSynth *s);
float rsPeak(RSynth *s);
RSLights rsLights(RSynth *s);

// One audio thread, noninterleaved stereo. No locks, allocation or system I/O.
void rsRender(RSynth *s, float *left, float *right, int32_t frames);

#ifdef __cplusplus
}
#endif
