import SwiftUI

/// The artwork is light photographed against black. Convert it once to an
/// additive-looking premultiplied texture so the graphite shows between folds.
private enum CurrentTexture {
    static let image: Image = {
        let local = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: "Assets/Current.png")
        let url = Bundle.main.url(forResource: "Current", withExtension: "png") ?? local
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let cg = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let canvas = CGContext(
                data: nil, width: cg.width, height: cg.height,
                bitsPerComponent: 8, bytesPerRow: cg.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            let bytes = canvas.data?.assumingMemoryBound(to: UInt8.self)
        else { return Image(nsImage: NSImage()) }
        canvas.draw(cg, in: CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        for i in stride(from: 0, to: cg.width * cg.height * 4, by: 4) {
            bytes[i + 3] = max(bytes[i], bytes[i + 1], bytes[i + 2])
        }
        return Image(decorative: canvas.makeImage() ?? cg, scale: 1)
    }()
}

/// A continuous glass moulding with four high shoulders and a thinner
/// waist between the dials. All reflections follow the same pair of curves.
private struct CurrentGlass {
    let size: CGSize
    private var h: CGFloat { size.height }
    private var w: CGFloat { size.width }
    private var mid: CGFloat { h * 0.515 }

    private func edge(_ side: CGFloat, inset: CGFloat = 0) -> Path {
        // Each end tapers past the last dial. Horizontal tangents keep
        // neighbouring lobes continuous when the console resizes.
        let heights: [CGFloat] = [0, 0.294, 0.16, 0.301, 0.15, 0.292, 0.168, 0.298, 0]
        var path = Path()
        var point = CGPoint(x: 0, y: mid)
        path.move(to: point)
        for i in 1...8 {
            let t = i == 8 ? 1 : 0.50 + CGFloat(i - 4) * 0.113
            let y = mid + side * h * max(0, heights[i] - inset)
            let next = CGPoint(x: w * t, y: y)
            let span = (next.x - point.x) * 0.41
            path.addCurve(
                to: next, control1: CGPoint(x: point.x + span, y: point.y),
                control2: CGPoint(x: next.x - span, y: next.y))
            point = next
        }
        return path
    }

    func render(_ ctx: inout GraphicsContext, points: [ConsoleLights.Point], energy: Double, reduced: Bool) {
        let top = edge(-1)
        let bottom = edge(1)
        var body = top
        body.addPath(bottom)
        let opal = Gradient(colors: [
            .clear, Color(hex: 0x88d9ff), Color(hex: 0xa8b2ff), Color(hex: 0x6ef1e2),
            Color(hex: 0xffb48a), Color(hex: 0xc59cfe), .clear,
        ])
        let light = GraphicsContext.Shading.linearGradient(
            opal, startPoint: .zero, endPoint: CGPoint(x: w, y: 0))
        let deep = Gradient(colors: [
            Color(hex: 0x19405e), Color(hex: 0x03101b), Color(hex: 0x061b2a), Color(hex: 0x084159),
        ])
        ctx.fill(
            body, with: .linearGradient(
                deep, startPoint: CGPoint(x: 0, y: h * 0.22), endPoint: CGPoint(x: 0, y: h * 0.81)))
        var rim = ctx
        rim.opacity = 0.56 + 0.35 * energy
        rim.stroke(top, with: light, lineWidth: 1.1)
        rim.stroke(bottom, with: light, lineWidth: 0.82)
        var inside = ctx
        inside.clip(to: body)
        inside.blendMode = .plusLighter
        for (width, alpha) in [(0.016, 0.12), (0.039, 0.06), (0.074, 0.032)] {
            inside.opacity = alpha * (1 + energy)
            inside.stroke(top, with: light, lineWidth: h * width)
            inside.stroke(bottom, with: light, lineWidth: h * width * 1.26)
        }
        let rect = CGRect(x: 0, y: mid - h * 0.29, width: w, height: h * 0.70)
        inside.opacity = 0.27 + 0.15 * energy
        inside.draw(CurrentTexture.image, in: rect)
        // Opposing sweeps of light converge where the glass gets thin.
        inside.opacity = 0.24 + 0.14 * energy
        inside.stroke(edge(1, inset: 0.026), with: light, lineWidth: 0.69)
        for (t, color) in [(0.274, Color.moss), (0.5, Color(hex: 0x8ad2ff)), (0.726, Color(hex: 0xff946f))] {
            let focus = CGPoint(x: w * t, y: mid + h * 0.141)
            inside.fill(
                body, with: .radialGradient(
                    Gradient(colors: [.white, color.opacity(0.69), .clear]),
                    center: focus, startRadius: 0, endRadius: h * 0.215))
        }
        for point in points {
            let tint: Color = point.stage == 2 ? Bank.layer(2).light : point.stage == 1 ? Bank.layer(1).light : .moss
            let x = w * point.x
            let spread = (0.065 + 0.073 * point.width) * w
            let gleam = Gradient(colors: [.white, tint.opacity(0.63), tint.opacity(0.14), .clear])
            let area = CGRect(x: x - spread, y: 0, width: spread * 2, height: h)
            inside.opacity = (0.12 + 0.39 * point.strength) * (reduced ? 0.45 : 1)
            inside.fill(
                Path(area), with: .radialGradient(
                    gleam, center: CGPoint(x: x, y: mid + h * 0.19), startRadius: 0, endRadius: spread))
        }
    }
}

/// Current width reflects the area of the contact. The primary and secondary
/// clicks throw amber and violet light through the material under that finger.
struct NeuralCurrent: View {
    let enabled: Bool
    @Environment(ConsoleLights.self) private var lights: ConsoleLights?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let points = lights?.points ?? []
        let energy = (lights?[.expression] ?? 0) * (reduceMotion ? 0.38 : 1)
        Canvas { ctx, size in
            CurrentGlass(size: size).render(&ctx, points: points, energy: energy, reduced: reduceMotion)
        }
        .mask(
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0), .init(color: .white, location: 0.067),
                    .init(color: .white, location: 0.933), .init(color: .clear, location: 1),
                ], startPoint: .leading, endPoint: .trailing)
        )
        .background(Spill())
        .opacity(enabled ? 1 : 0.23)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Each patch has a distinct folded landscape. The pre-master signal in this
/// layer lifts the ridges, with the brightest reflection at its pan position.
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
                let brightness = Gradient(colors: [bank.gem.opacity(0.45), tint, .white, tint, bank.gem.opacity(0.4)])
                let shine = GraphicsContext.Shading.linearGradient(
                    brightness,
                    startPoint: CGPoint(x: (pan - 0.5) * w, y: 0),
                    endPoint: CGPoint(x: (pan + 0.5) * w, y: 0))
                let base = Path(CGRect(origin: .zero, size: size))
                ctx.fill(
                    base,
                    with: .radialGradient(
                        Gradient(colors: [bank.gem.opacity(0.30 + 0.32 * amount), .clear]),
                        center: CGPoint(x: w * pan, y: h), startRadius: 0, endRadius: w * 0.53))
                let peak = 0.26 + 0.15 * cos(seed)
                for i in 0...15 {
                    let f = Double(i) / 15
                    let pitch = 1.6 + 0.52 * sin(seed) + 0.50 * f
                    let phase = seed + 2.8 * f + 0.45 * level
                    let depth = 0.15 + 0.06 * cos(phase) + 0.104 * level
                    var path = Path()
                    for j in 0...48 {
                        let t = Double(j) / 48
                        let wave = sin((t * pitch * 2) * .pi + phase)
                        let detail = cos(8 * .pi * t + seed * 0.37 + f)
                        let swell = 0.5 * cos((t - peak) * 5.4 - f)
                        let y = 0.65 + f * 0.17 + depth * (wave + 0.19 * detail + swell)
                        let p = CGPoint(x: t * w, y: y * h)
                        if j == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    ctx.opacity = 0.15 + pow(1 - f, 4) * 0.68 + 0.16 * amount
                    ctx.stroke(path, with: shine, lineWidth: i == 0 ? 1.1 : 0.56)
                }
            }
        }
    }
}
