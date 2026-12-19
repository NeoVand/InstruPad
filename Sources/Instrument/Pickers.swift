import SwiftUI

/// The whole visible face owns a native popover, including the arrow and
/// the space around the text. This keeps even the borderless controls easy to hit.
struct PanelPicker<Face: View, Choices: View>: View {
    let name: String
    let value: String
    @ViewBuilder var face: () -> Face
    @ViewBuilder var choices: () -> Choices
    @Environment(\.bank) private var bank
    @State private var presented = false
    @State private var hovering = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            face()
                .background(bank.light.opacity(presented ? 0.14 : hovering ? 0.075 : 0),
                    in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel(name).accessibilityValue(value).help(name)
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.muted).padding(.horizontal, 11).padding(.top, 5)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .vertical) {
                    list.fixedSize(horizontal: false, vertical: true)
                    ScrollView { list }
                }.frame(maxHeight: 398)
            }.frame(width: 282).padding(10)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x142734), Color.coast],
                        startPoint: .top, endPoint: .bottom)
                )
                .consoleBank(bank)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .environment(\.colorScheme, .dark)
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) { choices() }
    }
}

struct ChoiceRow: View {
    let title: String
    let detail: String?
    let selected: Bool
    let symbol: String?
    let steps: [Int]?
    let curve: PressureCurve?
    let shortcut: String?
    let compact: Bool
    let action: () -> Void
    @Environment(\.bank) private var bank
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    init(
        _ title: String, _ detail: String? = nil, selected: Bool = false, symbol: String? = nil,
        steps: [Int]? = nil, curve: PressureCurve? = nil, shortcut: String? = nil, compact: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.selected = selected
        self.symbol = symbol
        self.steps = steps
        self.curve = curve
        self.shortcut = shortcut
        self.compact = compact
        self.action = action
    }

    var body: some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 9) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 15)).frame(width: 21)
                        .foregroundStyle(selected ? bank.light : Color.muted)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .medium, design: .rounded))
                    if let detail {
                        Text(detail).font(.system(size: 12)).foregroundStyle(Color.muted)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let shortcut { KeyMark(shortcut, size: 11) }
                if let curve {
                    Canvas { ctx, size in
                        var line = Path()
                        for i in 0...36 {
                            let x = Double(i) / 36
                            let p = CGPoint(x: size.width * x, y: size.height * (1 - curve.level(x)))
                            if i == 0 { line.move(to: p) } else { line.addLine(to: p) }
                        }
                        ctx.stroke(line, with: .color(selected ? bank.light : Color.muted),
                            style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    }.frame(width: 48, height: 16).accessibilityHidden(true)
                }
                if let steps {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(0..<12, id: \.self) { i in
                            Capsule().frame(width: 4, height: steps.contains(i) ? 13 : 5)
                                .opacity(steps.contains(i) ? 1 : 0.25)
                        }
                    }.accessibilityHidden(true)
                }
                Image(systemName: "checkmark").font(.system(size: 12, weight: .semibold))
                    .opacity(selected ? 1 : 0)
            }.padding(.vertical, compact ? 4 : 7).padding(.horizontal, 11)
                .foregroundStyle(selected ? bank.light : Color.pearl)
                .background(
                    selected ? bank.light.opacity(hovering ? 0.20 : 0.115) : hovering ? Color.keySurface : .clear,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .contentShape(Rectangle()).opacity(enabled ? 1 : 0.45)
        }.buttonStyle(.plain).onHover { hovering = $0 && enabled }
            .accessibilityLabel(title)
            .accessibilityHint(detail ?? "")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

extension TouchProfile {
    var caption: String {
        switch self {
        case .tide: return "Balanced, gently evolving harmonics"
        case .breath: return "Bring out the sound of air"
        case .bow: return "Bring out the friction of a bow"
        case .glass: return "Clear, bright upper partials"
        case .reed: return "A focused, reedy edge"
        }
    }
    var icon: String {
        switch self {
        case .tide: return "water.waves"
        case .breath: return "wind"
        case .bow: return "music.note"
        case .glass: return "sparkles"
        case .reed: return "waveform"
        }
    }
}

extension PitchMode {
    var caption: String {
        switch self {
        case .guided: return "Settle onto nearby scale tones"
        case .glide: return "Slide continuously between lanes"
        case .snap: return "Step directly to each scale tone"
        case .free: return "Move freely across the pitch range"
        case .strum: return "Brush the strings · 1–7 favor chord tones"
        }
    }
}
