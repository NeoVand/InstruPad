# InstruPad privacy policy

Universal download and Mac App Store edition · Updated December 19, 2026

InstruPad processes your playing and sound preferences on your Mac. We collect no personal data through the app. InstruPad has no ads, analytics or tracking. It does not record your microphone or send your performances to us.

## What stays on your Mac

InstruPad reads trackpad movements, shared Force Touch pressure and playing keys to make sound. Recording a loop saves musical events so you can change the instruments during playback. The app also saves your settings, favorite sounds and Discover ratings. Discover uses those ratings on your Mac to suggest sounds.

This information stays in the app’s local storage until you replace or delete it. We have no server copy.

During **Fit touch** in the 3.5 preview, InstruPad holds the pressure trace in memory while you compare responses. Keeping a fit saves the three curve settings. The trace is discarded when fitting ends. As with other live playing, enabled MPE output can carry the notes and their expression to another MIDI app.

The 3.5 preview keeps the working session and one local safety copy of your takes and mix. If a file becomes unreadable, InstruPad can keep its original bytes separately for recovery. These copies can contain the same recorded gestures as the working session.

## What you can share

- **Editable performances in the 3.5 preview.** When you save an .instrupad file, it includes all takes, even muted ones, plus the instrument setup, mix and recorded gesture data, including notes, motion, pressure and contact shape when available. It omits your Discover ratings and device choices. Share a WAV instead if you only want to share the sound.
- **MIDI files in the 3.5 preview.** You choose the parts and destination. Files include notes, timing, tempo and velocities. MPE files also include pitch bends, pressure and timbre. The files omit raw finger positions and contact shapes.
- **MIDI clock in the preview.** When enabled, timing and transport messages travel on the MIDI route you select. Choose Off to stop syncing.
- **WAV export.** You choose where to save each audio file. If you choose a synced folder, your storage provider may copy the file to other devices or services.
- **MPE output.** When you turn on MPE, other MIDI apps can receive live notes and expression data from **InstruPad MPE**. Turn off MPE to stop sending those events.

The MIDI apps and storage providers you choose control how they handle the data they receive.

## Manage or delete your data

- Open the **bars** menu next to the tempo and select **Clear loop…** to remove the current takes. Export any music you want to keep first. In the 3.5 preview, clearing the working loop leaves its safety copy available.
- To remove the preview’s local recording copies, clear the loop and quit. In the app’s Application Support folder, remove **current.previous.loop** and any recovery files starting with **Unreadable-**. The direct app uses **~/Library/Application Support/InstruPad**. The Store edition uses **Library/Application Support/InstruPad-Store** inside its sandbox container.
- Click the filled heart on a saved sound to remove it from favorites. Click a selected thumbs-up or thumbs-down again to remove that Discover rating.
- To remove all local Store edition data, quit InstruPad and remove its sandbox container from **Library → Containers** in your home folder. This also removes settings, favorites, ratings and the working loop.
- Delete saved performances and exported WAV and MIDI files separately in Finder. Clearing a loop does not delete its exports.

## Questions

The policy is also available from **InstruPad → Privacy Policy** in the app. For questions, visit [InstruPad support](Support.md). The [GitHub issue tracker](https://github.com/NeoVand/InstruPad/issues) is public. Please leave out personal information and private recordings.
