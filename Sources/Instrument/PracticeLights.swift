import SwiftUI

/// A one-beat fall measured directly from the transport. A tempo change,
/// pause or seek never leaves a second animation running on its own clock.
struct PracticeLights: View {
    let cues: [PracticeCue]
    let split: Bool
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        Canvas { context, size in
            guard count > 0, size.width > 0, size.height > 0 else { return }
            let width = size.width / CGFloat(count)
            let height = size.height / (split ? 2 : 1)
            let compact = size.width < 560
            let inset = min(size.height * 0.054, compact ? 15.0 : 22.0)
            let keySize = min(15, max(9, size.width * 0.0189))
            let keys = inset + keySize * 2.08 + (split ? (compact ? 33 : 40) : 14)
            let mint = Color(hex: 0x77ffe0)

            // The active pressure mark stays on top when a second
            // stroke is already on its way to the same string.
            for cue in cues.reversed() where (0..<count).contains(cue.lane) {
                let x = width * (CGFloat(cue.lane) + 0.5)
                let lower = split && !cue.upper
                let top = lower ? height : 0
                // Leave room for both the note names and their cents readouts.
                let from = top + min(height * 0.35, lower ? 17 : inset + keySize + 26)
                let to = top + height - min(height * 0.46, split && cue.upper ? 19 : keys)
                let until = unit(cue.until)
                let active = until == 0
                let pressure = unit(cue.pressure)
                let strength = active ? 0.23 + 0.13 * pressure : 0.14 - 0.10 * until

                // Feather the wash inside this register and keep the underlying
                // caustics visible. A dark falloff behind the mark separates
                // it from the occasional bright crest or sounding chord.
                func wash(_ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ color: Color) {
                    var light = context
                    light.translateBy(x: x, y: y)
                    light.scaleBy(x: rx, y: ry)
                    let field = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
                    light.fill(field, with: .radialGradient(
                        Gradient(colors: [color, color.opacity(0.66), color.opacity(0)]),
                        center: .zero, startRadius: 0, endRadius: 1))
                }
                wash(top + height / 2, width / 2, height / 2, mint.opacity(strength))
                let span = min(43, width * (active ? 0.62 : 0.45))
                let thickness = active ? 3.1 + 1.6 * pressure : 1.8
                wash(to, span, 11, Color.ink.opacity(0.81))
                if active { wash(to, span * 0.91, 12, mint.opacity(0.54)) }
                let mark = Path(roundedRect: CGRect(x: x - span / 2, y: to - thickness / 2,
                                                   width: span, height: thickness), cornerRadius: thickness / 2)
                context.fill(mark, with: .color(mint.opacity(active ? 1 : 0.85 - 0.48 * until)))

                // Reduced Motion uses the stationary mark's brightness alone.
                guard !active, !reduced else { continue }
                let y = to - (to - from) * until
                let r = min(4.7, width * 0.066)
                let tail = min(21, y - top - 1)
                wash(y, r * 3.5, r * 3.5, Color.ink.opacity(0.82))
                var drop = Path()
                drop.move(to: CGPoint(x: x, y: y - tail))
                drop.addLine(to: CGPoint(x: x + r, y: y))
                drop.addLine(to: CGPoint(x: x - r, y: y))
                drop.closeSubpath()
                context.fill(drop, with: .linearGradient(Gradient(colors: [mint.opacity(0), mint]),
                    startPoint: CGPoint(x: x, y: y - tail), endPoint: CGPoint(x: x, y: y)))
                context.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: 2*r, height: 2*r)),
                             with: .color(mint))
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
