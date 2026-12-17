import SwiftUI

enum ExpressionDial {
    case depth, motion, link, blend

    var hint: String {
        switch self {
        case .depth: return "Water rises with touch level and neural depth. "
        case .motion: return "The stream follows fingertip speed. "
        case .link: return "The lights follow finger spacing. Gold between them shows shared resonance. "
        case .blend: return "The imprint widens with the second profile mix. "
        }
    }

    var tint: Color {
        switch self {
        case .depth: return Color(hex: 0x46cfff)
        case .motion: return Color(hex: 0x55f6df)
        case .link: return Color(hex: 0xffac6d)
        case .blend: return Color(hex: 0xc3a2ff)
        }
    }

    func signal(_ display: ExpressionDisplay) -> Double {
        switch self {
        case .depth: return display.depth
        case .motion: return display.motion
        case .link: return display.link
        case .blend: return display.blend
        }
    }
}

/// The outside pointer measures the setting. These four glass inlays show
/// the gestures reaching the instrument. All paths use a unit-radius lens.
struct ExpressionFace: View {
    let dial: ExpressionDial
    let setting: Double
    let reading: Bool
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let display = lights?.expression ?? ExpressionDisplay()
        let signal = dial.signal(display)
        let phase = reduceMotion ? 0 : display.phase * 2 * .pi
        let extent = reduceMotion ? 0.44 : signal
        let tint = dial.tint
        Canvas { ctx, size in
            let r = size.width * 0.319
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: r, y: r)
            let lens = Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2))
            ctx.fill(
                lens,
                with: .radialGradient(
                    Gradient(colors: [Color(hex: 0x0b293d), Color(hex: 0x061523), Color(hex: 0x010710)]),
                    center: CGPoint(x: 0.09, y: 0.83), startRadius: 0, endRadius: 1.64))
            ctx.clip(to: lens)
            // An unlit engraving stays visible under the glass. Ease it into
            // the background when the player needs to read a precise number.
            var ink = ctx
            ink.opacity = reading ? 0.09 : min(1, 0.17 + 0.16 * setting + 0.76 * sqrt(signal))
            ink.blendMode = .plusLighter
            switch dial {
            case .depth: water(&ink, extent)
            case .motion: stream(&ink, extent, phase)
            case .link:
                strands(&ink, extent)
                if display.resonance > 0 {
                    ink.opacity = (reading ? 0.12 : 0.92) * display.resonance
                    glow(&ink, .zero, 0.54, Color(hex: 0xff9834))
                    glow(&ink, .zero, 0.24, Color(hex: 0xfff4c6))
                }
            case .blend: imprint(&ink, extent)
            }
            // One overhead source reflected by the crown and refracted
            // through the opposite rim. Keep the readout clear in between.
            ctx.blendMode = .plusLighter
            let sky = Color(hex: 0x98c8ff)
            glow(&ctx, CGPoint(x: -0.41, y: -0.92), 1.03, sky.opacity(0.32))
            let crown = Gradient(stops: [
                .init(color: .clear, location: 0.47),
                .init(color: sky.opacity(0.065), location: 0.76),
                .init(color: .white.opacity(0.42), location: 0.90),
                .init(color: sky.opacity(0.14), location: 0.95),
                .init(color: .clear, location: 1),
            ])
            ctx.fill(
                lens, with: .radialGradient(
                    crown, center: CGPoint(x: 0.24, y: 0.46), startRadius: 0, endRadius: 1.52))
            let focus = CGPoint(x: 0.30, y: 0.90)
            let pool = Gradient(colors: [.white, tint.opacity(0.83), tint.opacity(0.28), .clear])
            ctx.opacity = 0.16 + setting * 0.09 + 0.53 * signal
            ctx.fill(lens, with: .radialGradient(pool, center: focus, startRadius: 0, endRadius: 0.74))
            // Signal intensity still reads as a crescent with Reduce Motion on.
            let edge = Gradient(stops: [
                .init(color: .clear, location: 0.68),
                .init(color: tint.opacity(0.33), location: 0.88),
                .init(color: tint, location: 0.94),
                .init(color: .clear, location: 1),
            ])
            ctx.opacity = reading ? 0.18 : 0.36 + 0.56 * signal
            ctx.fill(
                lens, with: .radialGradient(
                    edge, center: CGPoint(x: -0.16, y: -0.35), startRadius: 0, endRadius: 1.31))
            ctx.opacity = 0.54 + signal * 0.40
            ctx.stroke(
                lens,
                with: .linearGradient(
                    Gradient(colors: [.white, sky.opacity(0.39), .clear, .clear, tint, Color(hex: 0xffb178)]),
                    startPoint: CGPoint(x: -0.35, y: -0.92), endPoint: CGPoint(x: 0.35, y: 0.92)),
                lineWidth: 0.059)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func glow(_ ctx: inout GraphicsContext, _ center: CGPoint, _ radius: Double, _ tint: Color) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
        ctx.fill(
            Path(rect),
            with: .radialGradient(
                Gradient(colors: [tint, tint.opacity(0.35), .clear]),
                center: center, startRadius: 0, endRadius: radius))
    }

    private func water(_ ctx: inout GraphicsContext, _ a: Double) {
        let y = 0.53 - 1.04 * a
        let blue = dial.tint
        let line = Gradient(colors: [blue.opacity(0.17), blue, .white, .cyan, blue.opacity(0.15)])
        for i in 0...9 {
            let f = Double(i) / 9
            let h = y + f * (0.24 + 0.67 * a)
            let slope = 0.24 * sin(5 * f + 3 * a) - 0.07
            let x = 0.19 * sin(6 * f + 2 * a)
            let peak = h - 0.12 * cos(5 * f - 2 * a)
            // Match tangent directions across the crest; the front folds
            // compress against one another as pressure raises the water.
            var p = Path()
            p.move(to: CGPoint(x: -1, y: h + 0.10 + 0.14 * sin(6 * f)))
            p.addCurve(
                to: CGPoint(x: x, y: peak),
                control1: CGPoint(x: -0.61, y: h + 0.11 + 0.31 * cos(8 * f + 2 * a)),
                control2: CGPoint(x: x - 0.37, y: peak - slope))
            p.addCurve(
                to: CGPoint(x: 1, y: h - 0.21 + 0.18 * f),
                control1: CGPoint(x: x + 0.37, y: peak + slope),
                control2: CGPoint(x: 0.63, y: h - 0.10 + 0.24 * sin(6 * f + a)))
            var layer = ctx
            layer.opacity *= 0.4 + 0.55 * pow(cos(5 * f + a), 2)
            layer.stroke(
                p,
                with: .linearGradient(
                    line, startPoint: CGPoint(x: -1, y: 0),
                    endPoint: CGPoint(x: 1.4 - f, y: 0)),
                lineWidth: i == 0 || i == 5 ? 0.033 : 0.013)
            p.addLine(to: CGPoint(x: 1, y: 1))
            p.addLine(to: CGPoint(x: -1, y: 1))
            p.closeSubpath()
            layer.fill(
                p,
                with: .linearGradient(
                    Gradient(colors: [blue.opacity(0.4), .clear]),
                    startPoint: CGPoint(x: 0, y: peak - 0.08), endPoint: CGPoint(x: 0, y: h + 0.36)))
        }
    }

    private func stream(_ ctx: inout GraphicsContext, _ a: Double, _ phase: Double) {
        let extent = 0.38 + 0.79 * a
        let glint = 0.59 * sin(phase) * a
        let line = Gradient(colors: [.clear, .cyan, dial.tint, .white, dial.tint, .cyan, .clear])
        let light = GraphicsContext.Shading.linearGradient(
            line, startPoint: CGPoint(x: -1.04 + glint, y: 0),
            endPoint: CGPoint(x: 1.04 + glint, y: 0))
        glow(&ctx, CGPoint(x: glint, y: -glint * 0.36), 0.52, dial.tint.opacity(0.35))
        for i in -5...5 {
            let f = Double(i) / 5
            let shift = f * (0.17 + 0.20 * a)
            let turn = sin(phase + 1.6 * f) * a
            var p = Path()
            p.move(to: CGPoint(x: -1, y: -0.06 + 0.71 * shift))
            p.addCurve(
                to: CGPoint(x: 1, y: 0.08 + shift),
                control1: CGPoint(x: 0.21 + 0.3 * turn, y: extent + 1.45 * shift),
                control2: CGPoint(x: -0.21 + 0.3 * turn, y: -extent - shift * 0.6))
            var strand = ctx
            strand.opacity *= 0.95 - 0.70 * abs(f)
            strand.stroke(p, with: light, lineWidth: i == 0 ? 0.048 : 0.023)
        }
    }

    private func strands(_ ctx: inout GraphicsContext, _ a: Double) {
        let x = 0.45 + 0.29 * a
        let amber = dial.tint
        let line = Gradient(colors: [amber, amber.opacity(0.75), Color(hex: 0xdb821c), .sunlight, amber])
        for i in -2...2 {
            let t = Double(i) / 2
            let height = (0.36 + 0.52 * a) * t
            var path = Path()
            path.move(to: CGPoint(x: -x, y: 0))
            path.addCurve(
                to: CGPoint(x: x, y: 0), control1: CGPoint(x: -x, y: height),
                control2: CGPoint(x: x, y: -height))
            ctx.stroke(
                path,
                with: .linearGradient(
                    line, startPoint: CGPoint(x: -x, y: 0),
                    endPoint: CGPoint(x: x, y: 0)),
                lineWidth: i == 0 ? 0.015 : 0.023)
        }
        for side in [-x, x] {
            glow(&ctx, CGPoint(x: side, y: 0), 0.34, Color(hex: 0xff8316))
            glow(&ctx, CGPoint(x: side, y: 0), 0.087, .white)
        }
    }

    private func imprint(_ ctx: inout GraphicsContext, _ a: Double) {
        ctx.rotate(by: .degrees(-30))
        let blue = Color(hex: 0x42bcff)
        let purple = dial.tint
        let w = 0.36 + 0.50 * a
        let h = 0.20 + 0.40 * a
        let line = Gradient(colors: [blue.opacity(0.46), blue, purple, .white, purple])
        let light = GraphicsContext.Shading.linearGradient(
            line, startPoint: CGPoint(x: -w, y: -h),
            endPoint: CGPoint(x: w, y: h))
        glow(&ctx, CGPoint(x: w * 0.31, y: h * 0.45), h * 1.37, Color(hex: 0x5826a6))
        for i in 0...8 {
            let f = Double(i) / 9
            let rx = w * (1 - f)
            let ry = h * (1 - f)
            let tilt = 0.28 * sin(f * 6 + a)
            var p = Path()
            // Close each irregular contour on itself. Slight differences
            // in orientation gather the contours into a moving bright edge.
            for j in 0...48 {
                let t = Double(j) * .pi / 24
                let fold = 1 + 0.085 * sin(3 * t + f * 5 + a) + 0.046 * cos(5 * t - a * 4)
                let x = 0.27 * f * w + rx * fold * cos(t + tilt)
                let y = 0.39 * f * h + ry * fold * sin(t)
                if j == 0 { p.move(to: CGPoint(x: x, y: y)) } else { p.addLine(to: CGPoint(x: x, y: y)) }
            }
            p.closeSubpath()
            var layer = ctx
            layer.opacity *= 0.52 + 0.3 * cos(8 * f + 3 * a)
            layer.stroke(p, with: light, lineWidth: 0.018)
            layer.fill(p, with: .color(blue.opacity(0.08)))
        }
    }
}
