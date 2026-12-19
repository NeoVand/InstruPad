import SwiftUI

/// The continuous blue-black surface has one soft light source above
/// the expression controls and a hint of reflected water near the mixer.
struct Chassis: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [0x0c1b26, 0x0d1b26, 0x0b1822, 0x0b1a24].map(Color.init(hex:)),
                startPoint: .top, endPoint: .bottom)
            EllipticalGradient(
                colors: [Color(hex: 0x335972).opacity(0.23), .clear],
                center: UnitPoint(x: 0.34, y: 0.15), startRadiusFraction: 0, endRadiusFraction: 0.41)
            EllipticalGradient(
                colors: [Color.iris.opacity(0.043), .clear],
                center: UnitPoint(x: 0.74, y: 0.14), startRadiusFraction: 0, endRadiusFraction: 0.35)
            EllipticalGradient(
                colors: [Color.moss.opacity(0.055), .clear],
                center: UnitPoint(x: 0.79, y: 1.03), startRadiusFraction: 0, endRadiusFraction: 0.35)
        }.drawingGroup(opaque: true).allowsHitTesting(false)
    }
}

/// Reflected light falls off across the deck, without a visible panel edge.
struct Spill: View {
    @Environment(\.bank) private var bank
    var body: some View {
        ReactiveLight(source: .bank) { intensity in
            EllipticalGradient(
                colors: [bank.gem.opacity(0.012 + intensity * 0.065), .clear],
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
        background(Color.black.opacity(0.20), in: RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

struct Selector<Choices: View>: View {
    let name: String
    let value: String
    var glass = false
    var width: CGFloat?
    var trailing = false
    @ViewBuilder var choices: () -> Choices
    var body: some View {
        PanelPicker(name: name, value: value) {
            HStack(spacing: glass ? 9 : 6) {
                Text(value).font(.system(size: 14, weight: .medium, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.79)
                if width != nil && !trailing { Spacer(minLength: 0) }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.muted).accessibilityHidden(true)
            }
            .padding(.horizontal, width != nil ? 8 : (glass ? 5 : 9))
            .frame(minWidth: width == nil ? 44 : nil, minHeight: 29)
            .frame(width: width, alignment: trailing ? .trailing : .center)
            .foregroundStyle(Color.pearl)
            .background(glass ? Color.clear : .keySurface, in: Capsule())
            .contentShape(Rectangle())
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
