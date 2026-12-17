# InstruPad 2.4 · A keyboard you can play from the reference

[Concept study](Keys.png) · [The keyboard map in the app](../Docs/Images/keys.jpg) · [Hover readout](../Docs/Images/feedback.jpg)

The concept paired a readout above the water with local markings on the knobs. The keyboard diagram in the study suggested a way to learn a scale by ear. In the app the number row plays chord voicings and the home row plays individual notes. Both follow the selected key, octave and scale. The illuminated letters track what you play. The chart below them groups the physical shortcuts by purpose. The app uses the actual Mac bindings. The labels in the generated sketch were for visual exploration.

The keyboard map shares the space occupied by Neural Expression and Layers. The playing surface stays centered with exactly the same dimensions. A narrow line above it shows shortcuts for chords, sustain, hold, bends and silence. Moving past a dial leaves the line undisturbed. After 190 ms of hover, the setting and a short explanation replace that line. Dragging reads immediately. The ruler shows the control position, including center for pan. In Perform the shortcuts stay visible.

At 990, 1440 and 1710 points wide, the first render exposed wrapping in the header and truncation beside the output fader. The second pass reserved space for these labels. The scale test also exposed a false bend when a low chord voice fell just outside the visible octave. The final pass keeps the chord highlight without reporting a fictitious pitch change.

The LFO shell responds to the eight partials after smoothing their visible radii. The reflected light follows the two oscillator signals. This lets motion pass from one finger to another without a jump across the angle boundary. The audio uses a separate envelope on modulation depth. Ordinary note attacks still start immediately.

## Render check

In the opt-in 1440 × 900 silent console test on this Mac, the initial keycaps with blurred highlights measured 30.6 and 30.4 water draws per second during the five-contact pass. After shading the bevel with one gradient, the same pass measured 59.6 draws per second. The dial test measured 53.1. The previous app was also open. These are observations of the render loop under this workload. They exclude audio latency and the display’s presentation timing.

## Concept prompt

Built-in image generation used the previous Feedback screenshot as the reference. The app draws the controls natively.

> Develop an internal product design study for an existing high-end dark macOS MPE synth UI. The attached screenshot shows the current build of InstruPad. Create a wide diptych, two stacked detailed UI explorations showing the central ocean and its adjacent controls at close range, no device frame, no titles or captions. A musician must discover Mac keyboard shortcuts while playing and read a parameter while adjusting it without blocking or muddying the ocean. Preserve the photo-real machined graphite and deep luminous bioluminescent cyan palette, clever 3D detail and quiet typographic precision. In the first study, a sleek narrow integral instrument display strip meets the upper edge of the watery surface. Beautiful horizontal graduated instrument ruler, Feedback 72% and concise meaningful hint text, subtly illuminated amber ticks, engraved Mac keyboard shortcut letters paired with nearby control names on the metal itself. Second study, show the compact Mac typing key layout engraved in graphite below the ocean surface, press lights for keys and chord numbers, and tiny beside-control keyboard hints, and explore a restrained alternate to hover indicators local to each dial. Both compact, striking and legible, world-class professional studio gear. No floating OS panels or explanatory overlays covering the ocean.
