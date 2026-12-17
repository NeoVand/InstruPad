import SwiftUI

extension Color {
    init(hex: Int) {
        self.init(
            .sRGB, red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255,
            blue: Double(hex & 255) / 255, opacity: 1)
    }
    static let ink = Color(hex: 0x070f15)
    static let moss = Color(hex: 0x68f6dc)
    static let coast = Color(hex: 0x0b202a)
    static let pearl = Color(hex: 0xe1edf3)
    static let sunlight = Color(hex: 0xffcf77)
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
            .shadow(color: .black.opacity(0.85), radius: 1, y: 0.8)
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
        Circle()
            .fill(
                RadialGradient(
                    colors: on ? [.white, hue, bank.gem] : [Color(hex: 0x657686), Color(hex: 0x21303c), .ink],
                    center: UnitPoint(x: 0.40, y: 0.27), startRadius: 0, endRadius: 8)
            )
            .padding(1)
            .shadow(color: on ? hue.opacity(0.95) : .clear, radius: 4)
            .background(Circle().fill(.black.opacity(0.78)).shadow(color: .white.opacity(0.15), radius: 0, y: 1))
            .shadow(color: on ? hue.opacity(0.47) : .clear, radius: 8)
            .accessibilityHidden(true)
    }
}

extension View {
    func cleanMenu() -> some View {
        self.menuStyle(.borderlessButton).menuIndicator(.hidden)
            .fixedSize().foregroundStyle(Color.pearl).tint(Color.pearl)
    }
}
