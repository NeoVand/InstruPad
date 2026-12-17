# Neural audio on this Mac

Keep the live instrument's small predictions and oscillator bank on CPU. Metal is a good candidate for evaluating thousands of timbres in the background. At 4,096 predictions the median Metal batch took about one quarter of the CPU time, but a slow batch could still take more than an entire 128-frame audio block.

## Run the studies

From the repository root on an Apple Silicon Mac with Xcode and a 32-lane Metal device, run

```sh
Tools/Neural/MetalStudy/run.sh
Tools/Neural/MetalStudy/run.sh --audio
Tools/Neural/MetalStudy/run.sh --coreml
```

All tests run offline on synthetic contacts. They open no audio devices and collect no personal data. The second test produces stereo samples in memory. All use the current [gesture network](../../../Sources/Gesture/Gesture.cpp) and [trained weights](../../../Sources/Gesture/Weights.hpp). The app bundles the same [Metal kernel](Gesture.metal) for Discover. The standalone timing harnesses stay in the source tree.

## Control prediction

The CPU path calls the app's C++ inference function sequentially. [Gesture.metal](Gesture.metal) assigns one SIMD group per gesture, sharing hidden activations across 32 lanes in one dispatch. Both evaluate a 28 → 48 → 40 → 15 network with FP32 inputs and coefficients. The largest absolute output difference across all checked trials was **0.000000298** on a 0–1 scale.

Measured on Apple M4, macOS 26.3 (25D125). Values in microseconds per batch are the median of each percentile across three runs. Each batch size received 20 warm-ups and 300 timed trials per run, or 100 timed trials for 4,096 rows. Each timed Metal interval begins before command buffer creation and ends when the caller can use the results. The last column isolates only the interval between GPU timestamps.

| Predictions | CPU p50 / p95 | Metal wall p50 / p95 | GPU p50 / p95 |
| ---: | ---: | ---: | ---: |
| 1 | 0.79 / 2.88 | 197.58 / 1,020.88 | 9.83 / 311.08 |
| 10 | 8.88 / 25.17 | 244.21 / 965.08 | 10.37 / 353.50 |
| 20 | 13.79 / 16.50 | 202.33 / 421.00 | 6.37 / 141.21 |
| 128 | 77.71 / 94.58 | 175.17 / 481.46 | 5.67 / 177.75 |
| 512 | 322.00 / 341.96 | 188.42 / 449.08 | 10.62 / 121.13 |
| 4,096 | 3,073.04 / 3,136.54 | 693.12 / 3,130.17 | 110.46 / 1,641.88 |

For ten fingers playing two profiles each, the 20-row comparison is the closest to the amount of prediction work. These timings exclude feature extraction, buffer allocation, pipeline compilation and result verification. Metal scheduling varied across runs. Ten-row wall p95 ranged from 249.50 to 1,137.79 µs.

## From gesture to stereo samples

The second study runs two kernels on one command buffer. For each of ten pitched voices, the first predicts Tide and Breath spectra. The [additive kernel](Additive.metal) blends the two sets of eight partials by contact area, normalizes their power, and renders a stereo block with continuous oscillator phases. It checks for finite, nonzero output and sample peaks below one. This simplified renderer omits the live instrument's detailed envelopes, stereo animation, effects and samples.

| Frames at 48 kHz | Budget (µs) | Metal wall p50 / p95 (µs) | Over budget per run | Total over budget |
| ---: | ---: | ---: | --- | ---: |
| 64 | 1,333.33 | 271.92 / 1,231.38 | 23, 20, 18 | 61 / 1,500 |
| 128 | 2,666.67 | 197.00 / 604.46 | 4, 0, 2 | 6 / 1,500 |
| 512 | 10,666.67 | 177.79 / 325.00 | 0, 0, 0 | 0 / 1,500 |

Each size received 20 warm-ups and 500 timed blocks per run. The harness dispatches back-to-back and waits synchronously to measure when samples are ready. The counts compare elapsed time to a nominal audio budget. They do not measure actual playback glitches or total finger-to-speaker latency. Even isolated overruns matter when a callback must return on time.

## Core ML and the Neural Engine

[CoreMLStudy.swift](CoreMLStudy.swift) writes the three dense layers and their activations to a temporary Core ML neural network specification. It transposes the app's matrices to Core ML's output-major format and applies the model's input normalization before timing. This uses the macOS 14.4+ compute plan API. No converter or downloaded model is required.

With both `.cpuOnly` and `.cpuAndNeuralEngine`, `MLComputePlan` identified the **CPU** as the preferred compute device for every reported layer. The plan describes expected placement. This study has no independent hardware trace of runtime placement and provides no isolated measurement of Neural Engine speed.

| Rows | Core ML CPU only p50 / p95 (µs) | Core ML CPU and Neural Engine allowed p50 / p95 (µs) |
| ---: | ---: | ---: |
| 1 | 8.46 / 8.79 | 7.08 / 7.92 |
| 10 | 67.12 / 73.04 | 65.79 / 71.58 |
| 20 | 127.71 / 134.83 | 129.21 / 136.75 |

These are times for synchronous `predictions(fromBatch:)` with prebuilt, reused feature providers and 20 fixed synthetic examples. Each size was run once for 20 warm-ups and 300 timed calls. Predictions agreed with the C++ network to within 0.000000268 absolute error. The native CPU path remains faster for these small batches.

## Where Metal helps

[TimbreBank](../../../Sources/Instrument/TimbreBank.swift) evaluates 256 pressure-dependent timbres at 16 standard gestures each in a background job. It uses Metal for all 4,096 predictions when available and falls back to the CPU. The CPU summarizes each timbre with six descriptors. [Discover](../../../Sources/Instrument/Discover.swift) uses those results to compare 32 candidate sound designs per draw. The live audio callback never waits for this job. A different network, an ML Program conversion or WebGPU would need separate measurements.
