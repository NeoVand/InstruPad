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
            let w = size.width
            let h = size.height
            let mid = 0.515 * h
            let rect = CGRect(x: 0, y: mid - h * 0.49, width: w, height: h * 0.98)
            var glass = ctx
            glass.opacity = 0.67 + energy * 0.28
            glass.draw(CurrentTexture.image, in: rect)
            if !points.isEmpty {
                var light = ctx
                light.blendMode = .sourceAtop
                for p in points {
                    let tint: Color = p.stage == 2 ? Bank.layer(2).light : p.stage == 1 ? .sunlight : .moss
                    let x = w * p.x
                    let spread = (0.085 + 0.105 * p.width) * w
                    let gleam = Gradient(colors: [.white, tint, tint.opacity(0.48), .clear])
                    let area = CGRect(x: x - spread, y: 0, width: spread * 2, height: h)
                    light.opacity = (0.38 + 0.61 * p.strength) * (reduceMotion ? 0.45 : 1)
                    light.fill(
                        Path(area),
                        with: .radialGradient(
                            gleam,
                            center: CGPoint(x: x, y: mid), startRadius: 0, endRadius: spread))
                }
            }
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
