import SwiftUI

/// One visible button owns the full label, bezel and arrow. Don't place an
/// almost transparent Menu over a drawing. It can disappear from hit testing.
struct PanelPicker<Face: View, Choices: View>: View {
    let name: String
    let value: String
    @ViewBuilder var face: () -> Face
    @ViewBuilder var choices: () -> Choices
    @State private var presented = false
    @State private var hovering = false

    var body: some View {
        Button {
            presented.toggle()
        } label: {
            face()
                .brightness(presented || hovering ? 0.13 : 0)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel(name).accessibilityValue(value).help(name)
        .popover(isPresented: $presented) {
            VStack(alignment: .leading, spacing: 8) {
                Text(name).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary).padding(.horizontal, 10).padding(.top, 4)
                ViewThatFits(in: .vertical) {
                    list.fixedSize(horizontal: false, vertical: true)
                    ScrollView { list }
                }.frame(maxHeight: 398)
            }.frame(width: 262).padding(10)
                .background(
                    LinearGradient(
                        colors: [Color(hex: 0x162834), Color(hex: 0x0c151d)],
                        startPoint: .top, endPoint: .bottom)
                )
                .consoleBank(.chrome)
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
    let action: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    init(
        _ title: String, _ detail: String? = nil, selected: Bool = false, symbol: String? = nil,
        steps: [Int]? = nil, action: @escaping () -> Void
    ) {
        self.title = title
        self.detail = detail
        self.selected = selected
        self.symbol = symbol
        self.steps = steps
        self.action = action
    }

    var body: some View {
        Button {
            dismiss()
            action()
        } label: {
            HStack(spacing: 9) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 16)).frame(width: 22)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .medium))
                    if let detail {
                        Text(detail).font(.system(size: 11)).opacity(0.84)
                    }
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let steps {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(0..<12, id: \.self) { i in
                            Capsule().frame(width: 4, height: steps.contains(i) ? 13 : 5)
                                .opacity(steps.contains(i) ? 1 : 0.25)
                        }
                    }.accessibilityHidden(true)
                }
                Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).opacity(selected ? 1 : 0)
            }.padding(.vertical, 6).padding(.horizontal, 10)
                .foregroundStyle(hovering ? Color.white : Color.pearl)
                .background(
                    hovering ? Color(hex: 0x176472) : Color.cyan.opacity(selected ? 0.14 : 0),
                    in: RoundedRectangle(cornerRadius: 8)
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
        }
    }
}
