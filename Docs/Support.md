# InstruPad support

[Ask a question or report a problem](https://github.com/NeoVand/InstruPad/issues) · [Player’s guide](Guide.md) · [Privacy policy](Privacy.md)

InstruPad runs on a Metal-capable Mac with macOS 14 or later. You can play with your Mac’s typing keyboard, an Apple trackpad, or both. A Force Touch trackpad adds two stages of pressure control.

## Play your first phrase

1. Press **U** for Undertow. Play **A S D F** for single notes or hold **1** for a chord. Press **/** to see the keyboard map.
2. Press **Return** to enter full-screen Perform mode. Touch a note, slide sideways to change pitch and move upward for a brighter tone.
3. Choose **Guided** and gently rock a finger from side to side for vibrato. To bend a sustained note with Neural enabled, hold the second click and pull sideways.
4. Press **Return** again to adjust the controls. **Esc** stops the sound. Press **?** for the playing guide in your edition.

## Troubleshooting

| What’s happening | What to try |
| --- | --- |
| I can play keys but the trackpad moves the pointer. | Bring InstruPad to the front, move the pointer inside its window and press **Return**. When you’re performing, the top button reads **Controls**. |
| A swipe switches desktops. | The universal and Store builds leave macOS gestures active. Review **System Settings → Trackpad → More Gestures**. The enhanced build also offers optional [Gesture Lock](Guide.md#gesture-lock). |
| My first touch is too quiet or too loud. | Open **Pressure** with **C**. Try **Linear** for louder notes without clicking, **Balanced** for a softer start or **Gentle** for more room at low levels. |
| I can’t hear a second click layer. | On a Force Touch trackpad, check **Force Click and haptic feedback** in Trackpad settings. Hold one finger down, press past the first click and gradually add pressure. Watch **1 Body** and **2 Air**. |
| The sound crackles or feels late. | Open the **frames** display. Increase the buffer if you hear crackling. For less delay, try a smaller buffer and wired headphones. |
| My music app doesn’t receive the notes. | Turn **MPE** on and select **InstruPad MPE** as an input in the receiving app. Use the lower zone with a 48-semitone bend range. Live notes go to MIDI. Loop playback stays in InstruPad. |

## Which touch controls are available?

**Universal download and Mac App Store build.** Each finger controls its own position and movement. The trackpad reports one shared Force Touch signal. Place your melody finger first, then add harmony. Press through the first click to shape the melody. The app leaves the pointer visible.

**Enhanced build (original Apple silicon ZIP or Swift package).** The **Touch** switch enables estimates of individual finger pressure and contact area on supported hardware. This edition also includes Area blend, pressure repeats and Gesture Lock. The [full guide](Guide.md) describes these controls.

## Record and save

Start with an empty loop. Press **R**, play a phrase, then press **R** again to finish the take. Press **P** to play or stop. On an empty loop, **P** loads a demo. Use **⌘Z** to undo the last take.

InstruPad remembers one working loop per edition. Use **⌘E** to save a stereo WAV before clearing a loop or changing editions. To clear all takes, open the **bars** menu next to the tempo and choose **Clear loop…**.

## Contact support

[Search existing issues](https://github.com/NeoVand/InstruPad/issues) or [open a new issue](https://github.com/NeoVand/InstruPad/issues/new). Include the InstruPad version and edition, macOS version, Mac model, trackpad type and the steps that reproduce the problem. For audio problems, include the output device and buffer size.

**Reports are public.** Keep personal information, account details, private recordings and unedited logs out of your post.
