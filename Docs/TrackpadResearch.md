# Playing the glass

## What the M3 Air actually provides

Apple lists pressure sensing, Force Click, accelerators and multitouch for both the [13-inch](https://support.apple.com/en-us/118551) and [15-inch M3 Air](https://support.apple.com/en-us/118552). The specifications leave contact count, scan frequency and force resolution unspecified. The player controls click firmness and [Force Click and haptic feedback](https://support.apple.com/en-us/102309) in Trackpad settings. Allow for different settings, alternate input devices and changes to the operating system.

| Signal | How InstruPad uses it | Musical limit |
|---|---|---|
| [AppKit touch](https://developer.apple.com/documentation/appkit/nstouch) | Follow each identity through absolute X/Y positions. Derive velocity from timestamps. [Request resting touches](https://developer.apple.com/documentation/appkit/nsview/wantsrestingtouches) to avoid a sustained thumb appearing to lift. | Contacts can be merged, cancelled or filtered. There is no public force or ellipse field per touch. |
| [Force Touch pressure](https://developer.apple.com/documentation/appkit/nsevent/pressure) | A separate gesture has a pressure curve within each stage. Use the first stage for expression. The second unlocks Air and pull. | The curves reset at the transition. Joining them creates discontinuities. [Stage transition](https://developer.apple.com/documentation/appkit/nsevent/stagetransition) is for animation. The hand assigns shared pressure to one contact using the change from its resting load. This is an estimate. |
| Enhanced input in the direct build | [OpenMultitouchSupport](https://github.com/Kyome22/OpenMultitouchSupport) describes position, velocity, capacitance, pressure, ellipse axes, angle and density. [Trackpad.swift](../Sources/Instrument/Trackpad.swift) validates these unofficial records and falls back to AppKit. | An ellipse approximates the contact patch. A wide thumb can look like a palm. Separate force readings on several fingers can be correlated. Do not assume grams, a fingerprint image or ten independent force sensors. |

## How to feel a note

Choose **Haptic guides → Roots**, enter Perform and slide into the home note in the next octave. **Notes** adds a different cue for the other lanes. **Off** keeps the usual hardware clicks. The same surface responds to all fingers, so simultaneous arrivals share a single cue, with the root taking priority.

[HapticGuide](../Sources/Instrument/HapticGuide.swift) follows the selected pitch after audio submission. It suppresses grazes, vibrato, pressure clicks, stale events and sequenced attacks. It leaves at least 75 ms between cues. The [current AppKit performer](https://developer.apple.com/documentation/appkit/nshapticfeedbackmanager/defaultperformer) chooses the device and respects preferences. [Primary deep drag](https://developer.apple.com/documentation/appkit/nsevent/pressurebehavior-swift.enum/primarydeepdrag) already actuates both pressure stages. Use [alignment and generic](https://developer.apple.com/design/human-interface-guidelines/playing-haptics) for navigation, leaving pressure transitions alone.

## Turning a fingertip

In the direct build, enable enhanced input and Neural, try **Tide → Glass** with **Area Blend** high and hold one finger at a slight angle. Turn the contact gently in place. A flatter finger opens the second profile through area. A narrow finger can reach it by turning either way. Set Area Blend to zero to disable both gestures.

[ContactResponse](../Sources/Instrument/Neural.swift) learns a neutral axis over the first 40 ms of reliable contact. The fitted direction wraps every 180°, so the filter averages the doubled angle and gives elongated contacts more weight. A 4° dead zone rejects jitter. A 32 ms smoother follows the turn, then relaxes when the axis disappears for more than 55 ms. The extra spectral blend leaves the pressure envelope, layer weights and note pitch alone. These are musical tuning choices, independent of hardware calibration.

## Fit the range to a player

[PressureFit](../Sources/Instrument/PressureFit.swift) listens to the click owner’s original normalized load, before the existing curve, tremolo protection and timbre expansion. One press needs one continuous contact identity. A second finger, sensor fallback or changing to recording stops the current attempt. The gesture queue passes timestamps and loads to the calibration panel after submitting the sound. It skips collecting a trace during ordinary playing.

[PressureSwell](../Sources/Instrument/PressureSwell.swift) filters isolated spikes and gives equal time intervals equal weight, even if the callback rate increases around a click. It estimates a resting level and a sustained peak, then uses mid-press travel to make a small adjustment to the curve. AppKit’s fixed initial value gives little information about the lightest part of a stroke. The guide asks the player to cross the first click on that path. The player can hear the proposed change before saving it.

The [repeatable audio check](../Tests/InstrumentTests/PressureFitAudioTests.swift) uses 120 Hz simulated contacts. Run `PAD_FIT_AUDIO=1 swift test -c release --filter PressureFitAudioTests`. Compare `.build/Fit-Original.wav` and `.build/Fit-Personal.wav` at the same playback volume. Also run the physical checks below with both input sources.

## What the demos teach

- [AudioSwift](https://audioswiftapp.com/) separates performance from ordinary pointing. [OpenMultitouch Externals](https://www.ostinsolo.co.uk/devices/OpenMultitouch-Externals) combines fingertip area with available pressure for MPE. Use independent contact histories, with sensitivity learned from the player’s own light and firm touches.
- [TrackWeight](https://github.com/KrishKrosh/TrackWeight) demonstrates why load and capacitive contact are different. An [M4 Air contact study](https://github.com/geon0814/tap-sound) reports fitted ellipses and an association between the field at byte 92 and contact geometry across 87 measurements. Its image callbacks produced no usable pixel map. That supports testing density for distinguishing a flat finger from a palm on an M3 before relying on it musically.
- [ForceTouchPlayer](https://github.com/danilofuchs/ForceTouchPlayer) repeats feedback pulses to produce a melody. [nospeaker](https://github.com/os6/nospeaker) excites the glass with private actuator commands. Both are fascinating acoustic experiments. AppKit exposes three predefined patterns and [timing](https://developer.apple.com/documentation/appkit/nshapticfeedbackmanager/performancetime). It gives no guaranteed audio-rate clock or per-finger actuator. Keep sound synthesis on the audio thread.

## Measure on a physical Mac

1. Compare light strokes, a long still hold, finger rolls, 5 Hz rocking and a second finger pressing while the first holds. Repeat at the edges, on both octave rows and with Force Click disabled. Listen for accidental retriggers or a stationary note changing volume.
2. Count distinct sensor timestamps during motion separately from pressure and the 17 ms gesture settling timer. Report median and p95 intervals, dropped identities and simultaneous contacts. [TimingProbe](../Sources/Instrument/TimingProbe.swift) simulates ten contacts at 120 Hz. It measures software load, not the Air’s sampling rate.
3. At 48 kHz, 64 and 128 frames span 1.33 and 2.67 ms. Measure queue wait, DSP, peak protection and [device latency](https://developer.apple.com/documentation/avfaudio/avaudioionode/presentationlatency) separately. A synchronized external recording of contact and sound is needed to validate physical onset. Check haptic timing separately.

## Distribution and privacy

Keep enhanced input and the gesture lock outside Store builds. [Apple’s review rules](https://developer.apple.com/app-store/review/guidelines/) cover sandboxing, public APIs and consent for recording in sections 2.4.5, 2.5.1 and 2.5.14. [System gestures can take precedence](https://developer.apple.com/library/archive/documentation/Cocoa/Conceptual/EventOverview/HandlingTouchEvents/HandlingTouchEvents.html). Capture only during foreground Perform and release on exit, sleep or focus loss. Keep diagnostics aggregate and local. Recorded loops can include gesture and contact-shape values. [Privacy and deletion](Privacy.md) explains what leaves the Mac at the player’s request.
