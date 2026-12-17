import SwiftUI

/// The texture is generated once in display space, with fine irregular grain
/// and much fainter streaks from brushing. The same slab spans every control.
private enum GraphiteSurface {
    static let grain: NSImage = {
        let n = 768
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 1, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceWhite,
            bytesPerRow: n, bitsPerPixel: 8)!
        var seed: UInt32 = 31415
        func random() -> Int {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Int(seed >> 24)
        }
        for row in 0..<n {
            var p = random()
            for column in 0..<n {
                p = (13 * p + random() * 3) / 16
                bitmap.bitmapData?[row * n + column] = UInt8((2 * p + random() * 3) / 5)
            }
        }
        let image = NSImage(size: NSSize(width: n / 2, height: n / 2))
        image.addRepresentation(bitmap)
        return image
    }()
}

struct Chassis: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [0x1d2c43, 0x101c2c, 0x07111d, 0x0f1d2c, 0x09111c].map(Color.init(hex:)),
                startPoint: .topLeading, endPoint: .bottomTrailing)
            EllipticalGradient(
                colors: [.black.opacity(0.54), .black.opacity(0.14), .clear],
                center: UnitPoint(x: 0.5, y: 0.46), startRadiusFraction: 0.09, endRadiusFraction: 0.68)
            // A broad skylight passes behind the glass and falls away
            // before the pad. Keep the grain continuous across the banks.
            EllipticalGradient(
                colors: [Color(hex: 0x4d8dbe).opacity(0.23), .clear],
                center: UnitPoint(x: 0.46, y: 0.025), startRadiusFraction: 0, endRadiusFraction: 0.29)
            EllipticalGradient(
                colors: [Color(hex: 0xef8474).opacity(0.075), .clear],
                center: UnitPoint(x: 0.91, y: 0.08), startRadiusFraction: 0, endRadiusFraction: 0.31)
            LinearGradient(
                colors: [.clear, .black.opacity(0.16), .clear, .black.opacity(0.17), .clear],
                startPoint: .leading, endPoint: .trailing)
            Image(nsImage: GraphiteSurface.grain).resizable(resizingMode: .tile).opacity(0.043)
        }.drawingGroup(opaque: true).allowsHitTesting(false)
    }
}

/// Reflected light falls off across the deck, without a visible panel edge.
struct Spill: View {
    @Environment(\.bank) private var bank
    var body: some View {
        ReactiveLight(source: .bank) { intensity in
            EllipticalGradient(
                colors: [bank.gem.opacity(0.052 + intensity * 0.11), .clear],
                center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5)
        }
    }
}

extension View {
    func consoleBank(_ bank: Bank) -> some View {
        foregroundStyle(bank.legend).environment(\.bank, bank)
    }

    func placed(_ rect: CGRect) -> some View {
        frame(width: rect.width, height: rect.height).position(x: rect.midX, y: rect.midY)
    }

    /// Scale the passive controls, never the sensor, MTKView or contact field.
    func fittingPanel(_ minimumWidth: CGFloat, _ minimumHeight: CGFloat, maxZoom: CGFloat = 1.22) -> some View {
        GeometryReader { geo in
            let scale = max(0.1, min(maxZoom, geo.size.width / minimumWidth, geo.size.height / minimumHeight))
            self.frame(width: geo.size.width / scale, height: geo.size.height / scale)
                .scaleEffect(scale).position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    func glassDisplay(_ radius: CGFloat = 16) -> some View {
        background {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(hex: 0x01060c), Color(hex: 0x050f19), Color(hex: 0x112638)],
                        startPoint: .top, endPoint: .bottom)
                )
                .shadow(color: Color(hex: 0xb5e5ff).opacity(0.28), radius: 0.65, y: 0.72)
                .shadow(color: .black.opacity(0.54), radius: 3, y: -1.5)
        }
    }
}

struct Selector<Choices: View>: View {
    @Environment(\.bank) private var bank
    let name: String
    let value: String
    var glass = false
    @ViewBuilder var choices: () -> Choices
    var body: some View {
        PanelPicker(name: name, value: value) {
            HStack(spacing: 6) {
                Text(value).font(.system(size: 13, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(bank.light)
            }.padding(.horizontal, 9).frame(minWidth: 50, minHeight: 26)
                .foregroundStyle(.white)
                .background {
                    let key = RoundedRectangle(cornerRadius: 11, style: .continuous)
                    key.fill(
                        LinearGradient(
                            colors: [Color(hex: 0x294256), Color(hex: 0x101f2d), Color(hex: 0x07121c)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .overlay {
                        key.strokeBorder(
                            LinearGradient(
                                colors: [Color(hex: 0xc2e4ff).opacity(0.52), .clear, .clear],
                                startPoint: .top, endPoint: .bottom), lineWidth: 0.82)
                    }
                    .shadow(color: .black.opacity(0.68), radius: 1.9, y: 2.4)
                    ReactiveLight(source: .bank) { amount in
                        key.fill(
                            LinearGradient(
                                colors: [.clear, bank.gem.opacity(0.38)],
                                startPoint: .top, endPoint: .bottom)
                        )
                        .opacity(glass ? 0.32 + 0.68 * amount : 0.06 + 0.78 * amount)
                    }
                }
        } choices: {
            choices()
        }
    }
}

extension Binding where Value == Double {
    func normalized(_ low: Double, _ high: Double, step: Double? = nil) -> Self {
        Binding(
            get: { unit((wrappedValue - low) / (high - low)) },
            set: { value in
                let delta = unit(value) * (high - low)
                wrappedValue = low + (step.map { (delta / $0).rounded() * $0 } ?? delta)
            })
    }
}
