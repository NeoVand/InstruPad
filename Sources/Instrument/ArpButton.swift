import SwiftUI

struct ArpButton: View {
    @Bindable var s: Studio
    @State private var presented = false

    var body: some View {
        HStack(spacing: 0) {
            Button {
                s.arp.enabled.toggle()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chart.bar.fill")
                    Etch("Arp", 11, 0.9)
                }.frame(width: 60, height: 30)
            }
            .buttonStyle(HardwareKey(lit: s.arp.enabled, subtle: true))
            .accessibilityLabel("Arpeggiator").accessibilityValue(s.arp.enabled ? "On" : "Off")
            .help("Arpeggiator    ⌥A\n" + s.arp.source.hint)
            Button {
                presented.toggle()
            } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 30)
            }
            .buttonStyle(HardwareKey(lit: presented, subtle: true))
            .accessibilityLabel("Arpeggiator settings")
            .help("Edit input, pattern, rate, gate and Hold")
            .popover(isPresented: $presented) { ArpPanel(s: s) }
        }
        .background(Color.keySurface, in: Capsule())
        .consoleBank(.sound)
    }
}

struct ArpPanel: View {
    @Bindable var s: Studio

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HardwareToggle(on: $s.arp.enabled).accessibilityLabel("Arpeggiator")
                Etch("Arpeggiator", 12, 1.2)
                KeyMark("⌥A", active: s.arp.enabled)
                Spacer()
                Text("\(s.performanceTempo) BPM").foregroundStyle(Color.moss).monospacedDigit()
            }
            chart
            HStack(spacing: 2) {
                ForEach(ArpSource.allCases, id: \.self) { source in
                    Button {
                        s.arp.source = source
                    } label: {
                        Text(source.rawValue).frame(maxWidth: .infinity).frame(height: 28)
                    }
                    .buttonStyle(HardwareKey(lit: s.arp.source == source, subtle: true))
                    .accessibilityAddTraits(s.arp.source == source ? .isSelected : [])
                    .help(source.hint)
                }
            }.background(Color.keySurface, in: Capsule())
            Text(s.arp.source.hint).font(.system(size: 12)).foregroundStyle(Color.muted)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                selector("Pattern", $s.arp.pattern)
                selector("Style", $s.arp.style)
                selector("Rate", $s.arp.rate)
            }
            HStack(spacing: 4) {
                Text("Octaves").frame(width: 65, alignment: .leading)
                ForEach(1...4, id: \.self) { n in
                    Button {
                        s.arp.octaves = n
                    } label: {
                        Text("\(n)").frame(width: 30, height: 27)
                    }
                    .buttonStyle(HardwareKey(lit: s.arp.octaves == n, subtle: true))
                    .accessibilityLabel("\(n) octave range")
                    .accessibilityAddTraits(s.arp.octaves == n ? .isSelected : [])
                }
                Spacer()
                Text("Hold")
                HardwareToggle(on: $s.arp.hold).accessibilityLabel("Hold pattern")
                    .help("Keep playing after release. A new grip replaces the old one. Esc clears it.")
            }
            if s.arp.source.includesPad {
                HStack(spacing: 7) {
                    HardwareToggle(on: $s.arp.harmonize).accessibilityLabel("Single touch harmony")
                    Text("Single touch harmony")
                    Spacer()
                    Text("Uses current scale").font(.system(size: 12)).foregroundStyle(Color.muted)
                }.help("One touch adds two harmonies. Play two or more fingers to choose every note.")
            }
            Groove()
            control("Gate", $s.arp.gate, in: 0.08...1).help("Length of each note within its step")
            control("Swing", $s.arp.swing, locked: s.arp.rate.triplet)
                .help("Delay alternate steps. Triplet rates stay evenly spaced.")
            control("Spread", $s.arp.spread).help("Alternate between left and right around each layer’s pan")
            control("Glide", $s.arp.glide).help("Slide from the previous pitch for part of each step")
        }
        .frame(width: 350).padding(16)
        .background(LinearGradient(colors: [Color(hex: 0x142734), .coast], startPoint: .top, endPoint: .bottom))
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .consoleBank(.sound).tint(.moss).buttonStyle(.plain)
        .environment(\.colorScheme, .dark)
    }

    private func selector<T>(_ name: String, _ value: Binding<T>) -> some View
    where T: CaseIterable & RawRepresentable & Hashable, T.RawValue == String {
        VStack(alignment: .leading, spacing: 4) {
            Etch(name, 10, 0.9).foregroundStyle(Color.muted).padding(.leading, 8)
            Menu {
                ForEach(Array(T.allCases), id: \.self) { item in
                    Button {
                        value.wrappedValue = item
                    } label: {
                        if value.wrappedValue == item { Label(item.rawValue, systemImage: "checkmark") }
                        else { Text(item.rawValue) }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Text(value.wrappedValue.rawValue).lineLimit(1).minimumScaleFactor(0.85)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
                }.frame(height: 28).padding(.horizontal, 8).background(Color.keySurface, in: Capsule())
            }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel(name).accessibilityValue(value.wrappedValue.rawValue)
        }.frame(maxWidth: .infinity)
    }

    private func control(_ name: String, _ value: Binding<Double>, in range: ClosedRange<Double> = 0...1,
                         locked: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(name).frame(width: 57, alignment: .leading)
            Slider(value: value, in: range).controlSize(.small).accessibilityLabel(name)
            Text(locked ? "Triplet" : value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                .monospacedDigit().foregroundStyle(Color.muted).frame(width: 47, alignment: .trailing)
        }.disabled(locked).opacity(locked ? 0.6 : 1)
    }

    /// Show the instrument's active voicing, including the current random
    /// permutation. A reference chord previews edits while idle.
    private var chart: some View {
        let settings = s.arp
        let preview = settings.cycle([52, 48, 55]).map(\.pitch)
        return TimelineView(.animation(minimumInterval: 1 / 30, paused: !settings.enabled)) { _ in
            let notes = s.arpScore.isEmpty ? preview : s.arpScore
            let low = notes.min() ?? 0, high = notes.max() ?? 1
            let step = s.arpStep
            let start = ((step ?? 0) / 16) * 16
            let sounding = s.arpVoice != nil
            Canvas { ctx, size in
                let unit = size.width / 16
                for i in 0..<16 {
                    let pitch = notes[(start + i) % notes.count]
                    let level = (pitch - low) / max(1, high - low)
                    let offset = i.isMultiple(of: 2) ? 0 : settings.shuffle
                    let span = i.isMultiple(of: 2) ? 1 + settings.shuffle : 1 - settings.shuffle
                    let y = (size.height - 6) * (1 - level)
                    let rect = CGRect(x: (Double(i) + offset) * unit, y: y,
                                      width: max(2, (unit * span - 2) * settings.gate), height: 5)
                    let active = sounding && step == start + i
                    let tint: Color = active ? .sunlight : (i.isMultiple(of: 4) ? .pearl : .moss)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: 2.5),
                             with: .color(tint.opacity(active ? 1 : 0.53 + 0.4 * level)))
                }
            }
        }
        .frame(height: 48).padding(10).glassDisplay(12)
        .accessibilityElement().accessibilityLabel("Arpeggio pattern")
    }
}
