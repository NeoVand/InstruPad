import SwiftUI

/// All the dials share one studio-lit cap. The knurl, turned face and two
/// grazing reflections are baked once. Signal light is added separately.
private enum Titanium {
    private static let radius = 0.36
    static let cap: NSImage = {
        let n = 448
        guard
            let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4 * n, bitsPerPixel: 32),
            let pixels = rep.bitmapData
        else { return NSImage() }
        var seed: UInt32 = 91
        for row in 0..<n {
            let y = (Double(row) + 0.5) / Double(n) - 0.5
            for column in 0..<n {
                let x = (Double(column) + 0.5) / Double(n) - 0.5
                let pixel = pixels.advanced(by: 4 * (row * n + column))
                let r = hypot(x, y)
                let base = hypot(x, y - 0.061)
                if r <= radius || (abs(x) <= radius && y >= 0 && base <= radius) {
                    seed = seed &* 1_664_525 &+ 1_013_904_223
                    let grain = (Double(seed >> 24) - 128) * 0.036
                    let rgb = shade(x: x, y: y, r: r, base: base)
                    pixel[0] = UInt8(min(255, max(0, rgb.x + grain)))
                    pixel[1] = UInt8(min(255, max(0, rgb.y + grain)))
                    pixel[2] = UInt8(min(255, max(0, rgb.z + grain)))
                    pixel[3] = 255
                } else {
                    let contact = 0.78 * exp(-max(0, base - radius) * 56)
                    let distance = max(0, hypot(x - 0.034, y - 0.092) - 0.319)
                    let shade = 0.63 * exp(-distance * distance * 280)
                    pixel[0] = 0
                    pixel[1] = 0
                    pixel[2] = 0
                    pixel[3] = UInt8(255 * (contact + shade * (1 - contact)))
                }
            }
        }
        let image = NSImage(size: NSSize(width: n / 2, height: n / 2))
        image.addRepresentation(rep)
        return image
    }()

    private static func shade(x: Double, y: Double, r: Double, base: Double) -> SIMD3<Double> {
        let sky = SIMD3(0.68, 0.88, 1.0)
        let copper = SIMD3(1.0, 0.54, 0.29)
        if r > radius {
            // The pitch of the knurl compresses at the sides of the shaft.
            let angle = asin(max(-1, min(1, x / radius)))
            let grip = pow(0.5 + 0.5 * cos(84 * angle), 2)
            let key = 21 + 95 * pow(cos(angle + 0.86), 8)
            let bounce = 14 + 95 * pow(cos(angle - 0.86), 12)
            let contact = 0.22 + 0.78 * unit((radius - base) * 62)
            return (sky * key + copper * bounce) * ((0.10 + grip * 0.84) * contact)
        }
        let key = -(x * 0.39 + y * 0.921)
        let incidence = key / max(0.0001, r)
        let top = max(0, incidence)
        let bottom = max(0, -incidence)
        if r >= 0.322 {
            // Two narrow reflections roll over the shoulder at different angles.
            let t = (r - 0.322) / (radius - 0.322)
            let highlight = exp(-pow((t - 0.32) * 8, 2))
            let kick = exp(-pow((t - 0.63) * 9, 2))
            let polish = 17 + 61 * top * top + (29 + 178 * pow(top, 4)) * highlight
            let edge = 13 * bottom + 110 * kick * pow(bottom, 3)
            return (sky * polish + copper * edge) * (1 - 0.78 * t * t)
        }
        let brush = 2.8 * sin(442 * r) + 1.4 * cos(924 * r)
        let satin = (56 * pow(top, 6) + 27 * pow(bottom, 4)) * (0.45 + 1.85 * r)
        let glaze = 64 * exp(-pow((r - 0.296) * 31, 2)) * pow(top, 9)
        let face = SIMD3(11.0, 21.0, 32.0) + sky * (brush + satin + 9 * key + glaze)
        return face * (1 - 0.68 * pow(r / 0.322, 18))
    }
}

private struct DialFace: View {
    let level: Double
    let size: CGFloat
    let active: Bool
    let label: String
    let expression: ExpressionDial?
    @Environment(\.bank) private var bank

    private var tint: Color {
        if let expression { return expression.tint }
        switch (bank, label) {
        case (.pressure, "Air"): return Bank.layer(2).light
        case (.pressure, "Sense"), (.effects, "Echo"), (.effects, "Reverb"), (.effects, "Feedback"):
            return Bank.motion.light
        default: return bank.light
        }
    }

    var body: some View {
        let light = tint
        let amber = Color(hex: 0xff883f)
        ZStack {
            Image(nsImage: Titanium.cap).resizable().interpolation(.high)
            Canvas { ctx, _ in
                ctx.translateBy(x: size / 2, y: size / 2)
                drawScale(&ctx, light: light)
            }
            if let expression {
                ExpressionFace(dial: expression, setting: level, reading: active)
            } else {
                ReactiveLight(source: .dial(label)) { strength in
                    // A crescent emerges first. Stronger signals fill the
                    // lower face without washing out the brushed surface.
                    Circle().fill(
                        RadialGradient(
                            colors: [.white, light, light.opacity(0.31), .clear],
                            center: UnitPoint(x: 0.57, y: 1.06), startRadius: 0,
                            endRadius: size * (0.20 + 0.27 * strength))
                    )
                    .frame(width: size * 0.65, height: size * 0.65)
                    .opacity((active ? 0.28 : 0.13) + strength * 0.51)
                }
            }
            Capsule()
                .fill(LinearGradient(
                    colors: [active ? .white : Color(hex: 0xfff5da), Color(hex: 0xffbe7e)],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: max(1.6, size * 0.024), height: size * (expression == nil ? 0.18 : 0.125))
                .shadow(color: amber, radius: max(0.77, size * 0.011))
                .shadow(color: amber.opacity(active ? 0.98 : 0.68), radius: size * 0.043)
                .offset(y: -size * (expression == nil ? 0.245 : 0.278))
                .rotationEffect(.degrees(225 + level * 270))
        }
        .frame(width: size, height: size)
    }

    private func drawScale(_ ctx: inout GraphicsContext, light: Color) {
        let width = max(1.9, size * 0.031)
        let radius = size * 0.416
        let range = 135.0...405.0
        let end = range.lowerBound + 270 * level
        func arc(_ from: Double, _ to: Double) -> Path {
            var path = Path()
            path.addArc(
                center: .zero, radius: radius, startAngle: .degrees(from),
                endAngle: .degrees(to), clockwise: false)
            return path
        }
        let track = arc(range.lowerBound, range.upperBound)
        let pitch = radius * 1.5 * CGFloat.pi / (size > 80 ? 60 : 36)
        var teeth = StrokeStyle(lineWidth: width, dash: [pitch * 0.53, pitch * 0.47])
        ctx.stroke(track, with: .color(.black.opacity(0.53)), lineWidth: width + 1.4)
        ctx.stroke(track, with: .color(Color(hex: 0xabc0cf).opacity(0.34)), style: teeth)
        let start = label == "Pan" ? 270.0 : range.lowerBound
        guard start != end else { return }
        // Pan lights outward from neutral. Keep the illuminated segments
        // aligned with the scale even as the left edge moves.
        teeth.dashPhase = radius * (min(start, end) - range.lowerBound) * .pi / 180
        let lit = arc(min(start, end), max(start, end))
        var glow = ctx
        glow.addFilter(.shadow(color: light.opacity(active ? 0.90 : 0.68), radius: width * 1.6))
        glow.stroke(lit, with: .color(light.opacity(0.84)), lineWidth: width * 0.57)
        ctx.stroke(lit, with: .color(light), style: teeth)
        teeth.lineWidth *= 0.50
        ctx.stroke(lit, with: .color(.white.opacity(active ? 0.98 : 0.72)), style: teeth)
    }
}

struct MetalKnob: View {
    @Environment(\.bank) private var bank
    private let label: String
    @Binding private var value: Double
    private let reset: Double
    private let size: CGFloat
    private let glass: Bool
    private let expression: ExpressionDial?
    private let format: (Double) -> String
    @State private var hover = false
    @GestureState private var dragging = false
    @State private var travel: Travel?
    private struct Travel {
        var delta: CGFloat
        var level: Double
    }

    init(
        _ label: String, _ value: Binding<Double>, _ reset: Double, _ size: CGFloat,
        glass: Bool = false, expression: ExpressionDial? = nil,
        format: @escaping (Double) -> String = { String(format: "%.0f%%", $0 * 100) }
    ) {
        self.label = label
        self._value = value
        self.reset = reset
        self.size = size
        self.glass = glass
        self.expression = expression
        self.format = format
    }

    private var adjustment: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .updating($dragging) { _, active, _ in active = true }
            .onChanged { gesture in
                let offset = gesture.translation.width - gesture.translation.height
                let previous = travel ?? Travel(delta: 0, level: value)
                let range: Double = NSEvent.modifierFlags.contains(.shift) ? 850 : 150
                let next = unit(previous.level + (offset - previous.delta) / range)
                travel = Travel(delta: offset, level: next)
                if value != next { value = next }
            }
            .onEnded { _ in travel = nil }
    }

    private var fullName: String {
        if label == "Depth" { return glass ? "Neural depth" : "LFO depth" }
        if label == "Pan", case .layer(let i) = bank {
            return "Layer " + ["A", "B", "C"][i] + " Pan"
        }
        return label
    }

    var body: some View {
        let reading = format(value)
        let showValue = hover || dragging
        let foreground = showValue ? bank.light : Color.white.opacity(expression == nil ? 0.84 : 0.97)
        VStack(spacing: 2) {
            DialFace(level: unit(value), size: size, active: showValue, label: label, expression: expression)
                .overlay {
                    if showValue && size >= 70 {
                        Text(reading).monospacedDigit().font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white).shadow(color: .black, radius: 1.5)
                            .lineLimit(1).minimumScaleFactor(0.75).frame(width: size * 0.47)
                    }
                }
            HStack(spacing: 4) {
                Text(dragging && size < 70 ? reading : label.uppercased())
                    .tracking(dragging ? 0.2 : 0.94)
                    .font(.system(size: size >= 54 ? 11 : 10, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.80)
                    .foregroundStyle(foreground)
                    .shadow(color: .black.opacity(0.63), radius: 0.85, y: 0.6)
                if let shortcut = ["Light": "Q", "Full": "W", "Sense": "[ ]"][label] {
                    KeyMark(shortcut, size: 11)
                }
            }.frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14)
        }
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .gesture(adjustment)
        .onChange(of: dragging) { if !dragging { travel = nil } }
        .onTapGesture(count: 2) { value = unit(reset) }
        .onHover { hover = $0 }
        .modifier(
            ParameterFocus(
                name: fullName,
                value: value, reading: reading, hovered: hover, dragging: dragging)
        )
        .accessibilityElement(children: .ignore).accessibilityLabel(fullName).accessibilityValue(reading)
        .accessibilityHint(
            (expression?.hint ?? "")
                + "Drag up or right to increase. Hold Shift for fine control. Double-click to reset."
        )
        .accessibilityAdjustableAction { value = unit(value + ($0 == .increment ? 0.05 : -0.05)) }
        .accessibilityAction(named: "Reset") { value = unit(reset) }
    }
}

struct VerticalFader: View {
    @Binding private var value: Double
    @Environment(\.bank) private var bank
    private let reset: Double
    private let label: String

    init(_ value: Binding<Double>, reset: Double, label: String = "Level") {
        self._value = value
        self.reset = reset
        self.label = label
    }

    var body: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let thumb = max(25, min(43, height * 0.255))
            let margin = thumb / 2 + 2
            let span = max(1, height - 2 * margin)
            let offset = (0.5 - unit(value)) * span
            ZStack {
                Canvas { ctx, _ in
                    let intervals = span >= 90 ? 20 : 10
                    var ticks = Path()
                    for i in 0...intervals {
                        let y = margin + span * CGFloat(i) / CGFloat(intervals)
                        let major = i.isMultiple(of: intervals / 5)
                        ticks.move(to: CGPoint(x: 11, y: y))
                        ticks.addLine(to: CGPoint(x: major ? 4 : 8, y: y))
                        ticks.move(to: CGPoint(x: 39, y: y))
                        ticks.addLine(to: CGPoint(x: major ? 46 : 42, y: y))
                    }
                    var glint = ctx
                    glint.translateBy(x: 0, y: 0.92)
                    glint.stroke(ticks, with: .color(.black.opacity(0.72)), lineWidth: 1)
                    ctx.stroke(ticks, with: .color(.white.opacity(0.42)), lineWidth: 0.92)
                }
                slot(filled: max(0, height * 0.5 - offset - 3))
                    .frame(width: 7)
                    .padding(.vertical, 2)
                cap.frame(width: 24, height: thumb).offset(y: offset)
            }
            .modifier(FaderDrag(value: $value, reset: reset, span: span, margin: margin, label: label))
        }
        .frame(width: 50)
        .frame(minHeight: 90, maxHeight: 210)
    }

    private func slot(filled: CGFloat) -> some View {
        Capsule()
            .fill(.black.opacity(0.77))
            .shadow(color: .white.opacity(0.16), radius: 0, y: 1)
            .overlay(alignment: .bottom) {
                Capsule()
                    .fill(LinearGradient(colors: [bank.light, bank.gem], startPoint: .top, endPoint: .bottom))
                    .frame(width: 3, height: filled)
                    .shadow(color: bank.light.opacity(0.44), radius: 3)
                    .overlay {
                        ReactiveLight(source: .bank) { strength in
                            Capsule().fill(Color.white)
                                .shadow(color: bank.light, radius: 5)
                                .opacity(strength)
                        }
                    }.padding(.bottom, 1)
            }
    }

    private var cap: some View {
        let body = RoundedRectangle(cornerRadius: 5, style: .continuous)
        let stops: [Gradient.Stop] = [
            .init(color: Color(hex: 0xb8cbe0), location: 0),
            .init(color: Color(hex: 0x475972), location: 0.065),
            .init(color: Color(hex: 0x0e1a2c), location: 0.39),
            .init(color: Color(hex: 0x070e17), location: 0.49),
            .init(color: Color(hex: 0x122134), location: 0.56),
            .init(color: Color(hex: 0x203149), location: 0.83),
            .init(color: Color(hex: 0x435974), location: 0.88),
            .init(color: Color(hex: 0x131e2a), location: 0.93),
            .init(color: Color(hex: 0x060809), location: 1),
        ]
        return body.fill(LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom))
            .overlay {
                body.fill(
                    LinearGradient(
                        stops: [
                            .init(color: .white.opacity(0.36), location: 0),
                            .init(color: .clear, location: 0.08),
                            .init(color: .clear, location: 0.91),
                            .init(color: .black.opacity(0.55), location: 1),
                        ], startPoint: .leading, endPoint: .trailing))
            }
            .overlay {
                body.fill(
                    RadialGradient(
                        colors: [bank.light, bank.gem.opacity(0.42), .clear],
                        center: UnitPoint(x: 0.5, y: 0.94), startRadius: 0, endRadius: 14))
            }
            .shadow(color: .black.opacity(0.92), radius: 1, y: 1.5)
            .shadow(color: .black.opacity(0.66), radius: 4, x: 1, y: 5)
            .overlay {
                Capsule().fill(bank.light)
                    .shadow(color: bank.light.opacity(0.8), radius: 2.8)
                    .frame(width: 19, height: 2)
            }
    }
}

/// Keep the initial grip offset when pulling a cap. Clicking a slot jumps
/// directly to that position, except when Shift is down for fine adjustment.
private struct FaderDrag: ViewModifier {
    @Binding var value: Double
    let reset: Double
    let span, margin: CGFloat
    let label: String
    @State private var hover = false
    @GestureState private var dragging = false
    @State private var travel: Travel?
    private struct Travel {
        var position: CGFloat
        var level: Double
    }

    private func position(_ point: CGPoint) -> CGFloat {
        span + margin - point.y
    }

    func body(content: Content) -> some View {
        content.contentShape(Rectangle())
            .brightness(hover || dragging ? 0.085 : 0)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, active, _ in active = true }
                    .onChanged { g in
                        let location = position(g.location)
                        let fine = NSEvent.modifierFlags.contains(.shift)
                        let prev = travel ?? Travel(position: position(g.startLocation), level: value)
                        let next: Double
                        if travel == nil && !fine && abs(location - span * value) > margin {
                            next = unit(location / span)
                        } else {
                            next = unit(prev.level + (location - prev.position) / (span * (fine ? 6 : 1)))
                        }
                        travel = Travel(position: location, level: next)
                        if value != next { value = next }
                    }
                    .onEnded { _ in travel = nil }
            )
            .onChange(of: dragging) { if !dragging { travel = nil } }
            .simultaneousGesture(TapGesture(count: 2).onEnded { value = unit(reset) })
            .overlay(alignment: value > 0.5 ? .bottom : .top) {
                if dragging {
                    Text(String(format: "%.0f%%", value * 100))
                        .font(.system(size: 10.5, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white)
                        .frame(width: 42, height: 17)
                        .background(Color.ink, in: Capsule())
                        .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                        .allowsHitTesting(false)
                }
            }
            .onHover { hover = $0 }
            .modifier(
                ParameterFocus(
                    name: label, value: value, reading: String(format: "%.0f%%", value * 100),
                    hovered: hover, dragging: dragging)
            )
            .accessibilityElement(children: .ignore).accessibilityLabel(label)
            .accessibilityHint("Hold Shift for fine control. Double-click to reset.")
            .accessibilityValue(String(format: "%.0f%%", value * 100))
            .accessibilityAdjustableAction { value = unit(value + ($0 == .increment ? 0.05 : -0.05)) }
            .accessibilityAction(named: "Reset") { value = unit(reset) }
    }
}

/// Reflection from the bank's signal is separate from the selection state.
private struct KeyLight: View {
    let color: Color

    var body: some View {
        ReactiveLight(source: .bank) { strength in
            Capsule()
                .fill(LinearGradient(colors: [color.opacity(0.8), .clear], startPoint: .bottom, endPoint: .center))
                .opacity(0.65 * strength)
        }
    }
}

struct HardwareKey: ButtonStyle {
    let lit: Bool

    init(lit: Bool = false) { self.lit = lit }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KeyFinish(lit: lit, pressed: configuration.isPressed))
    }

    private struct KeyFinish: ViewModifier {
        let lit: Bool
        let pressed: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.bank) private var bank
        @State private var hover = false

        func body(content: Content) -> some View {
            let highlight = enabled && (hover || pressed)
            let primary = bank == .chrome
            let tint: Color = primary ? .moss : Color(hex: 0xffb676)
            let key = RoundedRectangle(cornerRadius: primary ? 22 : 12, style: .continuous)
            let border = LinearGradient(
                colors: [
                    lit ? tint : Color(hex: 0xd6ecff).opacity(0.62), .clear,
                    lit ? tint : bank.light.opacity(0.26),
                ],
                startPoint: .top, endPoint: .bottom)
            let finish: [Color] =
                primary
                ? [Color(hex: 0x245766), Color(hex: 0x0a1c2d), Color(hex: 0x064441)]
                : [Color(hex: 0x30445b), Color(hex: 0x101c2a), Color(hex: 0x08131f)]
            return
                content
                .foregroundStyle(lit && !primary ? tint : .white.opacity(0.94))
                .shadow(color: lit ? tint.opacity(0.64) : .clear, radius: 3.5)
                .background {
                    key.fill(LinearGradient(colors: finish, startPoint: .top, endPoint: .bottom))
                        .overlay {
                            if lit || highlight {
                                key.fill(EllipticalGradient(
                                    colors: [tint.opacity(highlight ? 0.55 : 0.36), .clear],
                                    center: UnitPoint(x: 0.56, y: 1.07),
                                    startRadiusFraction: 0, endRadiusFraction: 0.73))
                            }
                        }
                        .overlay(key.strokeBorder(border, lineWidth: lit ? 1.2 : 0.84))
                        .shadow(color: .black.opacity(0.8), radius: 1.5, y: pressed ? 0 : 1.7)
                        .shadow(
                            color: lit ? tint.opacity(highlight ? 0.49 : 0.19) : .black.opacity(0.4),
                            radius: pressed ? 0.8 : lit ? 7 : 3.5, y: pressed ? 0 : 2.5
                        )
                        .overlay {
                            if lit && enabled { KeyLight(color: tint) }
                        }
                }
                .contentShape(Rectangle())
                .offset(y: pressed ? 1.4 : 0)
                .opacity(enabled ? 1 : 0.48)
                .onHover { hover = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.1), value: hover)
        }
    }
}

struct HardwareToggle: View {
    @Binding var on: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false

    init(on: Binding<Bool>) { self._on = on }

    var body: some View {
        Button {
            on.toggle()
        } label: {
            ZStack(alignment: on ? .trailing : .leading) {
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: on ? [.black, .coast, .moss.opacity(0.44)] : [.black, Color(hex: 0x343e4a)],
                            startPoint: .top, endPoint: .bottom)
                    )
                    .shadow(color: .moss.opacity(on ? 0.24 : 0), radius: 4)
                    .overlay { if on && enabled { KeyLight(color: .moss) } }
                    .brightness(hover ? 0.11 : 0)
                Circle()
                    .fill(
                        LinearGradient(
                            colors: on
                                ? [.white, .moss, Color(hex: 0x11bfa9)]
                                : [Color(hex: 0x82909a), Color(hex: 0x3f4953), Color(hex: 0x161a21)],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .shadow(color: .black.opacity(0.75), radius: 1.6, y: 1)
                    .shadow(color: .moss.opacity(on ? 0.55 : 0), radius: 3)
                    .frame(width: 15, height: 15)
                    .padding(.horizontal, 2)
            }
            .frame(width: 36, height: 20)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: on)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .opacity(enabled ? 1 : 0.47)
        .accessibilityRepresentation { Toggle("Enabled", isOn: $on) }
    }
}
