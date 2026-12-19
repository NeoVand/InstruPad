import SwiftUI

struct SoundLibrary: View {
    let s: Studio
    @State private var showing = false
    @State private var hovered = false

    var body: some View {
        Button { showing.toggle() } label: {
            HStack(spacing: 10) {
                Text(s.scene.name).font(.system(size: 19, weight: .semibold, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(Color.muted)
            }.frame(width: s.mpe ? 174 : 211, height: 43).foregroundStyle(Color.pearl)
                .background(Color.moss.opacity(showing ? 0.14 : hovered ? 0.075 : 0), in: Capsule())
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hovered = $0 }
            .accessibilityLabel("Sound").accessibilityValue(s.scene.name)
            .help("Browse sounds or save your own three-layer instrument")
            .popover(isPresented: $showing) { SoundLibraryPanel(s: s) }
    }
}

struct SoundLibraryPanel: View {
    let s: Studio
    @State private var group: Int
    @State private var saving = false
    @State private var title = ""
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    private static let original = -1, saved = -2, recent = -3

    init(s: Studio) {
        self.s = s
        let active = SynthBank.collections.firstIndex { $0.sounds.contains { $0.name == s.scene.name } }
        _group = State(initialValue: s.starred ? Self.saved : s.discovery.recent.contains(s.scene)
                       ? Self.recent : active ?? Self.original)
    }

    private var sounds: [Scene] {
        switch group {
        case Self.original: return Scene.originals
        case Self.saved: return s.favorites.reversed()
        case Self.recent: return s.discovery.recent
        default: return SynthBank.collections[group].sounds
        }
    }

    private var sharedPulse: Bool {
        group >= 0 && sounds.allSatisfy { sound in
            sound.layers.contains { layer in
                guard layer.enabled, let design = layer.design else { return false }
                return design.syncMode == .grid && design.depth > 0
            }
        }
    }

    private func category(_ value: Int, _ title: String, _ icon: String) -> some View {
        Button { group = value } label: {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 13)).frame(width: 19)
                Text(title).lineLimit(1).minimumScaleFactor(0.92)
                Spacer(minLength: 0)
            }.padding(.horizontal, 9).frame(height: 30)
                .background(Color.moss.opacity(value == group ? 0.13 : 0), in: RoundedRectangle(cornerRadius: 9))
                .foregroundStyle(value == group ? Color.moss : .pearl).contentShape(Rectangle())
        }.accessibilityLabel(title).accessibilityAddTraits(value == group ? .isSelected : [])
    }

    private func save() {
        guard s.saveNamedSound(title) else { return }
        saving = false
        group = Self.saved
        title = ""
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                if saving {
                    Image(systemName: "heart").foregroundStyle(Color.moss)
                    TextField("New sound name", text: $title).focused($focused).onSubmit(save)
                        .textFieldStyle(.roundedBorder).onAppear { focused = true }
                    if !title.isEmpty && !s.canNameSound(title) {
                        Text(title.count > 32 ? "32 characters max" : "Choose another name")
                            .foregroundStyle(Color.apricot).font(.caption)
                    }
                    Button("Cancel") { saving = false }.keyboardShortcut(.cancelAction)
                    Button("Save", action: save).foregroundStyle(Color.moss).disabled(!s.canNameSound(title))
                } else {
                    Etch("Sounds", 12, 1.4)
                    if sharedPulse {
                        Text("Grid LFOs · \(s.performanceTempo) BPM")
                            .font(.system(size: 12, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundStyle(Color.muted)
                            .accessibilityLabel("Layer LFOs share the beat at \(s.performanceTempo) beats per minute")
                    }
                    Spacer()
                    Button { dismiss(); s.toggleDiscovery() } label: {
                        Label(s.discovering ? "Close Discover" : "Discover", systemImage: "sparkles")
                    }
                    Button { saving = true } label: {
                        Label("Save as…", systemImage: "heart").padding(.horizontal, 12).frame(height: 29)
                            .background(Color.moss.opacity(0.13), in: Capsule()).foregroundStyle(Color.moss)
                    }.help("Save this mix, including all three layer designs")
                }
            }.padding(.horizontal, 6).frame(height: 31)
            Divider()
            HStack(alignment: .top, spacing: 12) {
                VStack(spacing: 2) {
                    ForEach(SynthBank.collections.indices, id: \.self) { i in
                        let bank = SynthBank.collections[i]
                        category(i, bank.title, bank.symbol)
                    }
                    category(Self.original, "Originals", "rectangle.stack")
                    Divider().padding(.vertical, 3)
                    category(Self.saved, "Saved", "heart.fill")
                    category(Self.recent, "Recent", "clock")
                }.frame(width: 160)
                Divider()
                ScrollView {
                    let bank = sounds
                    VStack(spacing: 3) {
                        if bank.isEmpty {
                            Text(group == Self.saved ? "Use Save as… or the heart beside a sound to keep it here."
                                 : "Choose Discover and press Next. Your latest creations appear here.")
                                .foregroundStyle(Color.muted).padding(16).fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(bank.indices, id: \.self) { i in
                            let sound = bank[i]
                            let voices = sound.layers.filter(\.enabled).map(\.name).joined(separator: " · ")
                            ChoiceRow(sound.name, voices, selected: s.scene == sound, compact: bank.count >= 7) {
                                s.select(sound)
                            }.minimumScaleFactor(0.9).help("\(sound.name)\n\(voices)")
                        }
                    }.frame(maxWidth: .infinity, alignment: .topLeading)
                }.id(group).lineLimit(1)
            }
        }.buttonStyle(.plain).font(.system(size: 13, weight: .medium, design: .rounded))
            .foregroundStyle(Color.pearl).padding(13).frame(width: 548, height: 406)
            .background(LinearGradient(colors: [Color(hex: 0x142734), Color.coast], startPoint: .top, endPoint: .bottom))
            .environment(\.colorScheme, .dark)
    }
}
