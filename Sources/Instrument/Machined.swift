import SwiftUI

/// The specular highlights are fixed. Only the pointer, rim and the
/// reflection of the signal change as a parameter moves.
private struct Lens: View {
    let tint: Color
    let intensity: Double

    var body: some View {
        Circle().fill(LinearGradient(
            stops: [
                .init(color: Color(hex: 0x8798a8), location: 0),
                .init(color: Color(hex: 0x364653), location: 0.10),
                .init(color: Color(hex: 0x182535), location: 0.28),
                .init(color: Color(hex: 0x081420), location: 0.51),
                .init(color: Color(hex: 0x111f30), location: 0.70),
                .init(color: Color(hex: 0x030d18), location: 1),
            ], startPoint: UnitPoint(x: 0.24, y: 0), endPoint: UnitPoint(x: 0.76, y: 1)))
            .overlay {
                Circle().fill(EllipticalGradient(
                    colors: [tint.opacity(0.47 + intensity * 0.45), tint.opacity(0.18 + intensity * 0.3), .clear],
                    center: UnitPoint(x: 0.50, y: 0.95), startRadiusFraction: 0, endRadiusFraction: 0.35))
                    .rotationEffect(.degrees(-24))
                Circle().fill(LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.47), location: 0),
                        .init(color: .white.opacity(0.10), location: 0.1),
                        .init(color: .clear, location: 0.34),
                        .init(color: .clear, location: 0.85),
                        .init(color: tint.opacity(0.45), location: 1)
                    ], startPoint: .top, endPoint: .bottom))
                    .rotationEffect(.degrees(-29))
                Circle().inset(by: 0.55).stroke(
                    LinearGradient(colors: [.white.opacity(0.42), .clear, .black.opacity(0.45), tint.opacity(0.47)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                Circle().trim(from: 0.577, to: 0.685).stroke(
                    .white.opacity(0.46), style: .init(lineWidth: 1.2, lineCap: .round)).scaleEffect(0.81)
            }
            .shadow(color: .black.opacity(0.36), radius: 2.4, y: 2)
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
        case (.pressure, "Air"): return .iris
        case (.pressure, "Body"): return .apricot
        case (.effects, "Echo"), (.effects, "Feedback"): return .skyBlue
        default: return bank.light
        }
    }

    var body: some View {
        let light = tint
        let angle = Angle.degrees(225 + level * 270)
        let timbre = bank == .sound && label == "Timbre"
        let diameter = size * 0.74
        ZStack {
            if timbre { timbreCrown }
            ReactiveLight(source: .dial(label)) { strength in
                Lens(tint: light, intensity: active ? 1 : strength)
            }.frame(width: diameter, height: diameter)
            Canvas { ctx, _ in
                ctx.translateBy(x: size / 2, y: size / 2)
                drawScale(&ctx, light: light)
            }
            if let expression {
                ExpressionFace(dial: expression, setting: level, reading: active)
            } else {
                Capsule()
                    .fill(active ? Color.white : light)
                    .frame(width: max(1.8, size * 0.032), height: size * 0.184)
                    .shadow(color: light.opacity(active ? 0.90 : 0.35), radius: size * 0.04)
                    .offset(y: -size * 0.247)
                    .rotationEffect(angle)
            }
            Circle().fill(light).overlay(Circle().fill(Color.white.opacity(0.76)).scaleEffect(0.47))
                .frame(width: max(3.2, size * 0.063), height: max(3.2, size * 0.063))
                .shadow(color: light, radius: active ? 5 : 2.4)
                .offset(y: -size * 0.433).rotationEffect(angle)
        }
        .frame(width: size, height: size)
    }

    private func drawScale(_ ctx: inout GraphicsContext, light: Color) {
        let width = max(1.85, min(3, size * 0.032))
        func arc(_ from: Double, _ to: Double) -> Path {
            var path = Path()
            path.addArc(center: .zero, radius: size * 0.433,
                startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
            return path
        }
        ctx.stroke(arc(135, 405), with: .color(Color.muted.opacity(0.30)),
            style: StrokeStyle(lineWidth: width * 0.65, lineCap: .round))
        let start = label == "Pan" ? 270.0 : 135.0
        let end = 135 + 270 * level
        if start != end {
            ctx.stroke(arc(min(start, end), max(start, end)), with: .color(light.opacity(active ? 1 : 0.94)),
                style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
    }

    private var timbreCrown: some View {
        Canvas { ctx, _ in
            ctx.translateBy(x: size / 2, y: size / 2)
            for line in 0..<10 {
                var path = Path()
                for i in 0...128 {
                    let a = Double(i) * .pi / 64
                    let wave = cos(7 * a + 4 * level + Double(line) * 0.29)
                    let r = size * (0.44 + 0.066 * wave)
                    let p = CGPoint(x: r * cos(a), y: r * sin(a))
                    if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
                }
                ctx.stroke(path, with: .color(Color.apricot.opacity(0.34)), lineWidth: 0.76)
            }
        }
    }
}

private enum LiveName: EnvironmentKey {
    static let defaultValue: String? = nil
}
extension EnvironmentValues {
    var liveName: String? {
        get { self[LiveName.self] }
        set { self[LiveName.self] = newValue }
    }
}

struct MetalKnob: View {
    @Environment(\.liveName) private var liveName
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
        let showValue = hover || dragging || liveName == fullName
        let foreground = showValue ? bank.light : (expression == nil ? Color.muted : .pearl)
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
                    .tracking(dragging ? 0.1 : (expression != nil ? 1.25 : 0.60))
                    .font(.system(size: expression != nil ? 12 : (size >= 54 ? 11.5 : 11), weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.80)
                    .foregroundStyle(foreground)
                if let shortcut = ["Light": "Q", "Full": "W", "Sense": "[ ]", "Fill": "− ="][label],
                    label != "Fill" || liveName == nil {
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
    @Environment(\.liveName) private var liveName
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
            let thumb = max(23, min(30, height * 0.215))
            let margin = thumb * 0.5
            let span = max(1, height - thumb)
            let offset = (0.5 - unit(value)) * span
            ZStack {
                Canvas { ctx, _ in
                    for i in 0...10 {
                        let y = margin + span * CGFloat(i) / 10
                        let dot = CGRect(x: 7, y: y - 1, width: 2, height: 2)
                        ctx.fill(Path(ellipseIn: dot), with: .color(Color.muted.opacity(i.isMultiple(of: 5) ? 0.72 : 0.34)))
                    }
                }
                Capsule().fill(Color.muted.opacity(0.18))
                    .overlay(alignment: .bottom) {
                        ReactiveLight(source: .bank) { strength in
                            Capsule().fill(bank.light)
                                .overlay(Capsule().fill(.white.opacity(strength * 0.40)))
                                .shadow(color: bank.light.opacity(0.45 * strength), radius: 3)
                        }.frame(height: max(0, height * 0.5 - offset))
                    }.frame(width: 3.2)
                Lens(tint: bank.light, intensity: liveName == label ? 1 : 0.18)
                    .overlay {
                        Capsule().fill(bank.light)
                            .shadow(color: bank.light.opacity(0.65), radius: 2.4)
                            .frame(width: thumb * 0.72, height: 2.2)
                    }
                    .frame(width: thumb, height: thumb).offset(y: offset)
            }
            .modifier(FaderDrag(value: $value, reset: reset, span: span, margin: margin, label: label))
        }
        .frame(width: 50)
        .frame(minHeight: 90, maxHeight: 210)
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
    let subtle: Bool

    init(lit: Bool = false, subtle: Bool = false) {
        self.lit = lit
        self.subtle = subtle
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KeyFinish(lit: lit, subtle: subtle, pressed: configuration.isPressed))
    }

    private struct KeyFinish: ViewModifier {
        let lit, subtle, pressed: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.bank) private var bank
        @State private var hover = false

        func body(content: Content) -> some View {
            let tint: Color = bank == .neural ? .apricot : (bank == .sound ? .moss : bank.light)
            let highlight = enabled && (hover || pressed)
            return content
                .foregroundStyle(lit ? tint : Color.pearl)
                .background {
                    Capsule().fill(lit ? tint.opacity(0.15) : (subtle ? Color.clear : Color.keySurface))
                        .overlay(Capsule().fill(Color.white.opacity(highlight ? (pressed ? 0.13 : 0.065) : 0)))
                        .overlay { if lit && enabled { KeyLight(color: tint).opacity(0.38) } }
                }
                .contentShape(Rectangle())
                .scaleEffect(pressed && !reduceMotion ? 0.965 : 1)
                .opacity(enabled ? 1 : 0.48)
                .onHover { hover = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: hover)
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
                Capsule().fill(on ? Color.moss : Color.ink)
                    .overlay(Capsule().strokeBorder(Color.muted.opacity(on ? 0 : 0.29), lineWidth: 1))
                    .overlay { if on && enabled { KeyLight(color: .white).opacity(0.31) } }
                    .brightness(hover ? 0.095 : 0)
                Circle().fill(on ? Color.ink : Color.muted)
                    .frame(width: 12, height: 12).padding(.horizontal, 3)
            }
            .frame(width: 35, height: 18)
            .frame(height: 24)
            .contentShape(Rectangle())
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: on)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .opacity(enabled ? 1 : 0.47)
        .accessibilityRepresentation { Toggle("Enabled", isOn: $on) }
    }
}
