# Playing InstruPad

[Overview](../README.md) · [Phrasing](#play-a-phrase-without-lifting) · [Layer modes](#blend-layers-by-touch) · [Aftertouch](#polyphonic-aftertouch) · [Keys](#controls) · [Setup](#gesture-lock) · [Build](#build)

## Open or restart

Open the app in Finder or run `open dist/InstruPad.app` after [building](#build). **⌘Q** saves and quits. **⌘R** or **InstruPad → Restart InstruPad** saves, quits and reopens the app. You can check the running version in the InstruPad menu.

## Explore the 3.5 preview

Click the **graduation cap** or press **?**. The twelve illustrated lessons start with a single finger and go through MIDI sync. On **Trackpad**, drag to choose your first note and click **Listen**. Follow the dot on Silk. It slides two notes, returns and holds as the first click brings in Body and the second adds Air. The example uses your key and scale. It plays locally, outside your loop and MIDI output.

Choose **Fit touch** to [tune the pressure range](#tune-your-touch) or go to **Mac keys** to add chords. Watch the [Low Sun walkthrough](../Docs/Video/LowSun.mp4) to hear the new voices together.

**Build a sound.** Click the big instrument name, then choose **Electric keys → Beach Bum**. The sound browser switches the whole mix. Clicking an individual layer name changes just that part. There are 66 new recipes across Twin Prism, E Piano, Organ, Wavetable, Axis, Dissolve, Hard Sync, Simple and Bandpasser. These native models adapt the OP-XY Agent synthesis approach for per-note expression. The 16 original performances are under **Originals**.

**Play the knobs.** Click the slider icon beside the layer meter or press **⌥1–3**. The center of the instrument shows that layer’s controls. Hold a key while changing **Punch** and **Tine** on the piano, **Rotor** and **Speed** on the organ, or **Stack** on Axis. The original voices have Filter and LFO pages. Choose **Full edit** for Listen, Before, Vary, Revert and Copy to. Use **Save as…** in the top browser to give the three-layer mix a new name. Recover the entire sound from Saved, or borrow just one voice from the layer browser’s Saved tab.

**Turn movement into tone.** On the Filter page, lower Cutoff and turn Sweep clockwise past the middle. The attack brightens and then settles. Try Ladder for a stronger low-pass slope or Notch to carve out a narrow band. On the LFO page choose a shape, a tempo division, a target and an amount. Try Triangle → Position on Vowel over one bar. **Note** restarts the wave on every strike. **Grid** shares its position across fingers and short arpeggio steps. The separate Motion LFO follows your hand or the shared beat.

**Listen before you edit.** Stop the loop and disarm recording, open **? → Filter & LFO**, then click **Listen**. Move Cutoff and Amount during the phrase. Switch to Grid to hear the filter open across four quick notes. In **Synths**, drag the four practice knobs during playback. In **Arpeggiator**, try the different note orders. These exercises leave your settings, recordings and MIDI output alone.

[![Filter and LFO lesson with the shared beat, two practice controls and Listen.](Images/grid-lesson.jpg)](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/grid-lesson.m4a)

[Compare the same phrase with Note first and Grid at 3.75 seconds.](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/grid-lesson.m4a) On the instrument, switch either way in Perform using **⌥1–3**, then **←** from the first control and **↑ ↓**. A new free Arp run starts its own beat. Duet Latch can supply the beat instead. Recording, playback and incoming MIDI clock take priority. Loop playback and WAV export restart the wave at each downbeat of the whole loop, even for dotted divisions. In free play, the wave continues through silence.

**Use both hands.** Turn on **Arp** with **⌥A**, hold **1** and play above it with the trackpad. The arrow beside Arp opens pattern, style, rate, octaves, gate, swing, spread and glide. Choose **Touch** for a single-finger harmony in your scale. Disable harmony to supply all the pitches yourself. **Hold** remembers the grip until you play another or switch it off. **Esc** releases it. The recorder keeps the individual notes. Playing the take does not run them through Arp a second time.

**Stay in Perform.** Press **⌥1–3** to jump straight to a layer and use **← →** to choose a control and **↓ ↑** to change it. Press **Tab** to leave the live controls. **Tab** also opens them from scratch. **−** and **=** change groups, including Arpeggio. **… → Haptic guides** adds optional tactile landmarks for roots or settled pitches. Try gently rolling an elongated fingertip with Enhanced input enabled to hear Area Blend change. See [trackpad notes](TrackpadResearch.md) for hardware constraints.

### Compare factory sounds

Run `python3 Tools/Performance/first-touch.py` from the checkout with FFmpeg installed. In `.build/FirstTouch.m4a`, skip between chapters to compare the same 17.5 seconds on each instrument. Leave the volume alone while listening.

| Within each chapter | Listen for |
| --- | --- |
| 0–5 seconds | A light touch grows through Body and Air. A little finger vibrato arrives as the pressure builds. |
| 5–10 seconds | Quick taps give way to three overlapping fingers. Listen for the attack of each note. |
| 10–15 seconds | The same hand plays over two chords. Compare the level before and after the other hand comes in. |
| 15–17.5 seconds | Listen to the sound die away. The last tenth of a second fades into the next chapter. |

The [study](../Tests/InstrumentTests/FirstTouchStudies.swift) feeds simulated contacts to the hand engine at 120 Hz and plays the Mac chord keys at 96 BPM. Each instrument gets a fresh synth, Gentle dynamics and the same master level. Individual 24-bit WAV files remain in `.build` with their full tails. Run `PAD_FIRST_TOUCH=bank swift test -c release --filter FirstTouchStudies` to check the dynamics without encoding a listening copy.

### Take the melody

Press **? → Songs** with the loop paused and recording disarmed. Choose **Backshore** and click **Listen**. Watch the mint melody climb over the orange chords. The purple notes mark the other players. Four lights count the beats, and the Mac keys light up under the melody. Switch to **Backing** and press **Listen** again. The dim notes and keys keep showing your part.

![The Songs screen showing Backshore on Silk, the four bars of notes, Mac keys and the full mix and backing controls.](Images/songs.jpg)

All six songs come with the app. **Listen** renders one pass locally, using your master volume, without changing your loop or sending MIDI. Try the slow bend in **Foam Lines**, a quick brush in **Skip Stone**, the answering phrases in **Second Tide**, an arpeggio in **Moon Pool** or the two registers in **Harbor Lights**. In the Second Tide backing, you get the first bar to yourself.

1. Press **⌘S** before opening the guide if you want a separate copy of your current work. Choose **Backing → Open copy…** and confirm to replace the setup and takes. You keep your volume and pressure calibration.
2. Press **Return**, then **P**. Play when each mint drop lands. If you follow MIDI clock, start playback from that device instead. In Backshore, try **K** on beat one, **L** halfway to beat two and the next key on beat two. Wait for the reply.
3. In Controls, press **⌘T** and unmute the lead to hear the original again. When a recording contains chords and melody on the same take, **Backing** keeps the chords playing and adds the muted melody on its own strip. Recorded partners stay in the mix. Live Duet starts off in Backing.
4. Choose **File → Swap with Previous Performance** before opening another performance or quitting to get your previous setup and takes back. You can swap again to return to your arrangement.

### Follow a part on the pad

[Play along with Backshore · 21 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/PadGuide.mp4). The first pass shows the melody. The second hands it to you. Both passes use the same four bars. The illustrated lesson uses the app’s timing, cues and synth. To regenerate it from the score, run `Tools/Performance/pad-guide.sh` with FFmpeg installed.

![Moon Pool with the guide on the upper half of the trackpad. The held F♯ is lit, and the next two notes descend to the left.](Images/pad-guide.jpg)

Choose **Backing** in Songs to get the guide automatically when you open the copy. For your own music, open the **⌘T** mixer and choose a touch take from the menu beside **Pad guide**. **Mute** it to leave space for yourself or keep it audible to play together. **⌥G** switches the lights off and on even in Perform. The guide lasts for this session.

- The drop travels for one beat. Touch that lane as it meets the line, then hold it while the line glows. A stronger glow means the original player leaned in. A bend stays on its starting lane.
- With octave split, follow the half where the drop appears. In Moon Pool, the tune starts in the upper half after the arpeggio begins.
- Pause with **P** to study a shape, then resume. A new tempo or MIDI seek moves the cues with the music. **Reduce Motion** replaces the falling drop with a stationary mark that brightens as the beat approaches.
- Only the notes you play enter the new take. Guide lights have no sound, MIDI or haptic output.

### Play Moon Pool

[Listen in stereo](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/MoonPool.m4a) and [download the editable performance](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/MoonPool.zip). Unzip the file, press **⌘O** in the 3.5 preview and open **MoonPool.instrupad**. **P** plays eight bars in D major at 96 BPM. The keys move left and right over a bar. A lower finger adds Undercurrent on bar two. Wind Harp carries the upper melody.

1. With the loop stopped, press **⌘Z** once to take out Wind Harp. Choose **Shared pulse → Wind Harp** before pressing **P**. This keeps the two backing takes on their original instruments.
2. Play the upper half of the split pad. Start with D, E and F♯ on the three leftmost lanes. Hold F♯ and rock gently. Leave a gap before you try A.
3. **⇧⌘Z** brings the melody back if you haven't recorded another take. To build the pattern yourself, try **Shared pulse → Moon Pool** with **Arp → Chords**, **Up / down**, eighth notes and two octaves. Hold each number for one bar. The progression is **6 4 1 5 · 6 4 2 5**.

The [score](../Tests/InstrumentTests/SharedPulseTests.swift) uses the arpeggiator and simulated touches, then reopens the performance to render the audio. Run `PAD_PULSE_DEMO=1 swift test -c release --filter SharedPulseTests` to regenerate both files in `.build`.

### Three ways to start a phrase

Play a short tap, hold the next note and press slowly through the first click. **Electric keys → Daybreak** starts with an upright hammer and adds electric tines and bow. **Bowed & breath → Sunbreak** lets you pluck a string over softer chord keys. **Drifting pads → Morning Glass** puts a celeste one octave up on the melody. All three use Rise, so you can control when the upper layers enter. For a subtle change, rest just past the first click before pressing any harder.

### Save and reopen a performance

**Pick up a chord before the downbeat.** While a loop plays, press **R** and start your next chord or fingertip note just before the loop comes around. The new take starts with the notes still sounding, including common tones you keep through a chord change. Duet and Arp enter on their next attacks.

1. Press **R** and play a phrase. When the pass ends, use **P** to pause and resume. Play or pause to try a different sound on the recording. Click the square to rewind before choosing an instrument for the next overdub.
2. Press **⌘Z** to remove one take, or **⇧⌘Z** to bring it back with its mix. Finish or disarm recording first. Redo lasts until the next recorded or added take, a replacement loop or quitting.
3. Press **⌘S** or click **Loop → Save Performance As…**. This creates an independent **.instrupad** file with the scale, tempo, original takes, mix, layer designs, pressure settings, arpeggiator and Duet. An empty performance saves just the setup. Use **⌘E** for stereo audio or **⇧⌘E** for [MIDI](#export-midi).
4. Use **⌘O** to open a file. Review the sound, key, tempo and take count before confirming. Playback stays stopped. Audio hardware, MIDI routes, haptic cues and Discover ratings remain yours. **File → Swap with Previous Performance** switches back until you open another file or quit.

InstruPad autosaves your working session separately. Changes never update a **.instrupad** file unless you save over it. Each file can hold up to 256 MB. Use **Restore recorded instruments** in the bars menu to undo sound changes across all loaded takes.

### Mix the takes

Click the take count beside **Loop**, choose **Loop → Mix recorded takes** or press **⌘T**. Each line holds one pass through the loop. The little notes show when that pass plays. Its fader controls the whole take, including recorded Duet parts. The A, B and C sliders in the main mixer control the layers of a sound.

<img src="Images/take-mixer.png" alt="Three takes with two soloed parts, Moon Pool pinned to the melody and the recorded drums muted" width="490">

- **Solo** one or more takes to listen together. **Mute** leaves room for a new part. **Clear solos** brings back the other unmuted takes.
- Choose a sound on a row to give that take its own layers. The pin keeps them in place while you change the main synth during playback. Unpin to follow future changes. A recorded Duet partner keeps its own instruments. The main envelope and effects still shape the whole mix.
- Choose **Restore recorded layers** in a row to return to its original voices. **Reset mix** returns levels to 100% and clears pins, solos and mutes while keeping the assigned sounds. **⌘S** saves all takes including muted ones. **⌘E** exports what the mix lets through.
- **In Perform**, press **⌘T** without lifting your playing hand. On **Select**, use **↑ ↓** to pick a take. Move with **← →** to Level, Mute, Solo, Pin or Use live layers. **↑** turns an option on and **↓** turns it off. On **Use live layers**, **↑** assigns and pins your current layers and **↓** restores the recorded voices. **Tab** leaves Live controls.

### Add Duet to a recording

Play a short melody and leave gaps. You can record the melody and number keys together or on separate passes. Finish recording and return to Controls. Live Duet can stay off.

1. Press **⌘T → Add Duet**. **All audible** follows your unmuted player parts, respecting solos. To borrow the rhythm of a muted take, choose its number under **Follow**. Earlier Duet parts never feed back into the next partner.
2. Press play. The upper row shows your notes. The lower row shows the proposed part. Try **Percussion → Sway**, then **Tines → Answer → Echo**. Adjust **Fill** and switch **Preview** off and on to compare. **Latch** keeps the pulse through long gaps. The main **Duet mix** controls the shared return.
3. Choose **Add take** to keep the new part with its own fader. If you already have solos, the partner joins them. Use the back arrow to leave without adding anything. The preview stays out of saves, MIDI and WAV exports.
4. Try another partner. Each one follows the same performance in your current key. The live Duet settings stay independent. **⌘Z** removes the last take and stops playback. **⇧⌘Z** restores it until you add or record another take.

<img src="Images/duet-take.png" alt="A mint melody above a proposed percussion part in Sway, with Preview enabled" width="490">

#### Play Backshore

[Watch the score with sound](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/Backshore.mp4) · [Listen in stereo](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/Backshore.m4a) · [Download the editable performance](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Backshore.zip)

Unzip the download, open **Backshore.instrupad** with **⌘O** and press **P**. The first take has Silk over **4 3 2 1** in A major at 90 BPM. The lesson plays two bars at a time, then all four bars together. To try your own arrangement, solo take 1 and open **Add Duet**. Try **Orbit → Answer → Mirror** with **Fill** near 70%.

| Time | Parts you hear | What to listen for |
| --- | --- | --- |
| 0:00 | Silk | Three melody notes over each sustained chord. |
| 0:05 | Silk and Percussion | Hear the low taps under a lighter shaker. |
| 0:11 | Silk and Ambient | The harmony swells gently behind the lead. |
| 0:16 | Silk and Tines | Echo answers the rhythm of each short phrase. |
| 0:21 | All four takes | Mute take 1 in the file to play your own lead. |

### Play Harbor Lights

[Listen to four mixes in 20 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/HarborLights.m4a) · [Download the editable performance](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/HarborLights.zip)

Unzip the file. Open **HarborLights.instrupad** with **⌘O** and press **P**. The loop runs for four bars at 96 BPM. Press **⌘T** to follow the three takes. The audio comparison changes every two bars.

| Time | Try this with the loop playing |
| --- | --- |
| 0:00 | Listen to the broken chords, low roots and Wind Harp melody together. |
| 0:05 | Solo take 3. Listen to the vibrato as the high notes swell. |
| 0:10 | Mute take 3. Close the mixer and try your own phrase on the upper half of the pad. |
| 0:15 | Unmute take 3. Choose **Shared pulse → Paper Lantern** on its row to change the lead while the bass and chords continue. |

### Get a take back

- **Just pressed Undo?** Press **⇧⌘Z** before recording another take.
- **Cleared the loop or opened the wrong song?** Choose **Loop → Open Safety Copy…** or use the File menu. Check the sound, key, BPM and take count. Opening the copy stops playback. **Swap with Previous Performance** lets you compare the two.
- **Want to keep both versions?** Use **⌘S** to save each under its own name. The safety copy holds one snapshot. The first take gets a copy straight away. Later, replacing a nonempty set of takes preserves the music you had before the change. Adjusting a knob alone leaves that copy in place.
- **Trouble saving?** If the working session is unreadable, InstruPad tries the safety copy on launch and tells you what happened. If saving fails as you quit, choose **Cancel** and use **⌘S** to save the performance elsewhere, or fix the problem and choose **Retry**.

## Play Silk

Choose **Silk**, turn **Duet** off and press **Return**. Try a short tap on the middle D in D major pentatonic. Brush two lanes right and let the F♯ ring. Each crossing in Guided mode plucks a new string. Stay in the lane and lean in or rock gently to bring a bow into the sound. Lighten your touch to hear the string ring out.

In **Silk**, layer A models a string with sixteen vibrating modes. The pluck point, two directions of vibration and a resonant body shape the attack. Pressure, motion and the gesture model change how the bow sustains the string. Layer B adds the attack of a recorded upright. Lower B to hear the string on its own. Layer C gives the Mac number keys a softer pad behind the piano.

To try the pressure harmonies before playing, click **1 Body** or **2 Air** in Controls. **2 Air** plays a single note, brings in a cello, adds a flute, then lets them go in reverse. The preview stays out of recordings and external MIDI. It is unavailable while a loop is armed or recording.

## Strum the trackpad

[Watch Foam Lines and Skip Stone · 19 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/Strum.mp4) · [Download both editable performances](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Strum.zip)

Press **? → Strum → Listen**. Select **Damped**, then **Open**. The same stroke plays on Silk with a different length of ring. Try **Solo**, then **1**, **4** or **5**. Mint strings belong to the chord. Select **Use Strum** to change just the pitch mode. If Arp is taking the pad, the guide offers **Arp → Chords** first.

<img src="Images/learn-strum.png" alt="Strum lesson showing the ringing D, F sharp and A strings over chord 1" width="680">

1. Choose **Silk**, **D** and **Major pentatonic**. Press **Return** for Perform. With Strum selected, brush one fingertip to the right through four or five notes. Sweep near the top to leave strings ringing behind you. Play near the bottom to damp them. Both rows of Octave split have a full range of damping.
2. Hold **1** and sweep again. The thin gold lines mark chord tones. Those strings ring longer. Passing notes sound lighter. Settle on one for a fraction of a second to bring it forward as a melody. Click the **Chords** fader label to silence the keyboard and keep that control under your left hand.
3. At the same pressure, sweep faster for a brighter attack. Reverse direction. Crossing a ringing string again damps it before the new pluck. Use **Release** to adjust the tails. At the deepest click, pull sideways to bend one note while the other strings keep their tuning.
4. Press **⌥S** to return to your previous pitch mode. Press again to bring Strum back. You can switch between Guided, Snap and Strum while holding a chord. The pitch menu in **Sound** works with any preset.

**Play along.** Unzip the two examples. Use **⌘O** and **P** to hear either one. *Foam Lines* uses Silk at 90 BPM. Hold one chord per bar, **1 5 4 6**. At seven seconds the player pulls A up toward B and returns. *Skip Stone* uses Moon Pool at 120 BPM. Try **5 3 2 1**, with two quick strokes and a rest.

The film animates the actual [simulated contacts and key presses](../Tests/InstrumentTests/StrumStudy.swift). Reopening the recordings reproduces the touch dynamics and string damping. A MIDI file carries separate note attacks and velocities. The receiving instrument supplies its own release. Use WAV to keep the exact overlapping string sound.

## Play two octaves in the same column

Switch on **Octave split** in Sound or press the backslash key `\`. The bottom half plays your usual notes. Each column in the top half plays the same note one octave higher. **Z** and **X** shift both rows together. The Mac letter keys stay with the lower row, and the number keys still choose chords.

Try playing the same column with two fingers, one near the bottom and one near the top. Keep the lower note still and slide the upper finger sideways to play a melody over it. For an octave leap with one finger, slide a little past the center line. The middle has a small buffer on both sides so a slight wobble won't flip the register.

Vertical motion still controls tone across the full pad. Hold **B** to sweep through both halves at a fixed pitch. A deep-click pull also holds the register during a bend. Recordings keep the pitch you played when you change the layout. The app remembers the split setting when you quit.

## Play with Duet

[**Watch Second Tide with sound · 20 seconds**](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/SecondTide.mp4) and [download the performance](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/SecondTide.zip). In the 3.5 preview, unzip it, press **⌘O**, choose **SecondTide.instrupad** and press **P**. The three takes are chords, Sunbreak on the trackpad and Orbit playing the answers. Listen for how the last two answers turn upward.

To swap places with Orbit, switch off live Duet with **8**, then press **⌘Z** once to remove the recorded answers. Press **P** to play again. Try a descending phrase on **L K J H** in the gaps. **⇧⌘Z** restores Orbit before you record another take. **File → Swap with Previous Performance** brings your previous setup back.

The [score and film generator](../Tests/InstrumentTests/DuetFilmTests.swift) uses simulated fingers and chord keys. It saves the three takes, then reopens the file to render the sound and animation. With Homebrew ffmpeg installed, run `PAD_DUET_FILM=1 swift test -c release --filter DuetFilmTests`. Use `PAD_DUET_FILM=audio` for just the editable performance and stereo WAV in `.build/DuetLesson.*`.

**Try it inside the guide.** Open **? → Duet**. Drag a mint key up or down to change the question, then click **Listen**. The illuminated keys follow the sound. Compare **Mirror** and **Echo**, or click **Orbit** and pick any of the twelve partners to hear one bar. The selected melodic voice also answers your phrase. Stop loop playback before auditioning. The examples stay out of your recording and MIDI output. Playing a note or leaving the lesson stops the preview.

**Latch** keeps the accompaniment going through gaps. Tap **the grave key** (above Tab on a US keyboard), play a note and lift. A running groove keeps its pulse. A new groove starts at the tempo dial. If a loop is playing, it sets the beat. Tap **1–7** to leave a chord sounding in the accompaniment until you choose another. Passing notes stay free to play over it. Follow and After lift resume when you turn Latch off. **8** turns off the partner. **Esc** silences everything.

[![In the Duet lesson, four rising mint keys are answered by four falling copper notes.](Images/duet-lesson.jpg)](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/duet-lesson.m4a)

[Listen to Mirror and Echo side by side](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/duet-lesson.m4a). Silk plays the same four notes twice. Orbit answers downward the first time and upward the second. Drag **K** below **J** to hear what happens when the middle of the phrase dips.

**Keep a groove you just found.** Turn **Follow** on. Play a few steady beats, then press the grave key to latch. The arpeggiator and **Sync** motion now share Duet’s exact beat. Echo and the layers’ tempo-synced LFOs follow its speed. On an empty loop, arm with **R** and start a take with a note or **P**. The first bar begins on that attack, using the nearest whole BPM. A latched chord carries into the recording even with both hands up. Existing recordings, redo history and incoming MIDI clock keep their own tempo. Turning the dial while latched overrides the learned speed.

Choose **Stillwater** for a soft upright piano. Press **8** or click **Duet** above the loop controls. Try D major pentatonic in Guided mode. Tap **H J K** on three evenly spaced beats. Hold **K** for two beats, then lift and leave a gap. Repeat the phrase, ending on **L**. On the trackpad, press **Return** and start near the middle. Move right to go higher or left to go lower.

Your lead plays as soon as you touch. Open the **Partner** or **Synths** selector or press **0** to change players while keeping the beat. Mint marks show your own notes. During fast runs the other part leaves room for you.

| Partner | What to listen for |
| --- | --- |
| **Drums** | Start with **Ripple**. The kick anchors the downbeat. Press deeper to bring out the snare and hat. Switch off **Kick** to play your own bass. |
| **Percussion** | Pick **Sway** and play in threes. A hand drum, wood taps and shaker trade accents. Coral dots show the three drum lanes. Both kits use internal percussion sounds and send no pitched MPE notes. |
| **Ambient** | Hold a note over **1 → 6 → 3 → 7**. The violet voices sustain common tones. Try **Sway** for a slow pulse or **Answer** for a swell in the silence after a phrase. |
| **Felt · Crystal · Wood · String** | Gold notes show the pitched part. Choose upright piano, celeste, marimba or plucked and bowed strings. Move up the glass to invite a higher, busier part. Each player brings its own bass. |
| **Tines · Chamber · Rotor** | Let a high note breathe over a slow downbeat with Fill above half. Duet can add a quieter third or sixth inside a chord when there’s space. It checks both your held notes and its own sounding voices. |
| **Orbit · Ember** | Listen for glassy wavetable bells or short syncopated pulses. Play a few eighth notes just behind the beat and listen for the reply to lean back. The downbeat stays fixed. |

**Compare how each partner plays.** Set **Ripple** and keep **Fill** near 60%. Latch a chord and press **0** to cycle through players. Chamber gives the bows more time between strokes, Rotor leans on beats two and four, and Ember favors the offbeats. Crystal reaches for higher notes when your melody leaves room. These preferences still respect the held chord. In the Duet lesson, change melodic partners and press **Listen** to compare the same **Mirror** or **Echo** phrase.

Try the same eight bars with all twelve partners using the [E minor study](../Sources/Instrument/EnsembleStudy.swift). After building the direct edition, run `dist/InstruPad.app/Contents/MacOS/InstruPad --render-band Drums.wav --voice Drums --style Ripple --chords`. Replace Drums and Ripple with any partner and style from the panel. Add `--solo` to hear just the partner.

Try **Felt** with **Ripple** in D major pentatonic. Hold **1** and play **H J K**, letting **K** ring. Repeat that melody while holding **5**, then **4**, then **1** again. Duet picks notes from the chord you hold and leaves out its own bass. If the lower notes are already occupied it can play a quieter chord tone above you. Release the number key while playing to return to automatic harmony. A recorded loop sets the beat but its chords don’t steer live Duet.

**9** changes the feel as you play. **Ripple** starts with a relaxed pulse. **Sway** leans into triplets. **Cascade** picks out sixteenths or raises the Ambient harmony. **Answer** waits for a long hold or a pause.

**Try a musical conversation.** Pick **Synths → Orbit**, select **Answer**, then change **Free** to **Mirror**. Leave **After lift** on, set **Fill** near 80% and use D major pentatonic. Hold **5** and play **H J K L** with an uneven rhythm. Lift the melody fingers while holding 5. The reply turns the rising line downward, borrows your timing and accents, and aims to land on your chord. Try turning the phrase around. The little copper circles to the right of the playhead show the proposed reply. Start another phrase to take the lead back.

**Echo** keeps the direction of your melody. Both modes fit the answer to the available register and a short gap, so a long phrase comes back compressed. Lower **Fill** to use just the ending or turn it above 90% to hear up to five notes. Keep **After lift** or **Latch** on to hear replies. **Free** improvises from your recent intervals and remains the default. In Perform use **Tab**, move to Duet with **=**, find **Reply** with **← →** and change it with **↓ ↑**. These options appear for pitched partners in Answer.

* **Fill** brings in more subdivisions as you turn it up. **−** and **=** adjust it while playing. In Discover those keys rate sounds.
* **Duet mix** sets the partner level for live playing, recorded takes and WAV export. Turn **Bass**, **Kick** or **Low** off to remove the low part. **After lift** leaves space for a short reply when you pause. Switch it off to stop on release.
* **Follow** listens to a short phrase before moving the tempo. Play four even taps to establish a new pulse. The bars by the BPM show how steady the estimate is. If it picks half or double your beat, move the tempo dial closer. Turn Follow off for fixed tempo. During playback or recording, Duet locks to the loop.
* Press **8** again to stop live accompaniment. Close the panel with **×** to keep Duet playing while editing Neural Expression. The small sliders beside Duet reopen its controls.

**R** captures your playing and Duet together. When the take comes around, a recorded part takes over from a hands-free Duet latch or Arp Hold. This keeps the same phrase from playing twice. Held fingers and keys stay live. Both switches remain available for your next entrance. The take keeps its accompaniment when you turn off Duet or switch lead sounds. **Esc** stops everything. **⌘E** exports the loop with both parts.

Duet holds each automatic harmony through the bar, checking every new note against the notes still ringing. It learns recurring intervals from up to 128 recent lead notes on this Mac. Live Duet listens only to your hands. [Add Duet](#add-duet-to-a-recording) runs a separate partner on a recorded performance. The live partner’s musical history stays in memory and resets on quit or a key map change. Settings persist with your session.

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

The dashed outline follows the exact playing area. Solid lines separate the lanes, and the horizontal line marks the register boundary in Octave split. Each octave control has − and + buttons. Click the number to return to zero.

**Return** switches between Perform and Controls. In Perform the trackpad belongs to the instrument. Press Return again for the pointer. Click a selector anywhere on its face to choose a sound or change the key, scale, rhythm or routing. Profile choices describe the character of each tone. The little bars beside each scale show the steps it contains.

In Controls, rest the pointer on a dial or fader to see its [value, purpose and position on the scale](Images/feedback.jpg). Drag to change it, hold Shift for fine changes and double-click to reset. In Perform, press **Tab** to swap the playing shortcuts for Live. Keep a finger down while you edit. **−** and **=** step through Motion LFO, Duet, Effects, Mixer, Sound and Pressure. **← →** select a setting and **↓ ↑** change its value. Live opens on Fade the first time and remembers your place. While Live is open these keys take priority over preset changes, volume, Fill and ratings. Press **Tab** again to restore them.

At the [first click](Images/body.jpg) the fingertip turns amber and sends a small ripple across the water. The [second click](Images/air.jpg) adds a larger violet wave. A lighter ripple follows the release. The color stays with the finger carrying the click layer. The physical click response follows the stages macOS reports, independent of the sensitivity curve. When Reduce Motion is on, the color stays local.

## The console

Press **Return** to perform. The glass is centered above the built-in trackpad in full screen. InstruPad reads the active sensor dimensions and converts millimeters to screen points with the full display size. If the window is too small, the ruler shows a fit percentage. Enlarge it or enter full screen to recover physical size. A window pushed too far to one side will indicate **Shifted**.

Click the **ruler** in the top strip to check the 50 mm reference against a physical ruler. If the display reports inaccurate dimensions, correct the display width first. Enter the active width and height of a different pad or adjust horizontal offset for a separate display. The dashed outline marks the calibrated playing area. The water continues past it. The corner radius starts at an estimated 4 mm because the sensor reports width and height only. Adjust **Corner radius** to match the glass without shifting the note lanes or the octave split. The settings persist on this Mac. **Reset to Auto** removes the overrides.

**Touch** enables enhanced input. Use the four large dials above the three layers to shape the neural response. The upper-left wheel follows the hand rhythm. Each layer has its own instrument, pan, input selector and octave. Set the three layer levels, Chords and Master with the faders at lower right. The water always uses the same coordinates when calibrating pressure or browsing sounds.

## Mixer and headroom

Hold **1**, press **6** before letting go, then release **6**. The newest held number chooses the chord. Release it to return to the previous voicing. Shared notes ring across the change. The sustain pedal keeps the last chord until a new chord replaces it. Sustained melody notes continue independently.

Use **⌥↓** and **⌥↑** to move the **Chords** fader in five-point steps. Click its label to silence or restore the number row in the internal mix. Muted keys still guide the harmony, including the pressure layers. Double-click the fader to return to 55%. The chord and Duet controls work before effects, so echoes and reverb can still fade out. They also control playback and export. A recorded partner keeps its original instrument when you switch to a new live partner.

Compare [Pacific Glass in 1.8](Audio/mix18.m4a) with [the same phrase in 1.7](Audio/mix17.m4a). The source WAVs were matched to −14.5 LUFS integrated before AAC encoding. Only the older file was attenuated after export, by 4.7 dB. Listen to the top of the chords and the sustained deep press near the middle. These are [simulated gestures](../Tests/InstrumentTests/CleanMixTests.swift) through the native audio engine.

The mixer leaves room for loud chords before Drive, delay and reverb. The compressor now reduces strong signals without an automatic output boost. A short stereo lookahead stage estimates peaks between samples at four times the output rate. This protects both channels together. The output can be quieter at the same master setting. For the cleanest sound set **FX → Drive** to zero. Raise it deliberately for saturation. Existing settings are preserved.

The engine also reduces the grain distortion and high-frequency noise in the voices, fades out repeated plucks faster on long slides and diffuses the reverb before the tail builds. The direct sound stays separate from the reverb. The WAV exporter compensates for the peak protection delay.

## Play the motion LFO

With Neural enabled and Discover closed, **V** cycles through three sources for trackpad notes. **Hand** follows each finger and uses Fade. **Hold** takes a rocking gesture and keeps its rhythm across fingers and lifts. Rock again to change it. The clock alone never starts a note. **Sync** follows a playing loop, then a latched Duet groove, then the tempo dial. At 1× there is one cycle per beat. Try Sync with Pulse at 2×, or Hold with Pan at ½×.

Select **Hand** and press **U** and **Return**. In Guided, Strum or Snap, hold a note, then rock in place for a couple of cycles. Start with small strokes and gradually make them wider. Each finger has its own oscillator. Your rhythm sets the speed, the width of the stroke sets the depth and the oscillator fades smoothly when you stop. The default keeps finger vibrato off, so rocking leaves the scale pitch steady.

Press **E** to cycle destinations while playing. **Flow** sweeps the harmonics and moves the stereo image a quarter cycle out of phase. **Tone** sweeps just the harmonics and filter. **Pan** moves the note between speakers. **Pulse** swells and softens the note. **Motion LFO** adjusts the destination, rate relative to your rhythm (½×, 1× or 2×), depth and fade. The default fade lasts 0.48 s.

In the [12-second motion and pull study](Audio/motion.m4a), the first note rocks faster from 1 to 4 seconds. Listen for the first click at 6.75 seconds, the deeper click at 7.25 seconds and the pull beginning at 8 seconds. [See the oscillator on the surface](Images/motion.jpg). The study and preview use simulated contacts.

## Two clicks, one continuous note

Choose **Silk** or press **U** for Undertow and **Return** to play. Start near the middle of a lane and keep one finger down.

1. Roll from your fingertip onto the pad of your finger. The shape around the note follows the estimated contact ellipse. With Neural on, the widening contact blends a second timbre into that note. Set the destination at the upper right of **Neural Expression** and dial in **Area Blend**.
2. Press to the first click for **Body**, a bowed cello part. The second click keeps Body and brings in **Air**, a flute with a short glass accent. Ease off one stage at a time. All 19 patches respond, even with Neural and Duet off. Set either knob in **Pressure** to zero to silence that part.
3. With Neural on and **Guided**, **Strum** or **Snap** selected, hold the second click until you see **PULL**. Keep pressing while pulling left or right beyond 2.5% of the pad width. Hold past that point for 48 ms to start the bend. You can then ease off while bent. Return to the center for unison. Releasing the click before pulling cancels the bend. Full range takes 20% of the pad width. **Pull** defaults to two semitones each way. Set it to zero to keep the layers without the bend.

On the middle D in D major pentatonic, listen for A below and F♯ above. Switch to natural minor for F instead. The two parts choose notes from your scale, leaving space around the other fingers. Hold **1–7** on the Mac keyboard to guide them with a chord. Changing chords can move either part while the lead stays put. A pull bends the lead against the held harmony. The new parts are internal to the synth. Your external MPE controller stream keeps the original finger count. Takes store the harmony for playback and export. Older takes retain their original [pressure resonances](Audio/touch.m4a).

The pad reports a shared click stage. For a chord, InstruPad assigns it to the finger showing the strongest recent push. The [training notes](../Tools/Neural/Practice.md) explain the hardware limits and the bend response.

## Discover

Use **Discover** at lower left or press **I** to switch the arrow keys to generated sounds. Press **V** for the same short comparison phrase on each sound, or play it yourself. **=** likes a sound and **−** dislikes it. Press the same key again to remove a vote. Click **Make** or press **⌥→** to build a new synth immediately. **←** and **→** revisit sounds in the current history. At the newest sound, **→** also makes a fresh one. Use the heart to keep a favorite. **I** returns the arrows to preset browsing.

Each rating, correction or undo immediately updates a local preference model using up to 256 rated sounds. No training button or waiting period is needed. The current patch stays put until you choose another. Make ranks 32 candidates using your preferences for instruments, layer pairings, pressure blends, timbre and effects. Click the learning line below Make for the vote counts and latest creation. Every fifth new suggestion draws from lead voices outside the last twelve. See [how to train Discover](../Tools/Neural/Practice.md) and [performance measurements](../Tools/Neural/MetalStudy/README.md).

## Gesture Lock

Press **Return** to enter Perform. On the first setup, choose **Set Up Gesture Lock…** and enable InstruPad in **System Settings → Privacy & Security → Accessibility**. Come back and press **Return** to play. You can also start setup with the **shield** in the top strip. If macOS still shows an older locally signed build in Accessibility, remove that entry and add the copy you plan to play.

The **checked shield** beside Controls means the system gesture filter is active. Try a horizontal three- or four-finger slide, a vertical sweep and a spread. The filter targets desktop switching, Mission Control, App Exposé, Show Desktop and trackpad scrolling. **Return** gives you the pointer back, **Esc** also stops the sound and **⌘Tab** still switches apps. Capture releases on focus loss, sleep and exit from full screen. InstruPad never changes your trackpad settings.

**Play Without Lock** leaves system swipes available. A warning shield also appears if macOS denies or disables the filter. The instrument still locks its own window and consumes app gestures including swipes, zoom, rotation and Quick Look. The optional filter uses a session event tap restricted to scrolling and [Dock gesture events](https://github.com/oomol-lab/dockswipe#how-it-works). These gesture codes are undocumented. macOS may still intercept edge gestures or other shortcuts. For a gesture that still interrupts a performance, check **System Settings → Trackpad → More Gestures**.

## Tune your touch

### Fit one slow press

[Watch Silk Pressure · 20 seconds](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Video/SilkPressure.mp4)

Listen for the lower part at **0:05** and **0:15**. The first pass uses Gentle. At **0:10** the same four bars start again with the fitted curve. Both passes use the same simulated finger positions, timing, pressure and master volume. The ribbons below the panel show each note’s calibrated level.

1. Press **⌥C** or choose **Fit touch** in the Trackpad lesson. If you have the pointer, press **Return** to enter Perform. Finish or disarm recording first.
2. Rest one finger lightly. Take a second or two to press up to your strongest comfortable playing pressure. Hold briefly, then lift. With **Shared input**, press through the first click so the Mac can report the change in pressure.
3. Play the same phrase twice. Press **←** for your original response and **→** for the fitted one. The solid line follows the curve you hear. The dots show each contact. Use **[** or **]** to fine-tune the proposed sensitivity, or **↓** to measure another press.
4. **⌥C** keeps the fitted curve, even if you last listened to Original. **C** cancels. You can also press **Return** and click the comparison buttons. Starting a recording cancels an unconfirmed fit.

![The pressure fit editor comparing two curves with a contact at 55 percent and a fitted level of 42 percent.](Images/pressure-fit.png)

The fit uses your resting pressure, the sustained peak and the way you build pressure between them. It leaves a little room at the top when the sensor allows it. A quick tap or an extra finger can trigger a retry. Lift all fingers and try again. If pressure stays fixed, use the manual controls below. The trace stays in memory during fitting. Only the accepted curve goes into your settings. A recorded note keeps the level you played.

### Adjust by hand

Press **C** or click **Calibrate** under Pressure. **Gentle** opens slowly on enhanced input. The Store build starts with **Balanced** for more presence at medium pressure. Choose **Linear** to hear the full sensor range directly. Your saved calibration applies across sounds.

1. In **Perform**, rest one finger as lightly as you would at the start of a phrase and tap **Q**. The pressure graph opens automatically.
2. Press as firmly as you would like to play and tap **W**. That pressure now reaches full level. Ease off without lifting.
3. Use **[** for a gentler response or **]** for a louder one. Press **0** with the panel open to restore Gentle. **C** closes the graph.

The curve opens above the layers, leaving every lane playable. Both graphs map each fingertip’s raw pressure through the selected curve. The synth smooths vibrato and aftertouch independently. The numbers follow the strongest contact. In Controls, drag along the plot to preview any input. In Controls, raise **Light touch** to extend the quiet part of the curve, lower **Full pressure** to make the loudest notes easier to reach or lower **Sensitivity** for finer control at very light pressure.

Use enhanced trackpad input for the most detail. In AppKit mode the initial contact is fixed at 30% until the first click, then a shared Force Touch signal is assigned to one contact. Motion, tremolo and bloom retain their own signals. Pressure dynamics work with Neural on or off. The typing keyboard, mouse, earlier recordings and bundled studies keep their original dynamics. Each new recorded note saves the curve output so later calibration changes leave the take intact.

## Pressure, vibrato and tremolo

Start with **U** and **Return**. Rest a finger lightly on a note, lean into it, then ease off. The attack responds right away. Holding a firm press for about 1.3 seconds adds resonance, sustain and a wider stereo image. In Undertow, the fourth and sixth harmonics grow more prominent during the second half of the press. The Bloom meter follows the buildup.

To add finger vibrato in **Guided**, **Strum** or **Snap**, raise **Finger Vib** under Motion LFO. Try 12 cents for a light shimmer. Rock one fingertip side to side or up and down. The first two turns establish the center and rate. Each finger bends its own note with the actual direction and width of the stroke. An automatic vibrato fades back while you play your own. Small changes in contact area are smoothed to keep the note ringing. Hold still to return to the scale note. For a continuous slide, hold **Shift** or select **Glide**.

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

**T** cycles Tide, Breath, Bow, Glass and Reed. Try switching while a note sustains. **N** toggles neural sound on live contacts without retriggering them. Undertow uses the eight predicted harmonic amplitudes with extra resonance from pressure and motion. Silk uses the predictions to sustain its modeled string. The other 17 voices use them to reshape their existing timbres. The pitch guide still selects notes. Ordinary keyboard presses use their own voice envelopes. Recorded touches preserve the neural predictions, including depth and bypass, through playback and export.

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
| ⌥C | Fit a single slow press. Compare with ← / →, retry with ↓, keep with ⌥C or cancel with C. |
| Q / W | In Perform, set light and full pressure using one finger. In Controls, open the curve and show instructions. |
| [ / ] | Reduce or increase pressure sensitivity by five percentage points. |
| U / T / N | Load Undertow, cycle neural profile or toggle neural sound on live touches. |
| O | Cycle Stack, Rise and Morph during performance or playback. |
| Y | Toggle pressure repeats. Choose Firm, Normal or Light under Pressure. The default is Off. |
| , (comma) | Toggle Tremolo and keep its depth setting. |
| . (period) | Bypass or restore Echo and keep the delay settings. |
| Tab | In Perform, toggle Live. Use − and = to change group, ← and → to select, ↓ and ↑ to edit. |
| V | Outside Discover, cycle Hand, Hold and Sync. |
| Grave key | Latch or release Duet. |
| ⌥→ | Make a fresh Discover instrument. |
| E | Cycle motion LFO destinations through Flow, Tone, Pan and Pulse. |
| I | Open or close Discover. While open, use the left and right arrows to compare suggestions. |
| V / = / − | In Discover, play the comparison phrase, like or dislike. Repeat to stop or undo. |
| A S D F G H J K L ; ’ | The 11 displayed notes, using physical US home-row positions. |
| 1 through 7 | In-scale chords. Each new voicing considers the preceding chord. |
| ⌥A | Switch Arp on or off. |
| ⌥S | Toggle [Strum](#strum-the-trackpad) and the previous pitch mode. |
| ⌥1 / ⌥2 / ⌥3 | Open the synth controls for A, B or C. |
| 8 / 9 / 0 | Toggle Duet, cycle styles or change partner. With the pressure editor open, 0 resets the curve. |
| ⌥↓ / ⌥↑ | Lower or raise the Chords fader. |
| − / = | Reduce or increase Fill in Duet when Discover is closed. |
| Hold B | Hold pitch and suppress pressure repeats. Rock for tremolo. New fingers still land on their own notes. |
| Shift | Temporarily allow continuous bends. On the typing keyboard it gives a brighter, stronger attack. |
| Space | Sustain until released. |
| Z / X | Octave down or up, leaving the recorded register intact. |
| Backslash | Toggle Octave split. The top half plays one octave above the bottom. |
| ← / → | Previous or next sound. |
| ↑ / ↓ | Master volume. |
| R | Arm the first pass. On a playing loop, queue an overdub on the next downbeat. Press again to end a take early or cancel arming. |
| P | Play, pause or resume. Click Stop to rewind. P stops when recording, armed during playback or following MIDI clock. With an empty local loop, P loads the Undertow study when selected or the La Jolla demo for other sounds. |
| M | Toggle the metronome during playback and recording. |
| ⌘Z / ⇧⌘Z | Undo or redo a take with its mix. Recording another take, clearing the loop or loading a different performance discards redo history. |
| ⌥G | Show or hide the pad guide for a recorded touch part. |
| ⌘T | Mix takes. In Perform, adjust a take without giving up the pad. |
| ⌘S / ⌘O | Save or reopen an editable performance. |
| ⌘E | Export the loop as a 48 kHz, 24-bit stereo WAV. |
| ⇧⌘E | Export MIDI tracks or a single MPE performance. |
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
- Click a layer name to choose Silk, Undertow, one of 12 other synth voices, or five [sampled instruments](../Assets/Samples/Credits.md). Click the light to mute. Tenor sax and solo violin blend two recorded dynamics as you press. They use sustained samples, so extreme pitches, repeated attacks and long bends will sound different from a live player. Upright plays a recorded piano decay and adds the upper partials of a firmer hammer strike as you press.
- The mixer faders adjust each layer’s gain. The three layer strips set pan, octave and input. Melody follows the surface and letter keys. Keyboard only includes chords. Chords only follows the number row. For a split setup, try **Blue Hour** or **Rosin & Air**.
- **Sound** adjusts tone, vibrato and envelope times. **Effects** adjusts stereo delay, feedback, reverb, drive and compression. Echo sets the amount and Delay sets the beat division. Drag a knob up or right, hold Shift for fine changes, or double-click to reset. Press C to adjust the pressure response curve.
- Press **,** for Tremolo or **.** for Echo. You can also click the shortcut beside either knob. **OFF** means the effect is bypassed. Tap again to hear your settings, even during playback.
- During playback or pause, **←** and **→** or the preset menu switch the sound of held and upcoming notes. Choose an individual layer to change just that part. Timing, pressure, bends and the original takes are preserved. The new mix carries through to the next pass, relaunch and WAV export. Use **Restore recorded instruments** in the bars menu to return to the original sounds. Choose a different sound while stopped to play over the loop or record another part without changing earlier takes.
- The loop-length menu chooses 1, 2, 4, 8 or 16 bars of 4/4 before recording. The current session and loop are restored on relaunch. The app keeps a working session and one [safety copy](#get-a-take-back) on this Mac. Use **⌘S** before clearing a performance you want to keep. Effects are global and also shape existing takes.

## Export MIDI

Press **⇧⌘E** or choose **Loop → Export MIDI…** in the 3.5 preview. The save panel shows a score of the current mix. Click the colored part names to choose what goes into the file. For example, you can keep just the melody even when you recorded chords and Duet on the same pass. Use **⌘T** first to solo a specific take.

<img src="Images/midi-tracks.png" alt="Five editable tracks in Backshore with melody, chords, Duet and drums selected" width="410">

**Tracks** writes one track per take and part. The file keeps the tempo, time signature, rests and loop length at 960 ticks per quarter note. Guided steps become editable notes. Smooth glides keep settled destinations. An arpeggio exports the notes it lands on. Drums use channel 10 with the [General MIDI percussion map](https://musescore.org/sites/musescore.org/files/2024-10/General%20MIDI%20Standard%20Percussion%20Set%20Key%20Map.pdf). The shaker uses maracas, key 70.

Assign each part a sound in your music app. In Ableton Live, import the **Tracks** file for separate parts. [Ableton’s guide to Standard MIDI Files](https://help.ableton.com/hc/en-us/articles/209068169-Understanding-MIDI-files) explains how Live handles format 1.

<img src="Images/midi-lead.png" alt="MPE with only the melody included and Neural timbre going to CC74" width="410">

**MPE** writes the pitched parts to one expressive track. Each held note gets its own channel, pressure, pitch bend and CC74. A Guided slide stays continuous. Snap, Strum and pressure repeats start new notes. Choose the CC74 source for this file without changing your live settings. Drums are available in Tracks. If only drums are selected, include a pitched part to enable MPE.

Use an importer that preserves per-channel expression. Set the receiving synth to the lower MPE zone with a **±48 semitone** bend range on channels **2–16**. The file includes that setup, but some receivers need it set manually. The same 15-note limit applies as in live playing. Duet yields to your own notes under heavy overlap.

Both formats use the current key, take solos, mutes and levels. The Chords and Duet faders scale their respective velocities. The master volume stays out of MIDI. You get one gesture per played voice across the synth layers. Keep the **.instrupad** file for the original setup, or export **WAV** for the exact sounds and effects.

### Try the MIDI files

[Listen to the two arrangements](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Audio/Backshore-MIDI.m4a) · [Download all three .mid files](https://raw.githubusercontent.com/NeoVand/InstruPad/main/Docs/Examples/Backshore-MIDI.zip)

The first four bars are [Backshore](#play-backshore). At **0:11** you hear the same music with a plucked string and a flute reply. The [readback test](../Tests/InstrumentTests/MIDIRoundTripTests.swift) uses Apple’s MusicSequence to read the exported notes, then plays them through a different set of InstruPad sounds. The app currently exports MIDI files. Use **⌘O** for **.instrupad** performances.

| File | What to try |
| --- | --- |
| Backshore-Tracks.mid | Five tracks at 90 BPM. Assign a kit to Drums and different sounds to each Duet track. |
| Backshore-MPE.mid | All 49 pitched notes with individual expression. Layer the drum track from the Tracks file underneath. |
| Backshore-Lead-MPE.mid | The 12 touch notes alone. Map CC74 to brightness on a responsive lead sound. |

## MIDI and touch hardware

In **… → MIDI clock**, select one direction for this session. Choose **Send clock to** for a device or the virtual InstruPad Clock output. Start Play or Record. With Send active the empty transport can clock another instrument, even with no takes. Choose **Follow clock from** to sync the loop to a device or virtual input. Arm with **R** before starting the external transport. Start, Continue, Song Position and Stop steer playback. Losing clock for half a second stops the transport. Duet and Arp wait for Start or Continue too. You can still play direct notes. Seeking resets the generated parts to the new beat. Use **Refresh MIDI ports** after plugging in a device.

Clock is independent of the MPE notes below. Avoid routing a DAW’s output back to its own input. The new sync controls do not map external controller knobs.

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

To package a new version without replacing the running bundle, use `./build.sh --side-by-side`. It creates `dist/<version>/InstruPad.app` and refuses to overwrite an existing versioned build. To keep another build of the same version, add a label. For example, `./build.sh --side-by-side studio` creates `dist/<version>-studio/InstruPad.app`. Both copies use the same session files. Quit one before opening the other.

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
dist/InstruPad.app/Contents/MacOS/InstruPad --render-depth dist/Silk.wav
dist/InstruPad.app/Contents/MacOS/InstruPad --render-depth dist/Clicks.wav --steps
dist/InstruPad.app/Contents/MacOS/InstruPad --measure
```

The [Silk study](../Sources/Instrument/DepthStudy.swift) uses only simulated touches with Duet off. With `--steps`, one D4 stays at a fixed contact load after the attack. Each stage lasts 1.4 seconds. Add `--undertow` or `--piano` to hear the same gestures on those instruments.

The Swift package has no remote dependencies. The app bundles the Metal source and all prepared recordings. The C++ stereo DSP runs inside an AVAudioSourceNode. [Sample preparation](../Tools/Samples/README.md) is optional. Tests cover contact decoding, harmony, layered playback, loop adaptation, Core MIDI and WAV export. The MIDI test can skip if Core MIDI is unavailable.

## Measuring interface latency

Run `PAD_BENCH=1 swift test -c release --filter ConsolePerformanceTests.testResponsiveness` to show a temporary 1440 × 900 window. The silent test simulates five moving contacts, continuous changes to Timbre, and idle time. It reports the gap between main run-loop callbacks requested at 120 Hz and the rate of water draw calls. These measurements describe responsiveness under load. They exclude physical touch acquisition, sound onset, and the display’s presentation delay. Use `--measure` separately to check the audio engine.
