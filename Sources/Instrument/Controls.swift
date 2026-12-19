import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(
            .sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let ink = Color(hex: 0x061722)
    static let coast = Color(hex: 0x0b1a24)
    static let pearl = Color(hex: 0xeff5ff)
    static let muted = Color(hex: 0xb0c4d7)
    static let moss = Color(hex: 0x68e7d5)
    static let skyBlue = Color(hex: 0x83d5fa)
    static let apricot = Color(hex: 0xffb57a)
    static let iris = Color(hex: 0xb9a7ff)
    static let sunlight = Color(hex: 0xffbd84)
    static let keySurface = Color(hex: 0xbad6ef).opacity(0.075)
}

struct Etch: View {
    let text: String
    var size: CGFloat = 11
    var spacing: CGFloat = 1.8
    init(_ text: String, _ size: CGFloat = 11, _ spacing: CGFloat = 1.8) {
        self.text = text
        self.size = size
        self.spacing = spacing
    }
    var body: some View {
        Text(text.uppercased()).font(.system(size: size, weight: .semibold))
            .tracking(spacing).lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Consistent SF Symbols at the same optical size, including the alternate
/// Duet view. Reuse symbols for actions only when they share a meaning.
enum ConsoleSection: String, CaseIterable {
    case motion = "Motion LFO", sound = "Sound", discover = "Discover", duet = "Duet", loop = "Loop"
    case pressure = "Pressure", effects = "Effects", mixer = "Mixer"
    case arpeggio = "Arpeggio", layerA = "Layer A", layerB = "Layer B", layerC = "Layer C"

    var symbol: String {
        switch self {
        case .motion: return "waveform.path.ecg"
        case .sound: return "waveform"
        case .discover: return "safari"
        case .duet: return "music.quarternote.3"
        case .loop: return "repeat"
        case .pressure: return "touchid"
        case .effects: return "slider.horizontal.3"
        case .mixer: return "slider.vertical.3"
        case .arpeggio: return "pianokeys"
        case .layerA: return "a.circle"
        case .layerB: return "b.circle"
        case .layerC: return "c.circle"
        }
    }
}

struct SectionTitle: View {
    let section: ConsoleSection
    let active: Bool

    init(_ section: ConsoleSection, active: Bool = true) {
        self.section = section
        self.active = active
    }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: section.symbol).font(.system(size: 16, weight: .medium))
                .frame(width: 19, height: 20).foregroundStyle(active ? Color.moss : .muted).accessibilityHidden(true)
            Etch(section.rawValue, 13, 1.6).foregroundStyle(Color.pearl)
        }
    }
}

struct Groove: View {
    var vertical = false
    var body: some View {
        LinearGradient(
            colors: [.clear, .white.opacity(0.12), .clear],
            startPoint: vertical ? .top : .leading, endPoint: vertical ? .bottom : .trailing
        )
        .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
        .allowsHitTesting(false)
    }
}

struct SignalLamp: View {
    let on: Bool
    @Environment(\.bank) private var bank
    var body: some View {
        let hue = bank.light
        Circle().fill(on ? hue : Color(hex: 0x374b5a))
            .overlay { if on { Circle().fill(.white.opacity(0.72)).scaleEffect(0.39) } }
            .padding(1.55)
            .shadow(color: on ? hue.opacity(0.70) : .clear, radius: 3)
            .shadow(color: on ? hue.opacity(0.38) : .clear, radius: 7)
            .accessibilityHidden(true)
    }
}

extension View {
    func cleanMenu() -> some View {
        self.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .fixedSize().foregroundStyle(Color.pearl).tint(Color.pearl)
    }
}

/// The same three targets on the whole instrument and every layer.
/// The center is a one-click return to the original register.
struct OctaveControl: View {
    let name: String
    @Binding var octave: Int
    let tint: Color

    static func text(_ value: Int) -> String {
        value > 0 ? "+\(value)" : value < 0 ? "−\(abs(value))" : "0"
    }

    var body: some View {
        HStack(spacing: 0) {
            step(-1)
            Button { octave = 0 } label: {
                Text(Self.text(octave)).monospacedDigit()
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(octave == 0 ? Color.pearl : tint)
                    .frame(width: 37, height: 25).contentShape(Rectangle())
            }.accessibilityLabel("\(name) octave")
                .accessibilityValue(Self.text(octave)).help("Return \(name) to its original octave")
            step(1)
        }
        .background((octave == 0 ? Color.muted : tint).opacity(0.09), in: Capsule())
    }

    private func step(_ direction: Int) -> some View {
        let label = direction < 0 ? "Down" : "Up"
        return Button { octave = max(-2, min(2, octave + direction)) } label: {
            Image(systemName: direction < 0 ? "minus" : "plus")
                .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 32, height: 25).contentShape(Capsule())
        }.buttonStyle(HardwareKey(subtle: true))
            .disabled(octave == direction * 2)
            .accessibilityLabel("\(name), \(label) one octave").help("\(label) one octave")
    }
}
