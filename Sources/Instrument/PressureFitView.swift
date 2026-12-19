import SwiftUI

/// The graph stays over the playing surface throughout the gesture and A/B.
/// Only the listening buttons and their keyboard equivalents change the sound.
struct PressureFitView: View {
    let s: Studio

    var body: some View {
        if let fit = s.pressureFit {
            GeometryReader { geometry in
                let width = geometry.size.width
                HStack(spacing: width * 0.05) {
                    if fit.phase == .comparing, let fitted = fit.proposed {
                        FitComparison(original: s.pressureCurve, fitted: fitted,
                                      hearingFit: fit.hearingFit, lights: s.lights)
                    } else {
                        GestureTrace(fit: fit)
                    }
                    directions(fit)
                        .frame(width: min(475, max(318, width * 0.44)))
                }
                .padding(.horizontal, width * 0.025).padding(.vertical, 8)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .buttonStyle(.plain).foregroundStyle(Color.pearl)
            }
        }
    }

    private func directions(_ fit: PressureFit) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "touchid").font(.system(size: 17)).foregroundStyle(Color.moss)
                Etch("Pressure fit", 12, 1.2)
                if fit.shared && s.capturing {
                    Text("Shared input").font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.skyBlue).help("All fingers share one pressure reading.")
                }
                Spacer(minLength: 0)
                Button { s.cancelPressureFit() } label: {
                    HStack(spacing: 6) {
                        KeyMark("C", size: 11)
                        Text("Cancel")
                    }.frame(height: 27).contentShape(Rectangle())
                }.accessibilityHint("Press C to leave the original response unchanged")
            }.frame(height: 27)
            Spacer(minLength: 4)
            if fit.phase == .comparing {
                if s.capturing { prompt(fit.message) }
                else { perform("Enter Perform to try both curves") }
                Spacer(minLength: 4)
                HStack(spacing: 8) {
                    listen(false, selected: !fit.hearingFit)
                    listen(true, selected: fit.hearingFit)
                }
                Spacer(minLength: 5)
                HStack(spacing: 8) {
                    Button { s.retryPressureFit() } label: {
                        HStack(spacing: 7) {
                            KeyMark("↓", size: 12)
                            Text("Retry")
                        }.frame(maxWidth: .infinity).frame(height: 31).contentShape(Capsule())
                    }.accessibilityHint("Press Down to measure another gesture")
                    Button { s.keepPressureFit() } label: {
                        HStack(spacing: 7) {
                            Text("⌥C").fontWeight(.bold).accessibilityHidden(true)
                            Text("Keep fitted").fontWeight(.semibold)
                        }.frame(maxWidth: .infinity).frame(height: 31)
                            .foregroundStyle(Color.ink).background(Color.moss.gradient, in: Capsule())
                    }.accessibilityHint("Press Option C to use the fitted curve")
                }
            } else {
                prompt(fit.message)
                    .foregroundStyle(fit.phase == .retry ? Color.apricot : Color.pearl)
                Spacer(minLength: 4)
                Text(guidance(fit))
                    .foregroundStyle(Color.muted)
                    .lineLimit(3).minimumScaleFactor(0.93).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !s.capturing {
                    perform("Enter Perform")
                } else {
                    Label(fit.phase == .retry ? "Ready after lift" : "Use one finger",
                          systemImage: fit.phase == .retry ? "arrow.counterclockwise" : "hand.point.up.left")
                        .foregroundStyle(fit.phase == .retry ? Color.apricot : Color.moss)
                        .frame(height: 27)
                }
            }
        }
    }

    private func guidance(_ fit: PressureFit) -> String {
        if fit.shared && s.capturing {
            return fit.phase == .retry
                ? "Lift, then try again with one finger. Without Force Touch, use C and adjust Sensitivity."
                : "Rest lightly. Press slowly through the first click, hold at a comfortable peak, then lift."
        }
        switch fit.phase {
        case .waiting: return "Start with a light touch. Press gradually to a comfortable peak, hold briefly, then lift."
        case .measuring: return "Keep your finger in place. Aim for the strongest pressure you’d use in a song."
        case .retry: return "Lift all fingers, then start again with one light touch. Measuring restarts automatically."
        case .comparing: return ""
        }
    }

    private func prompt(_ text: String) -> some View {
        Text(text).font(.system(size: 16, weight: .semibold, design: .rounded))
            .lineLimit(2).minimumScaleFactor(0.88)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func perform(_ title: String) -> some View {
        Button { s.performMode() } label: {
            HStack(spacing: 8) {
                KeyMark("Return", active: true, size: 11.5)
                Text(title).fontWeight(.semibold)
            }.frame(height: 29).contentShape(Rectangle())
        }.accessibilityHint("Press Return")
    }

    private func listen(_ fitted: Bool, selected: Bool) -> some View {
        let hue = fitted ? Color.moss : .apricot
        return Button { s.comparePressureFit(fitted) } label: {
            HStack(spacing: 7) {
                KeyMark(fitted ? "→" : "←", size: 12)
                Text(fitted ? "Fitted" : "Original").fontWeight(.semibold)
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 11))
                    .opacity(selected ? 1 : 0).accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity).frame(height: 31)
            .foregroundStyle(hue).background(hue.opacity(selected ? 0.17 : 0.055), in: Capsule())
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(fitted ? "Press Right to hear the fitted response" : "Press Left to hear the original response")
    }
}

private func fitPercent(_ fraction: Double) -> String {
    fraction.formatted(.percent.precision(.fractionLength(0)))
}

/// Time runs left to right. The dashed example disappears as soon as
/// measurements arrive, so a missed press never looks like a good take.
private struct GestureTrace: View {
    let fit: PressureFit
    private var example: Bool { fit.trace.isEmpty }
    private var title: String { example ? "Gesture guide" : fit.phase == .retry ? "Last gesture" : "Your pressure" }
    private var hue: Color { fit.phase == .retry ? .apricot : .moss }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "waveform.path").foregroundStyle(hue)
                Etch(title, 11.5, 1.1)
                Spacer()
                if let value = fit.trace.last {
                    Text("Peak \(fitPercent(fit.trace.max() ?? value))").foregroundStyle(Color.muted)
                    Text(fitPercent(value)).foregroundStyle(hue).frame(minWidth: 36, alignment: .trailing)
                } else {
                    Text("Example").foregroundStyle(Color.muted)
                }
            }.frame(height: 27).monospacedDigit()
            Canvas { ctx, size in
                let chart = FitChart(size: size)
                chart.grid(&ctx)
                var line = Path()
                if example {
                    line.move(to: chart.point(0, 0.13))
                    line.addLine(to: chart.point(0.19, 0.13))
                    line.addCurve(to: chart.point(0.67, 0.88), control1: chart.point(0.39, 0.13),
                                  control2: chart.point(0.48, 0.88))
                    line.addLine(to: chart.point(0.83, 0.88))
                    line.addCurve(to: chart.point(1, 0), control1: chart.point(0.93, 0.88),
                                  control2: chart.point(0.92, 0))
                } else {
                    let count = Double(max(16, fit.trace.count - 1))
                    for (i, pressure) in fit.trace.enumerated() {
                        let p = chart.point(Double(i) / count, pressure)
                        if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                    }
                }
                chart.draw(&ctx, path: line, color: hue, dashed: example)
                if !example, let tip = line.currentPoint { chart.contact(&ctx, at: tip, hue: hue) }
            }
            .accessibilityHidden(true)
            HStack {
                if example {
                    Text("Rest")
                    Spacer()
                    Text("Press")
                    Spacer()
                    Text("Hold")
                    Spacer()
                    Text("Lift")
                } else {
                    Text("First touch")
                    Spacer()
                    Text(fit.phase == .retry ? "Last sample" : "Now")
                }
            }.font(.system(size: 12, weight: .medium, design: .rounded)).foregroundStyle(Color.muted)
        }
    }
}

private struct FitComparison: View {
    let original, fitted: PressureCurve
    let hearingFit: Bool
    let lights: ConsoleLights
    private var audible: PressureCurve { hearingFit ? fitted : original }

    var body: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                Text("Original").foregroundStyle(Color.apricot).fontWeight(hearingFit ? .regular : .bold)
                Text("Fitted").foregroundStyle(Color.moss).fontWeight(hearingFit ? .bold : .regular)
                Spacer(minLength: 0)
                if let input = lights.contacts.max() {
                    Text("\(fitPercent(input)) → \(fitPercent(audible.level(input)))").monospacedDigit()
                        .accessibilityLabel("Pressure \(fitPercent(input)), level \(fitPercent(audible.level(input)))")
                } else {
                    Text("Pressure → level").foregroundStyle(Color.muted)
                }
            }.frame(height: 27)
            Canvas { ctx, size in
                let chart = FitChart(size: size)
                chart.grid(&ctx)
                for selected in [false, true] {
                    let isFit = selected == hearingFit
                    let plot = PressurePlot(curve: isFit ? fitted : original)
                    var path = Path()
                    path.move(to: chart.point(0, 0))
                    for x in plot.samples(width: size.width).dropFirst() {
                        path.addLine(to: chart.point(x, plot.output(x)))
                    }
                    chart.draw(&ctx, path: path, color: isFit ? .moss : .apricot, dashed: !selected)
                }
                for x in [fitted.softPoint, fitted.fullPoint] {
                    let p = chart.point(x, fitted.level(x))
                    var guide = Path()
                    guide.move(to: chart.point(x, 0))
                    guide.addLine(to: p)
                    ctx.stroke(guide, with: .color(.moss.opacity(0.43)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                    ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)),
                               with: .color(.moss), lineWidth: 1.5)
                }
            }
            .overlay {
                let contacts = lights.contacts
                Canvas { ctx, size in
                    let chart = FitChart(size: size)
                    for raw in contacts {
                        chart.contact(&ctx, at: chart.point(raw, audible.level(raw)), hue: hearingFit ? .moss : .apricot)
                    }
                }
            }
            .accessibilityHidden(true)
            HStack {
                measure("Light", fitted.softPoint)
                Spacer()
                measure("Sensitivity", fitted.sensitivity)
                Spacer()
                measure("Full", fitted.fullPoint)
            }.font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
        }
    }

    private func measure(_ title: String, _ value: Double) -> some View {
        HStack(spacing: 4) {
            Text(title).foregroundStyle(Color.muted)
            Text(fitPercent(value)).foregroundStyle(Color.moss)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Trace, transfer curves and live contacts use the same inset coordinates.
private struct FitChart {
    let size: CGSize
    func point(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: 6 + unit(x) * (size.width - 12), y: 6 + (1 - unit(y)) * (size.height - 12))
    }

    func grid(_ ctx: inout GraphicsContext) {
        var dots = Path()
        for row in 0...4 {
            for column in 0...20 {
                let p = point(Double(column) / 20, Double(row) / 4)
                dots.addEllipse(in: CGRect(x: p.x - 0.9, y: p.y - 0.9, width: 1.8, height: 1.8))
            }
        }
        ctx.fill(dots, with: .color(.muted.opacity(0.28)))
    }

    func draw(_ ctx: inout GraphicsContext, path: Path, color: Color, dashed: Bool) {
        guard let last = path.currentPoint else { return }
        var area = path
        area.addLine(to: CGPoint(x: last.x, y: point(0, 0).y))
        area.addLine(to: point(0, 0))
        area.closeSubpath()
        ctx.fill(area, with: .linearGradient(Gradient(colors: [color.opacity(dashed ? 0.12 : 0.34), .clear]),
                                             startPoint: point(0, 1), endPoint: point(0, 0)))
        if !dashed { ctx.stroke(path, with: .color(color.opacity(0.095)), lineWidth: 6) }
        let style = StrokeStyle(lineWidth: dashed ? 1.5 : 2, lineCap: .round, lineJoin: .round,
                                dash: dashed ? [4, 4] : [])
        ctx.stroke(path, with: .color(color.opacity(dashed ? 0.72 : 1)), style: style)
    }

    func contact(_ ctx: inout GraphicsContext, at p: CGPoint, hue: Color) {
        let glow = Path(ellipseIn: CGRect(x: p.x - 13, y: p.y - 13, width: 26, height: 26))
        ctx.fill(glow, with: .radialGradient(Gradient(colors: [hue, .clear]), center: p,
                                            startRadius: 0, endRadius: 13))
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.white))
    }
}
