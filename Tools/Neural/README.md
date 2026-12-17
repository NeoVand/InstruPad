# Gesture model

InstruPad learns a control signal for an additive synthesizer. Pitch comes from the scale guide, so the network can change the character of the sound continuously while every finger has a stable pitch target. Each finger gets its own forward pass. A pass is shared by all layers of that contact.

## What the model learned

[train.py](train.py) analyzes the [99 bundled acoustic recordings](../../Assets/Samples/Credits.md). It measures the first eight harmonic magnitudes at ten attack and sustain positions per file. Frequency windows around each partial accommodate the player's vibrato.

The training examples pair synthetic gestures with designed responses. For example, a fast upward motion emphasizes upper harmonics and breath. A widening chord increases stereo spread. Pressure and reversal history affect energy, grain and vibrato. The target spectra interpolate the recorded samples by register, articulation phase, instrument family and intensity. There is also a designed glass spectrum. This is supervised learning from a performance model and measured spectra. It has no dataset of human hands matched to recordings and does not learn from the player in the background.

The network has 28 inputs, two dense tanh layers of 48 and 40 units and 15 sigmoid outputs, for 3,967 trained parameters. Training uses Adam with a fixed initial seed, 65,536 examples and a separate set of 8,192 examples from the same generator. [validation.json](validation.json) contains per-output errors and a reference input and prediction for checking the compiled implementation. Mean absolute error is 0.00952 on a 0–1 scale. A constant per-output training median gets 0.13586. This measures the fit to the target function. It cannot establish how real hands feel or how musical a listener finds the result.

## Performance path

1. [Trackpad.swift](../../Sources/Instrument/Trackpad.swift) decodes contacts, measures velocity from consecutive positions, and combines individual intensity estimates with shared click pressure. The sensor callback hands off directly to a serial user-interactive queue.
2. [Neural.swift](../../Sources/Instrument/Neural.swift) computes 28 normalized inputs. These cover position, pressure, area, deep press, speed, direction, pressure change, acceleration, pressure and travel history, reversals, age, finger count, spread, proximity, vertical span, opening rate, average pressure, broad contact, three profile coordinates, pressure buildup, tremolo strength, signed accent and rate. History is causal. In a gap between sensor frames a short-lived timer lets the attack settle.
3. [Gesture.cpp](../../Sources/Gesture/Gesture.cpp) runs the learned forward pass on the CPU with fixed weights and stack storage. No audio block, inference batch or GPU fence is required to start a note. Seven outputs control energy, focus, grain, air, width, vibrato and body. The remaining eight predict partial amplitudes.
4. [Undertow.hpp](../../Sources/Resonator/Undertow.hpp) drives a stereo oscillator bank directly from the predicted amplitudes at full depth with sympathetic upper modes controlled by pressure and motion. It preserves phase through bypass and tapers frequencies approaching Nyquist. [Color.hpp](../../Sources/Resonator/Color.hpp) blends partials with the other voices while following their existing phase and amplitude. The audio thread only renders and smooths parameters. The UI, MPE and loop recorder receive copies of submitted gestures. Each recorded note retains the outputs used at performance time.

## Motion and pressure

[Articulation.swift](../../Sources/Instrument/Articulation.swift) supplies the model with causal timing features. The pressure follower combines absolute force, change relative to the lightest point of the current contact, and the shared deep click. Force builds over a configurable time while stroke speed responds in milliseconds. Travel alone never charges the pressure envelope. Each contact starts with empty history.

The [motion oscillator](../../Sources/Instrument/MotionLFO.swift) estimates a period from finger reversals, then advances independently using elapsed time. The latest turn gently corrects phase. A wider stroke increases depth. The per-finger clock keeps running through the fade after the hand stops. The audio thread interpolates the signed outputs. [Harmonic modulation](../../Sources/Resonator/Articulation.hpp) shifts a broad resonance from the octave toward the sixth harmonic and changes spectral tilt. Flow sends a second output offset by a quarter cycle to equal-power pan. Pulse uses a bounded gain curve. The original predictions and both oscillator outputs travel with each recorded note.

Pressure pulses, optional finger vibrato and the B-key tremolo mode use the actual measured stroke. The neural model receives the pressure and motion features. The [second click and pull](Practice.md) uses a separate trained gain model with explicit checks on direction, distance and duration. Earlier takes retain their recorded gestures.

## Rebuild and verify

The app ships with the weights compiled in. To retrain from the repository root, use a Python environment with NumPy installed. The command writes the header and validation report.

```sh
VECLIB_MAXIMUM_THREADS=1 python3 Tools/Neural/train.py
swift test -c release --filter NeuralTests
Tools/DSP/test.sh
./build.sh
dist/InstruPad.app/Contents/MacOS/InstruPad --measure
```

The timing probe runs the live audio engine muted, with ten simulated contacts at 120 Hz and three sounding layers per contact. It requests 128 and 64 frames on the app's own output unit if available. It does not change the system output or volume. Gesture p95 measures enqueue through synth command submission. Callback p95 measures from a post-submission mark to the next render callback. Rendering cost is a fraction of the buffer's time budget. The Core Audio output estimate includes a buffer, safety offset and reported hardware latency. The readings overlap. A physical touch sensor, speaker or headphones and microphone loopback would be needed to measure playing latency end to end.
