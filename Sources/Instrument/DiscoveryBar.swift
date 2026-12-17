import SwiftUI

struct DiscoveryBar: View {
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 7) {
                Button {
                    s.toggleDiscovery()
                } label: {
                    HStack(spacing: 8) {
                        SignalLamp(on: s.discovering).frame(width: 10, height: 10)
                        Etch("Discover", 12, 2)
                        KeyMark("I", active: s.discovering)
                    }.contentShape(Rectangle())
                }.help("Switch the preset arrows between factory sounds and Discover    I")
                Spacer(minLength: 0)
                Text("\(s.discovery.count) rated").monospacedDigit()
                    .font(.system(size: 12)).help("Ratings stay on this Mac")
                if s.discovering {
                    Button {
                        s.toggleDiscovery()
                    } label: {
                        Image(systemName: "xmark.circle").font(.system(size: 14))
                    }.accessibilityLabel("Close Discover")
                }
            }
            HStack(spacing: 7) {
                key(
                    s.auditioning ? "stop.fill" : "play.fill", s.auditioning ? "Stop" : "Listen", shortcut: "V",
                    on: s.auditioning
                ) {
                    if !s.discovering { s.toggleDiscovery() }
                    s.audition()
                }.disabled(!s.mayAudition).help("Hear the same phrase on each instrument    V in Discover")
                key("hand.thumbsdown", shortcut: "−", on: s.vote == false) { s.rateSound(false) }.help(
                    "Fewer like this    − in Discover")
                key("hand.thumbsup", shortcut: "=", on: s.vote == true) { s.rateSound(true) }.help(
                    "More like this    = in Discover")
                key("arrow.left") { s.browse(forward: false) }
                    .disabled(!s.canGoBack).help("Previous discovery")
                key("sparkles", "Next") {
                    if !s.discovering { s.toggleDiscovery() }
                    s.browse(forward: true)
                }.disabled(s.timbreBank.isEmpty).help("Generate another instrument with your preferences")
            }
        }
    }

    private func key(
        _ icon: String, _ text: String = "", shortcut: String? = nil, on: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).symbolVariant(on ? .fill : .none)
                if !text.isEmpty { Text(text).font(.system(size: 12, weight: .semibold)) }
                if let shortcut, s.discovering { KeyMark(shortcut, size: 11) }
            }.frame(
                width: text.isEmpty
                    ? (s.discovering && shortcut != nil ? 49 : 37) : (shortcut != nil && s.discovering ? 87 : 68),
                height: 29)
        }.buttonStyle(HardwareKey(lit: on))
    }
}
