# InstruPad 2.6 · Neural Expression

![The four live instrument faces responding to simulated finger pressure, movement, spread and area](../Docs/Images/expression.gif)

The [design study](Expression.png) explored three treatments of the same four dials. The middle row suggested how to put small moving forms beneath smoked glass while keeping the pointer and the setting readable. In the app, SwiftUI [draws the inlays](../Sources/Instrument/ExpressionFace.swift) from [gesture data](../Sources/Instrument/ExpressionDisplay.swift) on the existing display clock.

The setting stays on the rim. Each glass face follows the strongest relevant finger. The curve inside Depth rises with calibrated touch level, scaled by neural mix. Motion follows stroke speed. The two lights in Hand Link separate with the spread of a linked hand. Area Blend grows with the measured mix of the second profile. Keyboard chords and ripple previews leave all four at rest. With Reduce Motion, the shape stays fixed and the intensity changes.

To reproduce the seven-second silent preview from the native controls with simulated input, run the following command from the repository root. Frames are written to `.build/expression-film`.

```sh
PAD_DIAL_FILM=1 swift test -c release --filter ExpressionDisplayTests.testRenderExpressionSequence
```

## Concept prompt

The built-in image generation tool used the 2.5 console as the reference. Only the design study is generated. The simulated performance above comes from the app.

> Use case: ui-mockup. Product design study for the InstruPad native Mac musical synthesizer, a close-up of only the FOUR Neural Expression physical dials in the top center of reference image 1. Produce a sheet of three alternative treatments stacked vertically on the same dark graphite plate, each row with four equal size knobs, straight on. No surrounding UI. Maintain the luminous outside segmented teal value arcs, small amber pointer on metal shoulder, black machined cap, soft teal glass wave behind, understated sense of depth and exquisite craftsmanship. Inside each dial is a tiny organic visual instrument glowing beneath smoked glass, like a precision indicator of the live gesture, legible at small size. Depth: rising translucent blue water layers. Motion: seafoam curved streamlines that flex and stream sideways as speed increases. Hand link: two separated beads of light connected by strands of warm gold as fingers spread. Area blend: a soft organic widening fingerprint of violet and ice blue. First row small subtle light carvings in brushed metal. Second row deep luminous aqua optical lenses, third row filament sculptures with caustics. Tactile, functional and refined. Four tiny uppercase labels below each row of dials "DEPTH", "MOTION", "HAND LINK", "AREA BLEND". No numerals or other text.
