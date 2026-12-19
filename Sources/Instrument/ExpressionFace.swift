import SwiftUI

enum ExpressionDial {
    case depth, motion, link, blend

    var hint: String {
        switch self {
        case .depth: return "The contour opens with touch level and neural depth. "
        case .motion: return "The wave follows fingertip speed. "
        case .link: return "The rings follow finger spacing. Gold between them shows shared resonance. "
        case .blend: return "The circles overlap as the second profile blends in. "
        }
    }

    var tint: Color {
        switch self {
        case .depth: return .moss
        case .motion: return .skyBlue
        case .link: return .apricot
        case .blend: return .iris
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

/// The pointer is the setting. The inlay and its outer filaments read the
/// gesture reaching this dial, following the console's smoothed display clock.
struct ExpressionFace: View {
    let dial: ExpressionDial
    let setting: Double
    let reading: Bool
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let display = lights?.expression ?? ExpressionDisplay()
        let signal = dial.signal(display)
        let extent = reduceMotion ? 0 : signal
        let phase = reduceMotion ? 0 : display.phase * 2 * .pi
        let tint = dial.tint
        Canvas { ctx, size in
            let r = size.width * 0.37
            ctx.translateBy(x: size.width / 2, y: size.height / 2)
            ctx.scaleBy(x: r, y: r)
            var rim = ctx
            rim.opacity = 0.23 + 0.12 * setting + 0.38 * signal
            let spread = 0.067 + 0.028 * setting + 0.063 * extent
            for i in 0...5 {
                let f = Double(i) / 5
                let line = contour(radius: 1.09 + f * 0.043, amplitude: spread, turn: 3.1 * f + extent)
                rim.stroke(line, with: .color(tint), lineWidth: 0.019)
            }

            ctx.opacity = reading ? 0.10 : 0.78 + 0.22 * sqrt(signal)
            if signal > 0 {
                glow(&ctx, radius: 0.96, color: tint.opacity(signal * 0.43))
            }
            switch dial {
            case .depth: depth(&ctx, extent)
            case .motion: motion(&ctx, extent, phase)
            case .link: link(&ctx, extent, display.resonance)
            case .blend: blend(&ctx, extent)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }

    private func glow(_ ctx: inout GraphicsContext, radius: Double, color: Color) {
        let rect = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        ctx.fill(Path(rect), with: .radialGradient(
            Gradient(colors: [color, .clear]), center: .zero, startRadius: 0, endRadius: radius))
    }

    private func contour(radius: Double, amplitude: Double, turn: Double) -> Path {
        let lobes: Double
        switch dial {
        case .depth: lobes = 6
        case .motion: lobes = 4
        case .link: lobes = 7
        case .blend: lobes = 5
        }
        var path = Path()
        for i in 0..<96 {
            let a = Double(i) * .pi / 48
            let fold = sin(lobes * a + turn) + 0.27 * cos(3 * a - turn)
            let r = radius + amplitude * fold
            let p = CGPoint(x: r * cos(a), y: r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }

    private func depth(_ ctx: inout GraphicsContext, _ a: Double) {
        let radius = 0.40 + 0.21 * a
        let gradient = Gradient(colors: [.white, dial.tint, .pearl, dial.tint])
        let light = GraphicsContext.Shading.linearGradient(
            gradient, startPoint: CGPoint(x: -0.45, y: -0.32), endPoint: CGPoint(x: 0.48, y: 0.39))
        for i in 0...6 {
            let f = Double(i) / 6
            let path = contour(radius: radius + f * 0.12, amplitude: 0.064 + 0.039 * a, turn: 1.85 * f + 3 * a)
            var strand = ctx
            strand.opacity *= 0.34 + 0.50 * abs(2 * f - 1)
            strand.stroke(path, with: light, lineWidth: i == 0 ? 0.039 : 0.021)
        }
    }

    private func motion(_ ctx: inout GraphicsContext, _ a: Double, _ phase: Double) {
        let gradient = Gradient(colors: [dial.tint.opacity(0.35), dial.tint, .pearl, dial.tint, dial.tint.opacity(0.35)])
        let light = GraphicsContext.Shading.linearGradient(
            gradient, startPoint: CGPoint(x: -0.84, y: 0), endPoint: CGPoint(x: 0.84, y: 0))
        for i in -3...3 {
            let f = Double(i) / 3
            var path = Path()
            for j in 0...64 {
                let t = Double(j) / 64
                let x = (t - 0.5) * 1.66
                let wave = cos(3 * .pi * (t - 0.5) - phase + 0.46 * f)
                let envelope = pow(sin(.pi * t), 0.5)
                let y = envelope * (wave * (0.38 + 0.23 * a + 0.11 * f) + 0.06 * f)
                let p = CGPoint(x: x, y: y)
                if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            var strand = ctx
            strand.opacity *= 1 - 0.63 * abs(f)
            strand.stroke(path, with: light, lineWidth: i == 0 ? 0.046 : 0.023)
        }
    }

    private func link(_ ctx: inout GraphicsContext, _ a: Double, _ resonance: Double) {
        let distance = 0.20 + 0.12 * a
        let gradient = Gradient(colors: [dial.tint, .white, dial.tint, Color(hex: 0xb25f2a), dial.tint, .white])
        let light = GraphicsContext.Shading.linearGradient(
            gradient, startPoint: CGPoint(x: -0.34, y: -0.5), endPoint: CGPoint(x: 0.34, y: 0.5))
        for x in [-distance, distance] {
            var ring = ctx
            ring.translateBy(x: x, y: 0)
            ring.rotate(by: .degrees(-28 + 12 * a))
            for i in 0...6 {
                let f = Double(i) / 6
                let width = 0.30 + f * 0.11
                let path = Path(ellipseIn: CGRect(x: -width, y: -0.47, width: 2 * width, height: 0.94))
                ring.stroke(path, with: light, lineWidth: 0.026)
            }
        }
        if resonance > 0 {
            glow(&ctx, radius: 0.56, color: dial.tint.opacity(resonance))
            glow(&ctx, radius: 0.24, color: .white.opacity(resonance))
        }
    }

    private func blend(_ ctx: inout GraphicsContext, _ a: Double) {
        let distance = 0.31 - 0.14 * a
        let r = 0.37 + 0.15 * a
        for i in 0...2 {
            let angle = Double(i) * 2 * .pi / 3
            let center = CGPoint(x: distance * sin(angle), y: -distance * cos(angle))
            let rect = CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r)
            let path = Path(ellipseIn: rect)
            ctx.fill(path, with: .color(dial.tint.opacity(0.31 + 0.23 * a)))
            ctx.stroke(path, with: .color(dial.tint), lineWidth: 0.026)
        }
    }
}
