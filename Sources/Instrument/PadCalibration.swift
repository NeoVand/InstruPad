import SwiftUI

struct PadCalibration: View {
    @Bindable var s: Studio
    let fit: CGFloat
    @AppStorage("padWidthMM") private var width = 0.0
    @AppStorage("padHeightMM") private var height = 0.0
    @AppStorage("displayWidthMM") private var display = 0.0
    @AppStorage("padCornerRadiusMM") private var corner = 0.0
    @AppStorage("padOffsetMM") private var offset = 0.0
    @Environment(\.dismiss) private var dismiss
    @State private var edits: [String: String] = [:]
    @State private var invalid: Set<String> = []

    private var automatic: Bool { width == 0 && height == 0 && display == 0 && offset == 0 && corner == 0 }

    var body: some View {
        let pad = s.padGeometry
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Trackpad alignment").font(.system(size: 19, weight: .semibold))
                Spacer()
                Etch(automatic ? (pad.autoDetected ? "Auto" : "Estimate") : "Custom", 10)
            }
            ruler(length: pad.offset(pointsForMM: 50, displayWidthMM: display))
            Text("Check the 50 mm scale with a ruler. Adjust the display width until the marks line up.")
                .font(.callout).foregroundStyle(Color.pearl.opacity(0.74)).fixedSize(horizontal: false, vertical: true)
            measurement("Display width", $display, pad.displayWidthMM, 60...5000, step: 1)
            Groove()
            measurement("Trackpad width", $width, pad.widthMM, 20...500)
            measurement("Trackpad height", $height, pad.heightMM, 20...500)
            measurement("Corner radius", $corner, PadGeometry.defaultCornerMM, 1...20, step: 0.25)
            measurement("Center offset", $offset, 0, -500...500)
            Text("Corner radius starts as an estimate. Use a negative offset to move left, positive to move right.")
                .fixedSize(horizontal: false, vertical: true)
                .font(.caption).foregroundStyle(Color.pearl.opacity(0.74))
            if fit < 1 {
                Label("This window fits \(Int(floor(fit * 100)))% of actual size. Enlarge it or enter full screen for more space.", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.callout.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }
            Groove()
            HStack {
                Button("Reset to Auto") {
                    edits.removeAll()
                    invalid.removeAll()
                    width = 0
                    height = 0
                    display = 0
                    offset = 0
                    corner = 0
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction).disabled(!invalid.isEmpty)
            }
        }
        .buttonStyle(.automatic)
        .controlSize(.regular)
        .foregroundStyle(Color.pearl)
        .frame(width: 324)
        .padding(20)
        .background(LinearGradient(colors: [Color(hex: 0x182835), Color(hex: 0x10171e)], startPoint: .top, endPoint: .bottom))
        .environment(\.colorScheme, .dark)
    }

    private func measurement(
        _ label: String, _ value: Binding<Double>, _ detected: CGFloat,
        _ bounds: ClosedRange<Double>, step: Double = 0.5
    ) -> some View {
        let current = value.wrappedValue == 0 ? Double(detected) : value.wrappedValue
        let entry = Binding<String> {
            edits[label] ?? current.formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
        } set: { text in
            edits[label] = text
            let input = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
            guard let number = Double(input.isEmpty ? "0" : input), number == 0 || bounds.contains(number) else {
                invalid.insert(label)
                return
            }
            invalid.remove(label)
            value.wrappedValue = number
        }
        return HStack(spacing: 7) {
            Text(label).font(.body.weight(.medium))
            Spacer()
            TextField("Auto", text: entry)
                .multilineTextAlignment(.trailing).monospacedDigit().frame(width: 80)
                .accessibilityLabel("\(label) in millimeters")
                .overlay { if invalid.contains(label) { RoundedRectangle(cornerRadius: 5).stroke(.red) } }
                .help("Enter \(Int(bounds.lowerBound)) to \(Int(bounds.upperBound)) mm or clear to reset.")
            Text("mm").font(.caption.weight(.medium)).foregroundStyle(Color.pearl.opacity(0.7))
            Stepper(label, value: Binding(get: { current }, set: {
                edits[label] = nil
                invalid.remove(label)
                value.wrappedValue = $0
            }), in: bounds, step: step).labelsHidden()
        }
    }

    /// Keep the reference at true display scale even when the instrument is
    /// fitted to a small window. Scroll oversized rulers instead of shrinking.
    private func ruler(length: CGFloat) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Canvas { context, size in
                let start = (size.width - length) / 2
                for mm in 0...50 {
                    let x = start + length * CGFloat(mm) / 50
                    let major = mm % 10 == 0
                    let end = mm == 0 || mm == 50
                    let height: CGFloat = major ? 17 : (mm % 5 == 0 ? 12 : 7)
                    var tick = Path()
                    tick.move(to: CGPoint(x: x, y: 9))
                    tick.addLine(to: CGPoint(x: x, y: 9 + height))
                    context.stroke(tick, with: .color(end ? .moss : .white.opacity(major ? 0.95 : 0.55)), lineWidth: major ? 1.5 : 0.8)
                    if end || (major && length >= 120) {
                        let label = Text("\(mm)").font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(end ? .moss : .white)
                        context.draw(label, at: CGPoint(x: x, y: 39))
                    }
                }
            }
            .frame(width: max(324, length + 36), height: 55)
        }
        .frame(height: 55)
        .background(LinearGradient(colors: [.ink, .coast], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("50 millimeter reference ruler")
    }
}
