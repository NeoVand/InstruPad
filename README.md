# InstruPad

**Play a chord on your Mac trackpad. Lean into one note and let it sing.**

InstruPad is a native macOS instrument for an Apple trackpad and the Mac typing keyboard. Each finger can shape its own note while your other hand plays chords, changes sounds or records a loop. The water under each note follows the contact, its pressure and its motion.

[**Download InstruPad 2.8 for Mac**](https://github.com/NeoVand/InstruPad/releases/download/v2.8/InstruPad-2.8-Universal-Notarized.zip) · [All downloads](https://github.com/NeoVand/InstruPad/releases/latest) · [Build from source](#build-from-source) · [Player’s guide](Docs/Guide.md) · [MPE setup](Docs/Guide.md#midi-and-touch-hardware)

[Support](Docs/Support.md) · [Privacy policy](Docs/Privacy.md) · [Mac App Store build and distribution](Docs/Distribution.md)

**Universal download.** Signed with Developer ID and notarized by Apple for Apple silicon and Intel Macs running macOS 14 or later. Unzip the file and drag InstruPad into Applications. Press **P** to hear the demo. This sandboxed edition uses the same AppKit input as the Mac App Store build. Touch the melody first, add harmony, then press through the first click to swell the melody.

**Enhanced input.** The original Apple silicon ZIP and Swift package include extra controls for individual pressure estimates, Area blend, pressure repeats and Gesture Lock. This experimental edition uses an ad hoc signature and saves a separate session. Some demos and the [keyboard map](Docs/Images/keys.jpg) show those controls. See the [edition guide](Docs/Support.md#which-touch-controls-are-available) before switching.

## Inside the 3.5 preview

**Play along with a band.** Press **? → Songs → Backshore → Listen**. The mint notes show your part. Switch to **Backing**, click **Listen** again and follow the keys as the band leaves room for you. To play it yourself, choose **Open copy…**, confirm, then press **Return** and **P**. Play when each mint drop meets its line. **⌥G** hides the cues. [Play along with Backshore · 21 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/PadGuide.mp4) · [Try all six songs](Docs/Guide.md#take-the-melody)

**Start with a note that fits your hand.** Press **? → Trackpad**, drag to choose your first note and click **Listen**. Follow a slide on Silk as both clicks add harmony. In Perform, press **⌥C**, make one slow swell and lift. Play with **←** and **→** to compare your original and fitted curves. **⌥C** keeps the fit. **C** cancels. [Watch the same phrase on both curves · 20 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/SilkPressure.mp4) · [Tune your touch](Docs/Guide.md#tune-your-touch)

**Strum the glass.** Choose **Silk**, press **⌥S** and sweep one finger across the pad in Perform. Play high to let the strings ring, low to damp them. Hold **1** and the chord tones carry over. Press **? → Strum** to hear both strokes.

[Watch the two gestures · 19 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/Strum.mp4) · [Play both recordings](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Strum.zip) · [Strum guide](Docs/Guide.md#strum-the-trackpad)

**Save the performance, including the touch.** Press **⌘S** to keep a playable .instrupad file with your takes, synth settings, recorded expression and mix. Open it with **⌘O**. Try a new sound while paused, restore a take with **⇧⌘Z**, or share the mix as a stereo WAV with **⌘E**. If you clear a loop by mistake, look under **Loop → Open Safety Copy…**. [Recording guide](Docs/Guide.md#save-and-reopen-a-performance)

**Play over your own backing.** Press **⌘T** to mix individual takes. Mute the melody and play your own, solo a pair of parts or pin one to a different synth while the loop runs. In Perform the same shortcut puts the mixer on the arrow keys. [Hear four mixes of Harbor Lights](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/HarborLights.m4a) · [Try it with three editable takes](Docs/Guide.md#play-harbor-lights)

**Build a band from one take.** In Controls, press **⌘T → Add Duet**. Hear a hand drum follow your timing, lay a soft pad under your chords or leave space for a Tines reply. Switch **Preview** in and out as the loop plays. Each **Add take** gives the partner its own mixer strip.

[Watch Backshore · 32 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/Backshore.mp4) · [Download the four takes](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Backshore.zip) · [Try a different arrangement](Docs/Guide.md#add-duet-to-a-recording)

**Take just the melody to another synth.** Press **⇧⌘E**, choose **MPE** and leave **Melody** checked. Bends, pressure and CC74 travel with each note. Choose **Tracks** for separate, editable parts, including drums.

[Hear Backshore reorchestrated from MIDI](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/Backshore-MIDI.m4a) · [Download the three MIDI files](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Backshore-MIDI.zip) · [Export guide](Docs/Guide.md#export-midi)

**Trade phrases with Duet.** Press **?**, choose **Duet** and drag the four mint keys to draw your melody. Click **Listen** to hear the reply. In the instrument, choose **Orbit → Answer → Mirror** and leave a gap after four rising notes. Orbit answers with a falling line shaped by your rhythm and touch.

[Compare Mirror and Echo · 6 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/duet-lesson.m4a) · [Watch Second Tide · 20 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/SecondTide.mp4) · [Download the three editable takes](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/SecondTide.zip) · [Play the answering part yourself](Docs/Guide.md#play-with-duet)

[**Watch Low Sun with sound · 44 seconds**](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/LowSun.mp4) · [Listen in stereo](Docs/Audio/LowSun.m4a) · [Follow the score](Tests/InstrumentTests/SynthReelTests.swift)

[![The InstruPad layer editor beside a played note on the water, showing the bowed Axis voice and its filter.](Docs/Images/low-sun.jpg)](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/LowSun.mp4)

The build from **main** has 45 new layered instruments and 66 editable voices. The download above is the stable 2.8 release. *Low Sun* uses the native synth, scripted touches and a captured layer editor. Listen for the change from electric keys to a bowed melody at 0:10 and the filter opening at 0:21.

1. Pick **Beach Bum** under **Electric keys**. Play a note gently and lean in to hear the second and third layers.
2. Press **⌥1**, **⌥2** or **⌥3** for a layer’s controls. Try **Filter** and **LFO**, or open **Full edit** to audition a variation against the sound you started with. Save the mix with **Save as…** in the top sound menu.
3. Turn on **Arp** with **⌥A** and hold a chord on **1–7**. Keep the melody free on the pad. Open the arrow beside Arp to try Touch, Hold, triplets and different note orders.
4. Tap a steady tempo with Duet following, then press the grave key above Tab. **Latch** keeps Duet, Arp, synced motion and effects together through pauses. On an empty loop press **R**, then play to set the first downbeat.
5. Choose the **graduation cap** or press **?** for illustrated lessons. In **Filter & LFO**, click **Listen** and switch between **Note** and **Grid** while the phrase plays. See [trackpad capabilities](Docs/TrackpadResearch.md) for the differences between input modes.

### Shared pulse

[Hear Moon Pool · 20 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/MoonPool.m4a) · [Download three editable takes](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/MoonPool.zip) · [Play the melody yourself](Docs/Guide.md#play-moon-pool)

Select **Shared pulse → Moon Pool**, turn on **Arp** and hold **6**. Listen in stereo as the keys travel across the room. Each layer can restart its LFO with every note or follow one continuous beat. [Compare both on the same sixteen notes](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/grid-lesson.m4a).

## The Last Light

[**▶ Watch with sound · 22 seconds**](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/the-last-light.mp4) · [Follow the score](Tests/InstrumentTests/TheLastLight.swift)

[![A solo violin holds D5 above cello and koto. A turquoise trace follows the fingertip’s pitch changes. Select the silent preview to hear the performance.](Docs/Video/vibrato.gif)](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/the-last-light.mp4)

Listen to the violin at **0:11**. As the finger rocks on the high D, the vibrato grows wider and then settles while the cello holds steady. The line below the water shows how far the finger bends the note in cents. The violin recording has a little vibrato of its own.

*The Last Light* is an original eight-bar piece in D minor for solo violin, cello and koto. InstruPad’s hand engine interprets simulated touches at 120 Hz. The same note events drive the stereo recording and the Metal water. The title and pitch trace are overlays for the film.

**Try it yourself.** Select **Rosin & Air**, choose **Guided** and set **Finger vib** to **37 cents**. Let a note settle, then rock your finger gently from side to side within its lane. Stop rocking while you keep the note down.

## Midnight Cove · InstruPad 2.8

![The InstruPad 2.8 console playing Undertow with three independent contacts in blue, opal and coral](Docs/Images/console.jpg)

Each fingertip displaces the water. Light bends through the moving surface and gathers into bright threads where the rays meet. Press harder to bring out amber and coral, then lift to watch the ripples cross.

## Hear how phrasing changes a performance

[**Play the phrase**](Docs/Audio/phrasing.m4a?raw=true) · [**Compare the same gestures with the new phrasing bypassed**](Docs/Audio/phrasing-before.m4a?raw=true)

Both versions run the same [simulated touches and chord keys](Sources/Instrument/PhrasingStudy.swift) through the instrument.

- **0–5 s** · One finger slides up an octave and back on Solo Violin over cello chords. Listen for one continuous bow.
- **5–10 s** · Three fingers land on Koto. Changes in pressure alone play the next 13 attacks.
- **10–15 s** · A light finger holds D3 on Undertow. Listen between the fifths and octaves for the low note ringing in sympathy.

[Try all three gestures](Docs/Guide.md#play-a-phrase-without-lifting) or press **U** then **→** to load [**Sea Glass**](Docs/Audio/sea-glass.m4a?raw=true). In this second example, one finger moves from flute through violin to Undertow and back. Five seconds in, two fingers trade weight. Press **O** to change how the layers blend while you hold a note.

**Prefer a single attack?** Pressure repeats start off. **Y** toggles them. Use **comma** to bypass tremolo and **period** to silence echoes. Tap either again to restore your settings.

## Listen to one chord

[**Aftertouch on**](Docs/Audio/press.m4a?raw=true) · [**Same gestures, aftertouch off**](Docs/Audio/rest.m4a?raw=true) · [**La Jolla, with tenor sax and violin**](Docs/Audio/la-jolla.m4a?raw=true)

Listen for the top note, then the middle, then the bass. In the first three seconds of the comparison, all three fingers have already reached full calibrated level. As one finger leans in, the balance of its harmonics shifts. These are offline renders of [simulated gestures](Sources/Instrument/ExpressionStudy.swift) through the same engine that runs live.

## First minute

1. Open InstruPad. Press **U** for Undertow and **Return** to enter full-screen Perform mode. Keep the pointer inside the window. If prompted in the enhanced build, choose **Play Without Lock**.
2. Touch the trackpad lightly. Move sideways to find notes and upward to brighten them. Start with **D major pentatonic** and **Guided**.
3. Hold **1** on your Mac keyboard for a chord. Rock a fingertip in place to set the rhythm of its motion LFO. Add another finger and let it stay still.
4. Press **Return** for Controls. Press **C** and select **Aftertouch**. Adjust **Start**, **Peak** and **Depth** independently of the volume curve. Press **Return** to watch your fingers on the curve as you play.

**Esc** silences the instrument and returns you to Controls. **/** opens the playable keyboard map. In the enhanced build, **⌘R** saves and restarts the app.

## How a touch becomes sound

| Gesture | What you hear |
| --- | --- |
| Land softly, then add weight | A quiet attack grows into a sustained note. Set light and full manually with **Q** and **W**, or fit a slow press with **⌥C** in the 3.5 preview. |
| Slide across several lanes | **Guided** connects the acoustic instruments in one breath or bow. **Snap** starts a fresh attack on every new note. |
| Relax, then press quickly in place | Press **Y** to enable pressure repeats. Try **Driftwood** and alternate two fingertips without lifting. Hold **B** to keep a tremolo on one pitch. |
| Press deeper, then relax | Continuous aftertouch opens the harmonics of Undertow, draws out a bowed or reedy tone, or brings back the resonance of a fading pluck. |
| Click once, then deeper | The first stage adds body. The second adds air. With Neural on in Guided or Snap, hold the deeper click and pull sideways to bend. |
| Rock one finger | Each note tracks its own rhythm. **E** cycles through Flow, Tone, Pan and Pulse. |
| Spread or flatten your fingertips | Contact area blends a second tone profile. Set **Hand Link** to zero for independent voices, or turn it up to let the shape of the chord influence the sound. |

### Read the four neural dials

The amber pointers show your settings. The glass inside each knob shows what your fingers are doing. Hold a note, rock it, add a second finger and slowly flatten the first.

![The four Neural Expression dials responding in turn to simulated gestures](Docs/Images/expression.gif)

Blue water rises with touch level and neural depth. The turquoise stream follows speed. The two lights in Hand Link show finger spacing, and the gold center glows with shared resonance. The violet imprint grows as the second tone profile blends in. [See how the dials work](Design/Expression.md).

### Arrange a performance

- **Three layers, 17 instruments.** Combine 13 synth voices with sampled tenor sax, solo violin, cello section or flute. Route layers to melody or chords, then shape the mix with echo, tempo-synced delay, reverb, drive and compression.
- **Per-finger blending.** Press **O** to cycle through [Stack, Rise and Morph](Docs/Guide.md#blend-layers-by-touch) while playing or listening to a take.
- **Twelve scales.** The home row follows the notes on the water. Keys **1–7** choose in-scale chord voicings that consider the chord you just played.
- **Gesture looper.** **R** records, **P** plays, and **←** or **→** changes the sound during playback. Export a 48 kHz, 24-bit stereo WAV with **⌘E**.
- **Discover.** Press **I** to explore new combinations, then **V** to audition each with the same phrase. Your ratings train a local preference model that makes room for unfamiliar sounds.
- **MPE output.** Select **InstruPad MPE** in your DAW. The lower zone uses channels 2–16 and ±48 semitones of bend. Choose **CC74 → Aftertouch** to send deeper pressure separately from initial pressure, or use vertical slide or neural timbre.

<details>
<summary><strong>See the pressure editor and keyboard shortcuts</strong></summary>

![Aftertouch pressure curve with three contacts and controls for Start, Peak and Depth](Docs/Images/aftertouch.jpg)

![Keyboard map showing individual notes, voiced chords and transport shortcuts](Docs/Images/keys.jpg)

</details>

## Build from source

Use a Metal-capable Mac running **macOS 14 or later** and **Xcode 16 or newer** with the macOS 15 SDK or later. The Swift package has no external dependencies. The prepared sample bank, model weights and shaders are included.

```sh
git clone https://github.com/NeoVand/InstruPad.git
cd InstruPad
./build.sh
open dist/InstruPad.app
```

The script builds the enhanced edition for the current Mac and applies an ad hoc signature. To build the sandboxed edition, use the [Xcode project and distribution guide](Docs/Distribution.md).

To render *The Last Light* yourself, run [`Tools/Performance/render.sh`](Tools/Performance/render.sh) on a Metal-capable Mac with FFmpeg and libx264 installed. It writes the stereo MP4 and silent preview to `Docs/Video`. The offline render uses no microphone or physical trackpad.

### Trackpad access and privacy

Enhanced input uses the undocumented macOS MultitouchSupport framework during foreground performance. It estimates pressure separately for each contact from available force and footprint data. A Mac has one shared Force Touch click signal, so InstruPad assigns each click to the most likely finger. Hardware, palm rejection and OS support vary. Turn **Touch** off to use AppKit positions and shared click pressure.

[Gesture Lock](Docs/Guide.md#gesture-lock) optionally uses Accessibility permission to filter desktop swipes during Perform. The instrument works without it. Audio, gesture inference, saved takes and Discover ratings stay on the Mac. MPE output is opt-in.

## Inside the instrument

| Component | Where to start |
| --- | --- |
| Trackpad, pitch and expression | [Sensor input](Sources/Instrument/Trackpad.swift) · [Hand engine](Sources/Instrument/HandEngine.swift) · [Aftertouch](Sources/Instrument/Aftertouch.swift) |
| Phrasing | [Layer blending](Sources/Instrument/LayerBlend.swift) · [Legato](Sources/Resonator/Legato.hpp) · [Pressure repeats](Sources/Instrument/PressureAttack.swift) · [Sympathetic resonance](Sources/Resonator/Soundboard.hpp) |
| Real-time audio | [C++ voices](Sources/Resonator/Voice.hpp) · [Harmonic processing](Sources/Resonator/Color.hpp) · [Effects and peak protection](Sources/Resonator/Space.hpp) |
| Gesture learning | [Training and validation](Tools/Neural/README.md) · [Discover and bend models](Tools/Neural/Practice.md) |
| Visual design | [Metal water](Assets/Ocean.metal) · [Early sketches](Design/Explorations.md) · [Blue glass](Design/Console.md) · [Nocturne](Design/Nocturne.md) |

Run the Swift and DSP checks or render your own comparison without opening the interface.

**Compare all 61 factory instruments.** Run `python3 Tools/Performance/first-touch.py` with FFmpeg installed. Open `.build/FirstTouch.m4a` in QuickTime and choose a chapter by sound name. Every chapter plays the same pressure swell through both clicks, then short taps, overlapping notes and two chords. The levels are the instrument’s own. [How the comparison works](Docs/Guide.md#compare-factory-sounds)

```sh
swift test -c release
Tools/DSP/test.sh
dist/InstruPad.app/Contents/MacOS/InstruPad --render-sea-glass dist/Sea-Glass.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-phrasing dist/Phrasing.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-phrasing dist/Phrasing-Before.wav --bypass
dist/InstruPad.app/Contents/MacOS/InstruPad --render-aftertouch dist/Aftertouch.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-aftertouch dist/Reference.wav --bypass
```

### Credits

The acoustic voices use 99 prepared recordings from Versilian Studios’ CC0 libraries. See the [recording credits](Assets/Samples/Credits.md) and [sample preparation tools](Tools/Samples/README.md).

The pressure ranges and layer controls draw inspiration from how deeper pressure reveals sounds on [Expressive E’s Osmose](https://www.expressivee.com/2-osmose), the independently blended sounds in [Noisy 2](https://www.expressivee.com/88-noisy-two) and the gesture assignments in [Ctrl-E](https://www.expressivee.com/200-ctrl-e). InstruPad has its own synthesis and gesture code.
