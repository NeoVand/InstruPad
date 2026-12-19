import SwiftUI

/// A ribbon of light through the four expression dials. The envelope follows
/// the performance. Individual contacts illuminate the filaments near them.
struct NeuralCurrent: View {
    let enabled: Bool
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let points = lights?.points ?? []
        let energy = lights?[.expression] ?? 0
        let swell = reduceMotion ? 0 : energy
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let mid = h / 2
            let opal = Gradient(stops: [
                .init(color: .moss, location: 0.04),
                .init(color: .skyBlue, location: 0.36),
                .init(color: Color(hex: 0xffdcad), location: 0.56),
                .init(color: .apricot, location: 0.67),
                .init(color: .iris, location: 0.92),
            ])
            let ink = GraphicsContext.Shading.linearGradient(
                opal, startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
            // Two folds sharing the same tapered ends. Each crest has a
            // horizontal tangent, so resizing leaves no corners in the silk.
            for fold in 0...1 {
                for i in 0...22 {
                    let t = Double(i) / 22
                    let bend = sin(.pi * t)
                    let rise = (1 - t) * (0.42 + 0.06 * swell)
                    var path = Path()
                    var last = CGPoint(x: 0, y: mid)
                    path.move(to: last)
                    func crest(_ x: Double, _ y: Double) {
                        let next = CGPoint(x: x * w, y: mid + y * h)
                        let shoulder = 0.43 * (next.x - last.x)
                        path.addCurve(
                            to: next,
                            control1: CGPoint(x: last.x + shoulder, y: last.y),
                            control2: CGPoint(x: next.x - shoulder, y: next.y))
                        last = next
                    }
                    if fold == 0 {
                        crest(0.24 - 0.06 * t, 0.21 - 0.47 * t)
                        crest(0.51 + 0.07 * bend, -rise + 0.29 * t)
                        crest(0.75 + 0.06 * t, 0.32 - 0.57 * t)
                    } else {
                        crest(0.21 + 0.04 * bend, 0.35 * t - 0.27)
                        crest(0.41 - 0.07 * t, 0.21 - 0.34 * t)
                        crest(0.63 + 0.10 * t, -rise * 0.53 + 0.26 * t)
                        crest(0.84 - 0.06 * t, 0.18 - 0.45 * t)
                    }
                    crest(1, 0)
                    ctx.opacity = 0.12 + 0.18 * pow(1 - bend, 2) + 0.1 * energy
                    ctx.stroke(path, with: ink, lineWidth: i == 0 || i == 22 ? 1.1 : 0.66)
                }
            }
            ctx.blendMode = .plusLighter
            for point in points {
                let tint: Color = point.stage == 2 ? .iris : point.stage == 1 ? .apricot : .moss
                let x = w * point.x
                let spread = min(h / 2, (0.045 + 0.052 * point.width) * w)
                let gleam = Gradient(colors: [.white, tint.opacity(0.57), .clear])
                let area = CGRect(x: x - spread, y: 0, width: spread * 2, height: h)
                ctx.opacity = (0.08 + 0.18 * point.strength) * (reduceMotion ? 0.45 : 1)
                ctx.fill(
                    Path(area), with: .radialGradient(
                        gleam, center: CGPoint(x: x, y: mid), startRadius: 0, endRadius: spread))
            }
        }
        .background(Spill())
        .opacity(enabled ? 1 : 0.23)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Small, patch-specific waveforms share the material of the expression
/// ribbon. The layer level lifts the crests and pan moves the bright point.
struct TimbreLandscape: View {
    let layer: Layer
    @Environment(\.bank) private var bank
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ReactiveLight(source: .bank, meter: true) { amount in
            let level = reduceMotion ? 0 : amount
            Canvas { ctx, size in
                let w = size.width
                let h = size.height
                let seed = Double(layer.patch) * 1.618
                let pan = 0.5 + 0.37 * layer.pan
                let tint = bank.light
                let shine = GraphicsContext.Shading.linearGradient(
                    Gradient(colors: [tint, bank.gem, tint, bank.gem, tint]),
                    startPoint: CGPoint(x: (pan - 0.5) * w, y: 0),
                    endPoint: CGPoint(x: (pan + 0.5) * w, y: 0))
                let frequency = 1.8 + 0.54 * cos(seed * 0.5)
                for i in 0...12 {
                    let f = Double(i) / 12
                    let phase = seed + 3.55 * f + 0.45 * level
                    let depth = 0.32 + 0.05 * cos(phase) + 0.104 * level
                    var path = Path()
                    for j in 0...60 {
                        let t = Double(j) / 60
                        let wave = sin(t * frequency * 2 * .pi + phase)
                        let detail = 0.19 * cos(8 * .pi * t + seed * 0.37 + f)
                        let envelope = sin(.pi * t)
                        let y = 0.5 + envelope * (depth * (wave + detail) + (f - 0.5) * 0.15)
                        let p = CGPoint(x: t * w, y: y * h)
                        if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    ctx.opacity = 0.24 + pow(1 - f, 4) * 0.63 + 0.12 * amount
                    ctx.stroke(path, with: shine, lineWidth: i == 0 ? 1.2 : 0.75)
                }
            }
        }
    }
}
