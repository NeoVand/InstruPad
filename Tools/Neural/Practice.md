# Teaching InstruPad what you like

## Try the same short phrase on different sounds

1. Press **I** to open Discover. Heart the current sound if you want to keep it. **V** plays a 2.1-second reference phrase through the instrument. It leaves your loop and external MIDI alone. Listening is disabled while recording or armed.
2. Choose **Make** or press **⌥→** for a new instrument. This works in Perform and can open Discover directly. The first request waits for the touch responses to finish loading, then selects the new patch. Use **←** and **→** to revisit sounds. When you reach the newest sound, **→** creates another. Compare at the same master volume. Try a soft onset, a fingertip roll, both clicks and a small sideways stretch. The reference phrase uses simulated touches, so try the clicks yourself.
3. Press **=** for sounds you would choose to play and **−** for sounds you want less often. Skip uncertain cases. Press a vote again to undo it. Rate a range of sounds you enjoy, including contrasting ones. The heart saves an exact sound independently of training.
4. To check whether suggestions are improving, write down how many of the next ten you would keep. Repeat with the same phrase after another round of votes. For a second check, count how many different lead instruments you liked. The fifth draw in each group deliberately explores.

## What changes with a vote

Each vote updates the preference model immediately. You can keep playing the same sound while you rate it. **Make** builds a new sound using your current ratings, even after you have gone back in history. Open the status line below the voting buttons to check the vote totals and see what went into the latest creation.

[Discover](../../Sources/Instrument/Discover.swift) fits a small regularized logistic model to the last 256 rated scenes. Inputs include voice gains, instrument families, register, effects, envelope and a six-number summary of the neural response. The model also learns which instrument families you enjoy together and which pressure blends suit you. A correction refits the model from the remaining votes. The ratings, generated sound settings and model stay in local app preferences. No microphone or background gesture collection is involved.

Each new draw compares 32 layered instruments. Half can inherit settings and layer combinations from sounds you like. Listen for **Stack** playing its layers together, **Rise** adding voices and **Morph** fading between two sustained instruments as you press. Repetition costs points, and every fifth draw excludes the twelve most recent leads and gives unfamiliar timbres more weight. With Neural on, pressure interpolates between two trained profile mixtures. The instrument uses your preferences to rank these combinations. Its underlying gesture and bend networks keep their trained weights between votes.

## How contact and force become sound

Enhanced input can report an ellipse with two axes and an angle. The ocean follows this estimate and scales it for readability. There is no skin image or exact contact outline. The layout comes from an undocumented interface that can vary by device. See the [RWTH trackpad guide](https://hci.rwth-aachen.de/guide-trackpad) and [OpenMultitouchSupport](https://github.com/Kyome22/OpenMultitouchSupport). When shape data is unavailable the app can use area alone.

Each contact measures widening relative to its own landing. A second prediction of the [gesture model](README.md) blends in the chosen timbre while preserving the original prediction for energy and vibrato. The default maximum blend is 80% toward Breath, or Glass when Breath is already selected.

[AppKit pressure stages](https://developer.apple.com/documentation/appkit/nsevent/stage) provide the two thresholds. The event is shared across the trackpad. In a chord the [hand engine](../../Sources/Instrument/HandEngine.swift) estimates which finger pressed using current load and recent increase. Simultaneous presses can be ambiguous. The first stage introduces Body at a default setting of 68%. The second adds Air at 57%. The [resonances](../../Sources/Resonator/PressureLayers.hpp) follow the original pitch, with independent fades and a different harmonic balance for each voice.

With Neural on in Guided or Snap, hold the second click and pull beyond 2.5% of the pad width on one side for 48 ms. A click alone keeps the note at unison. After the bend engages, you can ease off and keep playing it. The [stretch model](../../Sources/Instrument/Stretch.swift) uses load at the click, current load, deep pressure, change in area and travel. Its output shapes the middle of a smooth response curve. Moving through 20% of pad width reaches the full interval, and the fastest possible outward sweep takes 160 ms after engagement. Returning to center gives exact unison. **Neural → Expression → Clicks** sets the limit from 0 to 300 cents in each direction.

In the [eight-second recording](../../Docs/Audio/touch.m4a), Body enters at one second and Air at two. The second note starts at four seconds and bends after six. This is a [simulated performance](../../Tests/InstrumentTests/DeepPerformanceTests.swift) through the production synth.

## Rebuilding the bend model

The [training script](train_stretch.py) creates 32,768 synthetic examples with an authored response curve. With NumPy installed, run these commands from the project root to regenerate the Swift weights, run tests and render the study.

```sh
VECLIB_MAXIMUM_THREADS=1 python3 Tools/Neural/train_stretch.py
swift test -c release
PAD_PREVIEW=1 swift test -c release --filter DeepPerformanceTests.testReferencePhrase
Tools/DSP/test.sh
```

The [held-out check](stretch_validation.json) measured 0.0072 cents mean absolute error against the steady-state curve on 8,192 synthetic examples at the 200-cent limit. This measures the fit to a designed response. To learn a real player's preferred bend, a future recording mode would need explicit target intervals and examples of deliberate bends, steady chords and vibrato. Hold out whole playing sessions, then measure false bends and pitch error separately. Discover votes currently teach sound preferences only.

## Why the live path stays on CPU

The gesture network predicts controls for synthesis, including eight partials. [Magenta DDSP](https://magenta.withgoogle.com/ddsp) describes the broader approach of combining learned controls with signal processing. InstruPad trains against designed targets and measured acoustic spectra. An audio model such as [RAVE](https://github.com/acids-ircam/RAVE) would need a separate streaming implementation and a measured onset and buffering budget.

In the [M4 measurements](MetalStudy/README.md), 20 predictions took 13.79 µs median on CPU and 202.33 µs including Metal dispatch and readback. For Discover's 4,096 predictions, Metal took 693 µs and CPU took 3,073 µs. The app uses a background Metal job with CPU fallback. A synchronous experimental GPU renderer exceeded the 64-frame budget on 61 of 1,500 blocks. Live audio never waits for it.

[Core ML compute units](https://developer.apple.com/documentation/coreml/mlcomputeunits) let the runtime select hardware. The [compute plan](https://developer.apple.com/documentation/coreml/analyzing-a-core-ml-model-s-performance-in-xcode) preferred CPU for these layers even with the Neural Engine allowed. A browser port could run [WebGPU](https://webkit.org/blog/16993/news-from-wwdc25-web-technology-coming-this-fall-in-safari-26-beta/) discovery in a worker. [GPU readback](https://developer.mozilla.org/en-US/docs/Web/API/GPUBuffer/mapAsync) is asynchronous while [AudioWorklet processing](https://developer.mozilla.org/en-US/docs/Web/API/AudioWorkletProcessor/process) must return each block synchronously. WebGPU was reviewed only. The benchmarks cover native execution.
