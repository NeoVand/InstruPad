import SwiftUI

/// The expanded curve fits inside the expression panel without displacing the playing surface.
struct PressurePanel: View {
    @Bindable var s: Studio
    @State private var preview = 0.5
    private var curve: PressureCurve { s.pressureCurve }
    private var after: AftertouchCurve? { s.editingAftertouch ? s.neural.aftertouch : nil }
    private let sky = Color(hex: 0xb5d5e6)
    private let amber = Bank.pressure.light
    #if APP_STORE
    private let aftertouchLabel = "FORCE TOUCH"
    private let aftertouchTip = "Press past the first click to shape one note. Lower Start for a lighter response."
    #else
    private let aftertouchLabel = "PER NOTE"
    private let aftertouchTip = "Hold a chord. Press into one note to change its tone. Lower Start for a lighter response."
    #endif

    var body: some View {
        GeometryReader { g in
            let pad = g.size.width * 0.03
            let gap = g.size.width * 0.05
            let width = g.size.width - 2 * pad - gap
            let compact = g.size.height < 192 || g.size.width < 825
            HStack(spacing: gap) {
                trace
                controls(compact: compact)
                    .frame(width: min(540, max(307, width * 0.46)))
            }
            .padding(.horizontal, pad)
            .padding(.top, compact ? 7 : 12)
            .padding(.bottom, compact ? 15 : 22)
            .font(.system(size: compact ? 12 : 13, weight: .medium, design: .rounded))
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .contentShape(Rectangle())
        }
    }

    private var trace: some View {
        let curve = curve
        return Group {
            // The protected level may diverge from the raw pressure while
            // rocking. Show what reached the synth, keeping raw input for Q/W.
            let touches = s.lights.contacts
            let dominant = touches.max { $0.input < $1.input }
            let input = dominant?.input ?? preview
            let level = after.map { $0.amount(input) } ?? curve.level(input)
            let output = (after == nil ? dominant?.level : dominant?.aftertouch) ?? level
            VStack(spacing: 5) {
                HStack(spacing: 6) {
                    ForEach([false, true], id: \.self) { second in
                        Button {
                            s.editingAftertouch = second
                            s.calibrationHint = nil
                        } label: {
                            Text(second ? "Aftertouch" : "Level")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(s.editingAftertouch == second ? Color.moss : sky)
                                .padding(.horizontal, 5).frame(height: 26)
                                .background {
                                    if s.editingAftertouch == second {
                                        Capsule().fill(Color.moss.opacity(0.12))
                                    }
                                }.contentShape(Rectangle())
                        }.accessibilityAddTraits(s.editingAftertouch == second ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    Text(touches.isEmpty ? "Preview" : "Input").foregroundStyle(sky)
                    Text(percent(input))
                    Image(systemName: "arrow.right").font(.system(size: 10)).foregroundStyle(sky)
                    Text(percent(output)).foregroundStyle(Color.moss)
                    if after == nil {
                        Text(output > 0 ? String(format: "%.1f dB", 20 * log10(output)) : "−∞ dB")
                            .frame(minWidth: 52, alignment: .trailing).foregroundStyle(.white.opacity(0.8))
                    }
                }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.90).frame(height: 26)
                GeometryReader { g in
                    ZStack {
                        PressureTrace(curve: curve, after: after)
                        PressurePoints(lights: s.lights, preview: (input, output), aftertouch: after != nil)
                    }
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0).onChanged {
                            guard !s.capturing else { return }
                            preview = unit($0.location.x / max(1, g.size.width))
                        }
                    )
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(after == nil ? "Pressure to level" : "Pressure to aftertouch")
                    .accessibilityValue("\(percent(input)) to \(percent(output))")
                }
                HStack {
                    Text("0%")
                    Spacer()
                    Text("50%")
                    Spacer()
                    Text("100%")
                }.font(.system(size: 11, weight: .medium)).monospacedDigit().foregroundStyle(sky.opacity(0.84))
            }
        }
    }

    private func controls(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: compact ? 10 : 18) {
                if after != nil {
                    Text(aftertouchLabel).tracking(1).font(.system(size: 11, weight: .semibold)).foregroundStyle(sky)
                    Button("Reset") { s.neural.aftertouch = AftertouchCurve() }
                        .foregroundStyle(amber).disabled(s.capturing)
                        .accessibilityLabel("Reset aftertouch")
                } else if s.capturing {
                    Text(curve.name).foregroundStyle(amber).fontWeight(.semibold)
                    Text("0   Reset").foregroundStyle(sky)
                } else {
                    ForEach(PressureCurve.presets, id: \.0) { name, preset in
                        Button {
                            s.pressureCurve = preset
                            s.calibrationHint = nil
                        } label: {
                            HStack(spacing: 4) {
                                Text(name).fontWeight(.semibold)
                                if preset == .gentle { KeyMark("0", size: 11) }
                            }.foregroundStyle(preset == curve ? amber : .white.opacity(0.82))
                                .frame(height: 26).contentShape(Rectangle())
                                .shadow(color: amber.opacity(preset == curve ? 0.65 : 0), radius: 6)
                        }.accessibilityAddTraits(preset == curve ? .isSelected : [])
                    }
                }
                Spacer(minLength: 0)
                Button {
                    s.togglePressure()
                } label: {
                    HStack(spacing: 9) {
                        Text("C").foregroundStyle(sky)
                        Image(systemName: "xmark").font(.system(size: 12, weight: .semibold))
                    }.frame(height: 26).contentShape(Rectangle())
                }.help("Close pressure curve    C").accessibilityLabel("Close pressure curve")
            }.lineLimit(1).frame(height: 26)
            Spacer(minLength: 3)
            if after != nil {
                fader("Start", "", $s.neural.aftertouch.start)
                Spacer(minLength: 0)
                fader("Peak", "", $s.neural.aftertouch.peak)
                Spacer(minLength: 0)
                fader("Depth", "", $s.neural.aftertouch.depth)
            } else {
                fader("Light touch", "Q", Binding(get: { curve.softPoint }, set: { s.pressureCurve.setLight($0) }))
                Spacer(minLength: 0)
                fader("Full pressure", "W", Binding(get: { curve.fullPoint }, set: { s.pressureCurve.setFull($0) }))
                Spacer(minLength: 0)
                fader("Sensitivity", "[ ]", $s.pressureCurve.sensitivity)
            }
            Spacer(minLength: 3)
            Text(
                after != nil
                    ? aftertouchTip
                    : s.calibrationHint
                        ?? (s.capturing
                            ? "Rest one finger lightly and tap Q. Then press firmly and tap W."
                            : "Drag across the curve to preview levels. Press Return to calibrate with Q and W.")
            )
            .font(.system(size: compact ? 11.5 : 12.5, weight: .regular))
            .lineLimit(2, reservesSpace: true).foregroundStyle(sky)
        }
    }

    private func fader(_ name: String, _ key: String, _ binding: Binding<Double>) -> some View {
        HStack(spacing: 10) {
            if !key.isEmpty { KeyMark(key, size: 11).frame(width: 22, alignment: .leading) }
            Text(name).frame(width: 86, alignment: .leading)
            GeometryReader { g in
                let width = g.size.width
                let marker = width * binding.wrappedValue
                ZStack(alignment: .leading) {
                    Capsule().fill(.black.opacity(0.6)).frame(height: 4)
                        .shadow(color: .white.opacity(0.13), radius: 0, y: 1)
                    Capsule().fill(
                        LinearGradient(
                            colors: [Color(hex: 0x956345), amber],
                            startPoint: .leading, endPoint: .trailing)
                    ).frame(width: marker, height: 2.5)
                        .shadow(color: amber.opacity(0.43), radius: 3)
                    Circle().fill(
                        RadialGradient(
                            colors: [.white, amber, Color(hex: 0x945128)],
                            center: UnitPoint(x: 0.37, y: 0.25), startRadius: 0, endRadius: 8)
                    ).frame(width: 10, height: 10).offset(x: marker - 5)
                        .shadow(color: amber.opacity(0.62), radius: 4)
                }
                .frame(maxHeight: .infinity).contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0).onChanged {
                        guard !s.capturing else { return }
                        s.calibrationHint = nil
                        binding.wrappedValue = unit($0.location.x / max(width, 1))
                    }
                )
            }
            Text(percent(binding.wrappedValue)).monospacedDigit().foregroundStyle(amber)
                .frame(width: 38, alignment: .trailing)
        }
        .frame(height: 25)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(percent(binding.wrappedValue))
        .accessibilityAdjustableAction { direction in
            binding.wrappedValue = unit(binding.wrappedValue + (direction == .increment ? 0.01 : -0.01))
        }
    }

    private func percent(_ value: Double) -> String { "\(Int((value * 100).rounded()))%" }
}

/// The compact and expanded curves share the same sample positions. Keep
/// the contact layer separate so the contours stay still during a gesture.
struct PressurePoints: View {
    let lights: ConsoleLights
    var preview: (input: Double, level: Double)? = nil
    var aftertouch = false

    var body: some View {
        let touches = lights.contacts
        Canvas { ctx, size in
            func mark(_ input: Double, _ level: Double) {
                let p = CGPoint(x: input * size.width, y: (1 - level) * size.height)
                if preview != nil {
                    var guides = Path()
                    guides.move(to: CGPoint(x: p.x, y: size.height))
                    guides.addLine(to: p)
                    guides.addLine(to: CGPoint(x: 0, y: p.y))
                    ctx.stroke(guides, with: .color(.moss.opacity(0.47)), lineWidth: 0.8)
                }
                pressureLight(&ctx, at: p, tint: .moss, size: 4)
            }
            if touches.isEmpty, let preview {
                mark(preview.input, preview.level)
            } else {
                for touch in touches { mark(touch.input, aftertouch ? touch.aftertouch : touch.level) }
            }
        }.allowsHitTesting(false)
    }
}

private func pressureLight(_ ctx: inout GraphicsContext, at p: CGPoint, tint: Color, size: Double) {
    let radius = size * 4.4
    let bounds = CGRect(x: p.x - radius, y: p.y - radius, width: 2 * radius, height: 2 * radius)
    ctx.fill(
        Path(bounds),
        with: .radialGradient(
            Gradient(stops: [
                .init(color: .white, location: 0), .init(color: .white, location: 0.09),
                .init(color: tint, location: 0.20), .init(color: tint.opacity(0.32), location: 0.32),
                .init(color: .clear, location: 1),
            ]),
            center: p, startRadius: 0, endRadius: radius))
}

struct PressureTrace: View {
    let curve: PressureCurve
    var after: AftertouchCurve? = nil
    var body: some View {
        Canvas { ctx, size in
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: size.width * x, y: size.height * (1 - y))
            }
            let cyan = Color(hex: 0x57e7ff)
            let amber = Bank.pressure.light
            let anchors = after.map { [$0.start, $0.peak] } ?? [curve.softPoint, curve.fullPoint]
            func output(_ x: Double) -> Double { after?.amount(x) ?? curve.level(x) }
            // A floating scale leaves the curve readable at every sensitivity.
            var scale = Path()
            for i in 0...20 {
                let x = Double(i) / 20
                scale.move(to: point(x, 0))
                scale.addLine(to: point(x, i % 5 == 0 ? 0.12 : 0.04))
            }
            ctx.stroke(scale, with: .color(.white.opacity(0.34)), lineWidth: 0.8)
            var guides = Path()
            for x in anchors {
                guides.move(to: point(x, 0))
                guides.addLine(to: point(x, 1))
            }
            ctx.stroke(
                guides, with: .color(amber.opacity(0.35)),
                style: StrokeStyle(lineWidth: 0.75, dash: [1, 4]))

            let count = max(96, Int(size.width))
            let levels = (0...count).map { output(Double($0) / Double(count)) }
            let highlight = GraphicsContext.Shading.linearGradient(
                Gradient(colors: [cyan, Color(hex: 0xcdffff), .white, amber]),
                startPoint: point(0, 0), endPoint: point(1, 1))
            var top = Path()
            top.move(to: point(0, 0))
            for i in 1...count {
                top.addLine(to: point(Double(i) / Double(count), levels[i]))
            }
            var fill = top
            fill.addLine(to: point(1, 0))
            fill.closeSubpath()
            ctx.fill(
                fill,
                with: .linearGradient(
                    Gradient(colors: [amber.opacity(0.36), cyan.opacity(0.15), cyan.opacity(0.02)]),
                    startPoint: point(0, 1), endPoint: point(0, 0)))
            // The bright leading edge is always the exact transfer function.
            // Finer lines below it tilt into the shadow like a folded ribbon.
            for j in 1...11 {
                let t = Double(j) / 12
                var line = Path()
                line.move(to: point(0, 0))
                for i in 1...count {
                    let x = Double(i) / Double(count)
                    let y = levels[i] * exp(-t * (0.48 + 1.7 * t + 0.4 * cos(11 * x - 5 * t)))
                    line.addLine(to: point(x, y))
                }
                ctx.opacity = 0.32 * (1 - t)
                ctx.stroke(line, with: highlight, lineWidth: 0.6)
            }
            ctx.opacity = 0.06
            ctx.stroke(top, with: highlight, lineWidth: 9)
            ctx.opacity = 0.13
            ctx.stroke(top, with: highlight, lineWidth: 4)
            ctx.opacity = 1
            ctx.stroke(top, with: highlight, lineWidth: 1.5)
            for x in anchors {
                pressureLight(&ctx, at: point(x, output(x)), tint: amber, size: 3.2)
            }
        }
    }
}
