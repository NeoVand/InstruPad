# Playing InstruPad

[Overview](../README.md) · [Phrasing](#play-a-phrase-without-lifting) · [Layer modes](#blend-layers-by-touch) · [Aftertouch](#polyphonic-aftertouch) · [Keys](#controls) · [Setup](#gesture-lock) · [Build](#build)

## Open or restart

Open the app in Finder or run `open dist/InstruPad.app` after [building](#build). **⌘Q** saves and quits. **⌘R** or **InstruPad → Restart InstruPad** saves, quits and reopens the app. You can check the running version in the InstruPad menu.

## Play a phrase without lifting

[Listen to the 15-second study](Audio/phrasing.m4a?raw=true) · [Hear the same gestures with the new phrasing bypassed](Audio/phrasing-before.m4a?raw=true)

Both versions use the same [simulated contacts and Mac keyboard chords](../Sources/Instrument/PhrasingStudy.swift). To try the gestures, turn **Touch** on, choose **D major pentatonic** at octave **0** and press **Return** to enter Perform. Press **Return** again to adjust controls between phrases.

### One bow across an octave

To play the opening line, choose **Rosin & Air** in **Guided**. Hold **1** for the cellos. With one finger, slide from D4 at the center to D5 at the right edge and back. Keep the weight steady through the turn. The violin changes register without starting a new bow. Try **Snap** for a new bow on each note.

### Another pluck on the same note

Listen from 5 to 10 seconds. After three fingers land on Koto, pressure alone produces 13 more plucks. Try **Driftwood** for a similar sound. **Repeat** is off by default. Press **Y** to turn it on. Play a firm note, ease back until it is quiet, then press quickly in place. Alternate two fingers while a third stays still. The speed and weight of each rebound shape the attack.

In **Pressure → Repeat**, choose **Normal** to start. **Light** responds to a shallower dip. **Firm** needs a deeper release and a sharper return. **Y** switches the chosen response off and on. If repeats feel hard to reach, [calibrate light and full pressure](#tune-your-touch) with **Q** and **W**. Stay below the first click. A slow swell lets the same note grow.

Hold **B** to keep the pitch steady and suppress repeats while playing tremolo. In Guided, Halo, Drift and Bloom can sustain under another layer’s fresh attack. In Snap, a repeat strikes every active layer.

Arm an empty loop with **R** while holding a note. Your next pressure repeat can start the recording.

**Y** controls live attacks. It leaves recorded attacks intact. If you hear a pulsing volume on a held note, try **comma** to bypass Tremolo. If repeats continue after lifting your finger, try **period** to mute Echo. The small power buttons beside those knobs do the same thing. Both switches work during playback and remember your settings across presets. The **Pulse** destination of the Motion LFO has its own Depth dial.

### Let another note ring

Play the final five seconds on **Undertow**. Press **U** to load it. Raise **Depth** and **Hand Link** under Neural Expression. Rest a finger lightly on D3 at the left edge. Play D4 or A4 with a second finger, then lift just that finger. Listen for the ring that remains in the low D. Try again with **Hand Link** at zero.

The virtual soundboard lets each finger’s sound excite matching harmonics in the other held notes. The two lights in **Hand Link** follow finger spacing. The gold center brightens as the resonance grows. Each recorded take has its own soundboard, so separate overdubs stay independent. Takes from before 2.7 keep their original attack behavior and play without the new resonance.

## Blend layers by touch

[Listen to Sea Glass](Audio/sea-glass.m4a?raw=true). The first five seconds are one sustained D4. The second half is a duet. Both use simulated touches and the default Gentle curve.

With Discover closed, press **U** then **→** for **Sea Glass**. This preset opens in **Morph**. Land softly for Flute, lean into Solo Violin, then press deeper for Undertow. Add a second finger and keep it on the flute while the first plays the violin. Each finger controls its own blend through pressure, aftertouch and the gesture model.

Choose a mode above the four Neural Expression knobs or press **O** to cycle modes while playing live or listening to a take.

| Mode | What happens as you press |
| --- | --- |
| Stack | All layers play together at the balance set by their faders. This is the original behavior. |
| Rise | A stays present as B fades in, followed by C. |
| Morph | The sound moves from A through B to C with an equal-power crossfade between neighbors. |

The blend follows the order of the enabled trackpad layers. Each fader sets its layer’s maximum level. Muted layers, layers at zero and keyboard-only parts are skipped. Try muting B in Sea Glass to go directly from flute to Undertow. Mac keyboard notes and chords keep their regular mix.

The layer mode belongs to the sound. Save it with the heart. The gesture network can shift the middle of a crossfade by up to eight percentage points using the note’s energy, air and body. Turn **Neural** off with **N** to hear just the pressure and aftertouch mapping. A single surface layer still plays across the whole pressure range.

Try changing one instrument while you hold a chord. The other voices carry on, and a recording remembers the change. During playback, edits apply to the existing takes. Use **Restore recorded instruments** in the bars menu to get their original mixes back.

## Polyphonic aftertouch

Hold three notes in **Undertow** and slowly add weight to just one finger. The upper harmonics on that note should open. Ease back without lifting and play the same gesture on a different note. Try it with **Hand Link** at zero to isolate each finger. A click is optional.

![The aftertouch editor showing the simultaneous depths of three contacts](Images/aftertouch.jpg)

Press **C** in Controls and choose **Aftertouch** above the graph. Press **Return** to play while you watch the dots. Return to Controls to adjust the response.

| Setting | What to listen for |
| --- | --- |
| Start | Move it just above your resting pressure. The default is 50% of estimated load. |
| Peak | Aim for your strongest comfortable lean. Lower it if you rarely reach the top of the curve. The default is 86%. |
| Depth | Set the amount of tone change. At zero you still have level, bloom and both click layers. |

Use **Reset** on that tab to restore these three defaults. The **Level** tab separately sets loudness. Try setting **Full pressure** below **Peak** to keep shaping a sustained note without increasing its calibrated level. For short-travel trackpads, move Start and Peak closer together. New takes remember the result of these settings on each note. Recalibration leaves existing takes intact.

[Listen with aftertouch](Audio/press.m4a) · [Compare with Depth at zero](Audio/rest.m4a). The two performances use identical [synthetic contact data](../Sources/Instrument/ExpressionStudy.swift). In the first chord the upper, middle and lowest notes take turns opening while all three are already at full calibrated level.

The physical Force Touch click is a single signal. On the first click the app estimates which finger pressed, then reserves both stages for that finger until release. If that finger lifts first, the accent stays off until a fresh click. The continuous curves can still run on several fingers at once. Hand Link can intentionally mix information from other fingers into the neural sound.

## Playing and editing

Press **/** or click **Keys** for the [keyboard map](Images/keys.jpg). Play the top two rows with your Mac keyboard or click and hold them in Controls. The chord row shows the notes in each voicing. The home row follows the current scale and octave. The map stays open during Perform. Press **/** again to return to the layer controls. Press **?** or **⌘/** for the scrollable guide with a larger text option.

Motion LFO now eases into a rhythmic gesture while keeping the note attack immediate. The shell’s folds, reflected light and rate readout ease independently when a new finger takes over. The [design study](../Design/Keys.md) shows how the readout fits above the glass.

[Nocturne](../Design/Nocturne.md) puts the controls on a continuous graphite surface. The amber pointer and illuminated arc show a dial’s setting. A reflection at the foot of the dial shows the signal passing through it. For pan, the scale lights up to either side of center.

- Hold **1** and tap **A** on the Mac keyboard with Undertow selected. Aqua, amber and violet connect the layers to their faders. Each instrument has its own landscape. Its ridges rise with the layer’s output and the highlight follows pan. The small meters beside the layer names show pre-master activity including release tails. The grille follows the master output.
- Spread your fingers. The glass behind Neural Expression catches light at each contact. Wider fingers illuminate more of the surface. Press through the first and second clicks to see amber and violet light. Rock a finger to move the light around the shell. Each group of three folds follows one of the eight harmonics in the loudest gesture.
- Lift your hand and watch the echo and reverb dials follow their separate returns. The compressor light shows gain reduction. After recording a take, the loop strip shows note positions and durations. Press **P** to follow the playhead.

The lights read gesture and audio data on the water renderer’s clock. A shared drawing pass keeps the control lighting separate from the playable Metal surface. The visualizations never write back to the sound settings. The screenshots use simulated contacts and keyboard notes.

**Return** switches between Perform and Controls. In Perform the trackpad belongs to the instrument. Press Return again for the pointer. Click a selector anywhere on its face to choose a sound or change the key, scale, rhythm or routing. Profile choices describe the character of each tone. The little bars beside each scale show the steps it contains.

In Controls, rest the pointer on a dial or fader to see its [value, purpose and position on the scale](Images/feedback.jpg). Drag to change it, hold Shift for fine changes and double-click to reset. During Perform this strip always shows the playing shortcuts.

At the [first click](Images/body.jpg) the fingertip turns amber and sends a small ripple across the water. The [second click](Images/air.jpg) adds a larger violet wave. A lighter ripple follows the release. The color stays with the finger carrying the click layer. Press the **1 Body** or **2 Air** lamp in Controls for a silent ripple preview. The physical click response follows the stages macOS reports, independent of the sensitivity curve. When Reduce Motion is on, the color stays local.

## The console

Press **Return** to perform. The glass is centered above the built-in trackpad in full screen. InstruPad reads the active sensor dimensions and converts millimeters to screen points with the full display size. If the window is too small, the ruler shows a fit percentage. Enlarge it or enter full screen to recover physical size. A window pushed too far to one side will indicate **Shifted**.

Click the **ruler** in the top strip to check the 50 mm reference against a physical ruler. If the display reports inaccurate dimensions, correct the display width first. Enter the active width and height of a different pad or adjust horizontal offset for a separate display. The settings persist on this Mac. **Reset to Auto** removes the overrides.

**Touch** enables enhanced input. Use the four large dials above the three layers to shape the neural response. The upper-left wheel follows the hand rhythm. Each layer has its own instrument, pan, input selector and octave. Set the three levels and master with the faders at lower right. The water always uses the same coordinates when calibrating pressure or browsing sounds.

## Mixer and headroom

Compare [Pacific Glass in 1.8](Audio/mix18.m4a) with [the same phrase in 1.7](Audio/mix17.m4a). The source WAVs were matched to −14.5 LUFS integrated before AAC encoding. Only the older file was attenuated after export, by 4.7 dB. Listen to the top of the chords and the sustained deep press near the middle. These are [simulated gestures](../Tests/InstrumentTests/CleanMixTests.swift) through the native audio engine.

The mixer leaves room for loud chords before Drive, delay and reverb. The compressor now reduces strong signals without an automatic output boost. A short stereo lookahead stage estimates peaks between samples at four times the output rate. This protects both channels together. The output can be quieter at the same master setting. For the cleanest sound set **FX → Drive** to zero. Raise it deliberately for saturation. Existing settings are preserved.

The engine also reduces the grain distortion and high-frequency noise in the voices, fades out repeated plucks faster on long slides and diffuses the reverb before the tail builds. The direct sound stays separate from the reverb. The WAV exporter compensates for the peak protection delay.

## Play the motion LFO

Press **U** and **Return**. In Guided or Snap, hold a note, then rock in place for a couple of cycles. Start with small strokes and gradually make them wider. Each finger has its own oscillator. Your rhythm sets the speed, the width of the stroke sets the depth and the oscillator fades smoothly when you stop. The default keeps finger vibrato off, so rocking leaves the scale pitch steady.

Press **E** to cycle destinations while playing. **Flow** sweeps the harmonics and moves the stereo image a quarter cycle out of phase. **Tone** sweeps just the harmonics and filter. **Pan** moves the note between speakers. **Pulse** swells and softens the note. **Motion LFO** adjusts the destination, rate relative to your rhythm (½×, 1× or 2×), depth and fade. The default fade lasts 0.48 s.

In the [12-second motion and pull study](Audio/motion.m4a), the first note rocks faster from 1 to 4 seconds. Listen for the first click at 6.75 seconds, the deeper click at 7.25 seconds and the pull beginning at 8 seconds. [See the oscillator on the surface](Images/motion.jpg). The study and preview use simulated contacts.

## Two clicks, one continuous note

Press **U** for Undertow and **Return** to play. Start near the middle of a lane and keep one finger down. Listen for the changes in the [eight-second Touch Study](Audio/touch.m4a), rendered from simulated gestures.

1. Roll from your fingertip onto the pad of your finger. The shape around the note follows the estimated contact ellipse. With Neural on, the widening contact blends a second timbre into that note. Set the destination at the upper right of **Neural Expression** and dial in **Area Blend**.
2. Press to the first click for **Body**, a warm fundamental and octave. The second click keeps Body and brings in **Air**, a brighter stereo layer. Ease off to let them fade. All 17 voices have both layers, even with Neural off. Adjust their levels in **Pressure**.
3. With Neural on and **Guided** or **Snap** selected, hold the second click until you see **PULL**. Keep pressing while pulling left or right beyond 2.5% of the pad width. Hold past that point for 48 ms to start the bend. You can then ease off while bent. Return to the center for unison. Releasing the click before pulling cancels the bend. Full range takes 20% of the pad width. **Pull** defaults to two semitones each way. Set it to zero to keep the layers without the bend.

The pad reports a shared click stage. For a chord, InstruPad assigns it to the finger showing the strongest recent push. The [training notes](../Tools/Neural/Practice.md) explain the hardware limits and the bend response.

## Discover

Use **Discover** at lower left or press **I** to switch the arrow keys to generated sounds. Press **V** for the same short comparison phrase on each sound, or play it yourself. **=** likes a sound and **−** dislikes it. Press the same key again to remove a vote. **→** brings up another instrument and **←** goes back. Use the heart to keep a favorite. **I** returns the arrows to preset browsing.

Ratings stay on this Mac and shape future combinations of voices, pressure response and effects. Every fifth new suggestion draws from lead voices outside the last twelve. See [how to train Discover](../Tools/Neural/Practice.md) and [performance measurements](../Tools/Neural/MetalStudy/README.md).

## Gesture Lock

Press **Return** to enter Perform. On the first setup, choose **Set Up Gesture Lock…** and enable InstruPad in **System Settings → Privacy & Security → Accessibility**. Come back and press **Return** to play. You can also start setup with the **shield** in the top strip. If macOS still shows an older locally signed build in Accessibility, remove that entry and add the copy you plan to play.

The **checked shield** beside Controls means the system gesture filter is active. Try a horizontal three- or four-finger slide, a vertical sweep and a spread. The filter targets desktop switching, Mission Control, App Exposé, Show Desktop and trackpad scrolling. **Return** gives you the pointer back, **Esc** also stops the sound and **⌘Tab** still switches apps. Capture releases on focus loss, sleep and exit from full screen. InstruPad never changes your trackpad settings.

**Play Without Lock** leaves system swipes available. A warning shield also appears if macOS denies or disables the filter. The instrument still locks its own window and consumes app gestures including swipes, zoom, rotation and Quick Look. The optional filter uses a session event tap restricted to scrolling and [Dock gesture events](https://github.com/oomol-lab/dockswipe#how-it-works). These gesture codes are undocumented. macOS may still intercept edge gestures or other shortcuts. For a gesture that still interrupts a performance, check **System Settings → Trackpad → More Gestures**.

## Tune your touch

Press **C** for the pressure curve or click **Calibrate** under Pressure. **Gentle** is the new default, including when opening a 1.3 session. Try **Balanced** for more presence at medium pressure or **Linear** to hear the full sensor range directly. The old single sensitivity setting is replaced by this curve. Your calibration is saved with the session and applies across sounds.

1. In **Perform**, rest one finger as lightly as you would at the start of a phrase and tap **Q**. The pressure graph opens automatically.
2. Press as firmly as you would like to play and tap **W**. That pressure now reaches full level. Ease off without lifting.
3. Use **[** for a gentler response or **]** for a louder one. Press **0** with the panel open to restore Gentle. **C** closes the graph.

The curve opens above the layers, leaving every lane playable. Each marker pairs raw pressure with the level reaching the instrument, including stabilization during vibrato. The numbers follow the strongest contact. In Controls, drag along the plot to preview any input. In Controls, raise **Light touch** to extend the quiet part of the curve, lower **Full pressure** to make the loudest notes easier to reach or lower **Sensitivity** for finer control at very light pressure.

Use enhanced trackpad input for the most detail. In AppKit mode the initial contact is fixed at 30% until the first click, then a shared Force Touch signal is assigned to one contact. Motion, tremolo and bloom retain their own signals. Pressure dynamics work with Neural on or off. The typing keyboard, mouse, earlier recordings and bundled studies keep their original dynamics. Each new recorded note saves the curve output so later calibration changes leave the take intact.

## Pressure, vibrato and tremolo

Start with **U** and **Return**. Rest a finger lightly on a note, lean into it, then ease off. The attack responds right away. Holding a firm press for about 1.3 seconds adds resonance, sustain and a wider stereo image. In Undertow, the fourth and sixth harmonics grow more prominent during the second half of the press. The Bloom meter follows the buildup.

To add finger vibrato in **Guided** or **Snap**, raise **Finger Vib** under Motion LFO. Try 12 cents for a light shimmer. Rock one fingertip side to side or up and down. The first two turns establish the center and rate. Each finger bends its own note with the actual direction and width of the stroke. An automatic vibrato fades back while you play your own. Small changes in contact area are smoothed to keep the note ringing. Hold still to return to the scale note. For a continuous slide, hold **Shift** or select **Glide**.

Each pitch class has its own tint across the ocean. The number beneath an active lane name shows the bend in cents relative to that scale note. The guide bends with it. Finger position, calibrated level, motion, pressure bloom and the eight predicted partials shape the water nearby. This is a visualization of the performance controls.

For **tremolo**, pulse pressure in place or hold **B** while rocking. Press the comma key **,** to switch Tremolo off and back on at the same depth. The wheel shows the active LFO rate in Hz. Pitch movement appears in cents under the lane name. Faster travel brings out brighter partials even on a light touch.

**Pressure** adjusts the curve and bloom time (0.4–2.5 seconds). **Motion** sets motion sensitivity. **Motion LFO** includes maximum finger vibrato (0–60 cents) and tremolo depth. Previously saved explicit vibrato settings still apply. New takes store the oscillator and bend separately from the scale note, so the gesture survives a change of key. MPE carries the same per-finger pitch. With neural MPE enabled, Flow and Tone also shape CC74 and Pulse modulates pressure. Pan stays local.

In the [11-second audio example](Audio/tremolo.m4a), listen for the stationary press first, then an accelerating horizontal tremolo around 4.3 seconds, pressure pulses around 7.1 seconds, and a vertical tremolo near the end. The example uses simulated contacts. To play it inside the app with an empty loop, select **Load pressure & tremolo study** in the bars menu. This loads Undertow at 84 BPM.

## Play the neural instrument

The [four dial faces](../Design/Expression.md) follow the strongest gesture for each control, so different fingers can light different knobs. Hover to read the exact setting. The amber pointer and segmented rim always show the value you set.

| Dial | Try this |
| --- | --- |
| Depth | Lean into a note. The blue water rises with the calibrated level, scaled by neural depth. |
| Motion | Move sideways or vertically. The turquoise strands bend and flow with speed, then settle when you stop. |
| Hand Link | Add a finger, then open and close the span between your fingers. The lights separate with distance. The gold center glows as the notes ring together. |
| Area Blend | Roll a fingertip flatter. The violet imprint follows the amount of the second profile in the sound. |

Live notes and recorded gestures can both light the dials. Separate overdubs keep separate hand gestures. Takes from before 2.6 lack hand link data, so their link indicator stays at rest. With macOS Reduce Motion enabled, light intensity carries the feedback and the shapes stay still.

Press **U** to load **Undertow**, then **Return** to play full screen. Hold a note in the middle, gradually roll a fingertip flat, then gently rock back and forth within the same lane. Add two more fingers. Keep one still and fan the others out. Hold **1** on the Mac keyboard for a softer chord underneath. To hear the four-bar study, press **P** with Undertow selected and an empty loop. The [Undertow study](Audio/undertow.m4a) and the [version with the network bypassed](Audio/bypass.m4a) use the same simulated gestures.

The **Neural Expression** panel changes how the hand shapes the sound. **Depth** blends in the predicted spectrum. **Motion** sets sensitivity to travel and direction changes. **Hand Link** controls how strongly the whole hand influences each finger. At zero, the voices respond independently. A broad reported contact can soften the upper harmonics and add body. The motion wheel shows the predicted harmonics in eight groups of rays. The pressure graph tracks each finger, and the click lights indicate the deepest active stage.

**T** cycles Tide, Breath, Bow, Glass and Reed. Try switching while a note sustains. **N** toggles neural sound on live contacts without retriggering them. Undertow uses the eight predicted harmonic amplitudes with extra resonance from pressure and motion. The other 16 voices use the same predictions to reshape their existing timbres. The pitch guide still selects notes. Ordinary keyboard presses use their own voice envelopes. Recorded touches preserve the neural predictions, including depth and bypass, through playback and export.

The [local model](../Tools/Neural/README.md) was trained with 65,536 synthetic gesture examples and measurements from the 99 bundled acoustic recordings. Live input stays on the Mac. The app restores the previous session when present.

## Latency

Click the **frames** display at the top after playing. The initial request is 128 frames. The app remembers your last accepted buffer choice. Try 64 frames for the shortest wait on a capable device. If playback clicks, increase the size. A device can reject a requested size. The panel reports the actual buffer. Its p95 readings show the time or budget that 95% of the latest observations fell within.

Gesture time covers the performance queue, neural prediction and synth submission. Callback wait measures time to the next render callback. The output estimate includes a buffer, peak protection (30 frames at 48 kHz) and reported hardware delays, so these figures overlap. A large device delay can dominate the result, even at 64 frames. Try a wired interface or headphones and compare the reported output paths. The timing panel and muted stress test (`--measure`) exclude physical touch acquisition and acoustic onset.

## A La Jolla phrase

1. Select **La Jolla** in the blue preset display, **D** and **Major pentatonic** and **Guided** in the Sound panel on the left. Press **Return** for full screen. Rest a finger near the middle of the trackpad. No click is needed.
2. Hold **1** on your Mac keyboard. Slide the finger right two lanes, then back. Move toward the top to brighten the sound. Make another contact with a second finger for a separate voice. Try a slow roll from the fingertip toward the pad of your finger.
3. Change the bass and harmony with **1**, **5**, **2**, **4**, one chord per bar. Watch the note names light up. Press **R** before the first chord of a new pass. Once the four bars repeat, press **→** twice to reach **Blue Hour**. Play a tenor sax line over the loop.
4. Press **Return** to use the pointer again. Try a new scale or key while the loop runs. To save a stereo WAV, use **⌘E**.

## Controls

| Input | Result |
| --- | --- |
| Return or Perform | Enter full screen and play. Return again switches between the pad and pointer. |
| Esc | Silence voices and effects, stop playback and restore the pointer. Press again to exit full screen. |
| Trackpad | Horizontal pitch, vertical tone, contact intensity for dynamics. Click and drag the waves to audition in a window. |
| C | Show or hide the pressure curve. With the panel open, 0 resets to Gentle. |
| Q / W | In Perform, set light and full pressure using one finger. In Controls, open the curve and show instructions. |
| [ / ] | Reduce or increase pressure sensitivity by five percentage points. |
| U / T / N | Load Undertow, cycle neural profile or toggle neural sound on live touches. |
| O | Cycle Stack, Rise and Morph during performance or playback. |
| Y | Toggle pressure repeats. Choose Firm, Normal or Light under Pressure. The default is Off. |
| , (comma) | Toggle Tremolo and keep its depth setting. |
| . (period) | Bypass or restore Echo and keep the delay settings. |
| E | Cycle motion LFO destinations through Flow, Tone, Pan and Pulse. |
| I | Open or close Discover. While open, use the left and right arrows to compare suggestions. |
| V / = / − | In Discover, play the comparison phrase, like or dislike. Repeat to stop or undo. |
| A S D F G H J K L ; ’ | The 11 displayed notes, using physical US home-row positions. |
| 1 through 7 | In-scale chords. Each new voicing considers the preceding chord. |
| Hold B | Hold pitch and suppress pressure repeats. Rock for tremolo. New fingers still land on their own notes. |
| Shift | Temporarily allow continuous bends. On the typing keyboard it gives a brighter, stronger attack. |
| Space | Sustain until released. |
| Z / X | Octave down or up, leaving the recorded register intact. |
| ← / → | Previous or next sound. |
| ↑ / ↓ | Master volume. |
| R | Arm the first pass. On a playing loop, queue an overdub on the next downbeat. Press again to end a take early or cancel arming. |
| P | Play or stop. On an empty loop, load the Undertow study when selected, or the La Jolla demo for other sounds. Both follow key and scale. |
| M | Toggle the metronome during playback and recording. |
| ⌘Z / ⌘E | Remove the last recorded pass or export the loop as a 48 kHz, 24-bit stereo WAV. |
| ⌘R / ⌘Q | Restart or quit InstruPad. |
| / | Show or hide the playable keyboard map. |
| ? or ⌘/ | Open the playing guide. |
| ⌃⌘F | Toggle full screen. |
| ⌘H / ⌘W | Hide InstruPad or close the window. |

## Pitch and harmony

**Guided** starts exactly on a scale note. Each finger remembers its last lane. A small reversal at a boundary keeps the same pitch, while a fast run needs less movement in its current direction. Plucks and mallets strike the new notes and sustained synth layers connect them smoothly. **Snap** rearticulates every layer when you move into a new lane. Both modes reserve space for a small rocking gesture at the edge.

**Glide** supports bends with gentle attraction toward lane centers. **Free** allows continuous movement from an in-tune landing. Hold **Shift** to override the pitch guide temporarily.

To play sax, violin, cellos or flute legato, slide a finger in **Guided**, **Glide** or **Free**. As you travel across registers, the instrument blends into the sustained part of the next recording. Your pressure and vibrato continue through the change. Lift and land again for a fresh attack.

Seven chord keys use scale tones, including custom voicings for five- and six-note collections. The voicing search balances bass spacing, common tones and melodic movement. Highlighted pitch classes show where the chord is on the pad. A scale can contain tensions, particularly blues, whole tone and chromatic. For a forgiving starting point, try a pentatonic scale.

Each recorded gesture retains its original pitch and key. Changing to a scale of the same size maps degrees directly. With different scale sizes, shared notes and close movements are preferred. Some notes can converge onto the same pitch. Changing back recalls the original pitches. The accompanying WAV preserves the original D major demo with its played bends.

## Sounds, layers and effects

- Choose a preset from the blue preset display. The heart stores the exact layer and effects settings in the saved sounds menu.
- Click a layer name to choose Undertow, one of 12 other synth voices, or four [sampled instruments](../Assets/Samples/Credits.md). Click the light to mute. Tenor sax and solo violin blend two recorded dynamics as you press. They use sustained samples, so extreme pitches, repeated attacks and long bends will sound different from a live player.
- The mixer faders adjust each layer’s gain. The three layer strips set pan, octave and input. Melody follows the surface and letter keys. Keyboard only includes chords. Chords only follows the number row. For a split setup, try **Blue Hour** or **Rosin & Air**.
- **Sound** adjusts tone, vibrato and envelope times. **Effects** adjusts stereo delay, feedback, reverb, drive and compression. Echo sets the amount and Delay sets the beat division. Drag a knob up or right, hold Shift for fine changes, or double-click to reset. Press C to adjust the pressure response curve.
- Press **,** for Tremolo or **.** for Echo. You can also click the shortcut beside either knob. **OFF** means the effect is bypassed. Tap again to hear your settings, even during playback.
- During playback, **←** and **→** or the preset menu switch the sound of held and upcoming notes. Choose an individual layer to change just that part. Timing, pressure, bends and the original takes are preserved. The new mix carries through to the next pass, relaunch and WAV export. Use **Restore recorded instruments** in the bars menu to return to the original sounds. Choose a different sound while stopped to play over the loop or record another part without changing earlier takes.
- The loop-length menu chooses 1, 2, 4, 8 or 16 bars of 4/4 before recording. The current session and loop are restored on relaunch. The app keeps one working loop under ~/Library/Application Support/InstruPad. Export before clearing it. Effects are global and also shape existing takes.

## MIDI and touch hardware

Click **MPE** to expose **InstruPad MPE** as a virtual Core MIDI source. Enable it as an MPE input in the receiving application. Select the lower zone with 48-semitone member bend range. Channel 1 manages the zone, and channels 2–16 rotate through live notes carrying individual pitch bend, channel pressure and CC74. Use the top-right menu to resend configuration after attaching a receiver. Turn down the local master to hear just the receiving instrument. The virtual source sends live gestures once each, independent of the number of internal layers. Loop playback stays local.

When a pressure repeat fires, InstruPad ends that finger’s MIDI note and sends a new note with the rebound velocity. Guided legato uses pitch bend on the existing member channel. Layer blending and the soundboard run in the local synth.

Choose **CC74** beside MPE to control what the receiving instrument hears. Assign CC74 to a timbre parameter in the receiving patch if it ignores that controller.

| Mode | Member channel pressure | CC74 |
| --- | --- | --- |
| AT · Aftertouch | The current calibrated level raised to 0.78 for finer low-level detail | Each finger’s deeper pressure envelope |
| Y · Vertical slide | Calibrated level | Vertical position on the pad |
| NET · Neural timbre | Level shaped by energy, pulse and tremolo | Focus and motion tone blended with vertical position |

The default for new sessions is AT. Upgrading from a session with neural MIDI enabled keeps NET. Select Y for the earlier direct slide mapping. These are MIDI 1.0 MPE member-channel messages. A receiver listening only for MIDI Poly Key Pressure will need an MPE-compatible input or translation.

The split between pressure and CC74 follows the [Osmose MPE mapping](https://www.expressivee.com/what-is-mpe-30). The instrument-specific responses draw on [Ctrl-E’s approach to gesture mapping](https://www.expressivee.com/200-ctrl-e). InstruPad implements its own estimator and synthesis. It uses no Expressive E patches or plug-ins.

Enhanced input uses optional, undocumented MultitouchSupport symbols on the default trackpad only during a foreground performance. It estimates pressure from contact area and available force information. Hardware and macOS versions vary. Disable enhanced input from the top-right menu for AppKit touch positions with shared post-click pressure. The enhanced path accepts up to 16 reported contacts. A ten-contact simulation is included. Real contact count and palm rejection vary by device. The app cannot recover a suppressed contact or reliably distinguish a palm from a thumb. Force Touch click stages are shared across the pad. Switching apps releases capture and live notes.

## Build

Requires macOS 14 or newer, a Metal-capable Mac and Xcode 16 or newer with the macOS 15 SDK or later. The local build targets the architecture of the build machine. It is ad hoc signed for local use.

To package a new version without replacing the running bundle, use `./build.sh --side-by-side`. It creates `dist/<version>/InstruPad.app` and refuses to overwrite an existing versioned build.

```sh
./build.sh
open dist/InstruPad.app
swift test -c release
Tools/DSP/test.sh
dist/InstruPad.app/Contents/MacOS/InstruPad --render-demo "dist/La Jolla.wav"
dist/InstruPad.app/Contents/MacOS/InstruPad --render-neural dist/Undertow.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-neural dist/Undertow-Bypass.wav --bypass
dist/InstruPad.app/Contents/MacOS/InstruPad --render-expression "dist/Pressure and Tremolo.wav"
dist/InstruPad.app/Contents/MacOS/InstruPad --render-aftertouch dist/Aftertouch.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-aftertouch dist/Reference.wav --bypass
dist/InstruPad.app/Contents/MacOS/InstruPad --render-phrasing dist/Phrasing.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-phrasing dist/Phrasing-Before.wav --bypass
dist/InstruPad.app/Contents/MacOS/InstruPad --measure
```

The Swift package has no remote dependencies. The app bundles the Metal source and all prepared recordings. The C++ stereo DSP runs inside an AVAudioSourceNode. [Sample preparation](../Tools/Samples/README.md) is optional. Tests cover contact decoding, harmony, layered playback, loop adaptation, Core MIDI and WAV export. The MIDI test can skip if Core MIDI is unavailable.

## Measuring interface latency

Run `PAD_BENCH=1 swift test -c release --filter ConsolePerformanceTests.testResponsiveness` to show a temporary 1440 × 900 window. The silent test simulates five moving contacts, continuous changes to Timbre, and idle time. It reports the gap between main run-loop callbacks requested at 120 Hz and the rate of water draw calls. These measurements describe responsiveness under load. They exclude physical touch acquisition, sound onset, and the display’s presentation delay. Use `--measure` separately to check the audio engine.
