import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension Studio {
    /// No MIDI device or permission is needed. Capture one immutable mix
    /// before the save sheet so the diagram and file always describe the
    /// same performance, even when playback crosses a loop boundary.
    @MainActor func exportMIDI() {
        guard let window, canTransfer, loop.count > 0, window.attachedSheet == nil else { return }
        capturing = false
        transferring = true
        let snapshot = midiExport()
        let name = scene.name.replacingOccurrences(of: "/", with: "–")
        Task {
            defer { transferring = false }
            do {
                let plan = try await Task.detached(priority: .userInitiated) { try snapshot.prepare() }.value
                guard window.isVisible, window.attachedSheet == nil else { return }
                let choice = MIDISelection(route: snapshot.score.route)
                let panel = NSSavePanel()
                panel.title = "Export MIDI"
                panel.prompt = "Export"
                panel.allowedContentTypes = [.midi]
                panel.canCreateDirectories = true
                panel.nameFieldStringValue = choice.filename(name)
                let accessory = MIDIExportPanel(plan: plan, selection: choice) { [weak panel] previous in
                    guard let panel, let filename = choice.rename(panel.nameFieldStringValue, scene: name,
                                                                  from: previous) else { return }
                    panel.nameFieldStringValue = filename
                }
                let view = NSHostingView(rootView: accessory)
                let size = view.fittingSize
                view.sizingOptions = []
                view.frame = NSRect(origin: .zero, size: size)
                panel.accessoryView = view
                guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
                let mode = choice.format, route = choice.route, selected = choice.included(in: plan)
                try await Task.detached(priority: .userInitiated) {
                    try plan.selecting(selected).data(mode, route: route).write(to: url, options: .atomic)
                }.value
            } catch {
                notice = error.localizedDescription
            }
        }
    }
}

@Observable final class MIDISelection {
    var format = MIDIFormat.tracks
    var route: MPERoute

    private var excluded = Set<MIDITracks.Role>()

    init(route: MPERoute) { self.route = route }

    func included(in plan: MIDIPlan) -> Set<MIDITracks.Role> {
        Set(plan.roles).subtracting(excluded).filter { format != .mpe || $0 != .drums }
    }

    func toggle(_ role: MIDITracks.Role, in plan: MIDIPlan) {
        guard plan.roles.contains(role), format != .mpe || role != .drums else { return }
        let current = included(in: plan)
        if current.contains(role) {
            if current.count > 1 { excluded.insert(role) }
        } else {
            excluded.remove(role)
        }
    }

    func filename(_ name: String) -> String { name + " – " + format.rawValue + ".mid" }

    /// Finder may hide the extension. Leave any user-supplied name alone.
    func rename(_ current: String, scene: String, from previous: MIDIFormat) -> String? {
        let prior = scene + " – " + previous.rawValue
        guard current == prior || current == prior + ".mid" else { return nil }
        return filename(scene)
    }
}

/// A preview inside the native save sheet. The CC74 choice belongs to
/// this file only. It never reconfigures a player's live controller.
struct MIDIExportPanel: View {
    let plan: MIDIPlan
    @Bindable var selection: MIDISelection
    var formatChanged: (MIDIFormat) -> Void = { _ in }
    private var expressive: Bool { selection.format == .mpe }

    var body: some View {
        let included = selection.included(in: plan)
        let pitched = included.contains { $0 != .drums }
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                option(.tracks, symbol: "music.note.list")
                option(.mpe, symbol: "waveform.path").disabled(!pitched)
                Spacer(minLength: 0)
                Text("\(plan.beats / 4) " + (plan.beats == 4 ? "bar" : "bars") + "  ·  \(plan.bpm) BPM")
                    .foregroundStyle(Color.muted).monospacedDigit()
            }
            MIDIChart(plan: plan, expressive: expressive, route: selection.route, included: included)
                .frame(height: 61).background(Color.ink.opacity(0.63), in: RoundedRectangle(cornerRadius: 9))
            if plan.roles.count > 1 {
                HStack(spacing: 4) {
                    ForEach(plan.roles, id: \.self) { role in
                        let on = included.contains(role)
                        let disabled = expressive && role == .drums
                        let last = on && included.count == 1
                        Button { selection.toggle(role, in: plan) } label: {
                            HStack(spacing: 4) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 11, weight: .medium))
                                Text(role.rawValue).fontWeight(.semibold)
                            }
                            .font(.system(size: 12, design: .rounded))
                            .foregroundStyle(on ? role.tint : Color.muted)
                            .frame(maxWidth: .infinity, minHeight: 24)
                            .background(on ? role.tint.opacity(0.10) : .clear, in: Capsule())
                            .contentShape(Capsule())
                        }.buttonStyle(RoleToggleStyle()).disabled(last || disabled)
                            .opacity(disabled ? 0.5 : 1)
                            .accessibilityLabel("Include \(role.rawValue)")
                            .accessibilityValue(on ? "On" : "Off")
                            .help(disabled ? "Choose Tracks to include drums" :
                                      last ? "Include another part before removing this one" : "Include this part in the file")
                    }
                }
            }
            if expressive {
                HStack(spacing: 6) {
                    Text("Send to CC74").foregroundStyle(Color.muted)
                    Menu {
                        ForEach(MPERoute.allCases, id: \.self) { route in
                            Button { selection.route = route } label: {
                                if route == selection.route { Label(route.rawValue, systemImage: "checkmark") }
                                else { Text(route.rawValue) }
                            }
                        }
                    } label: { Text(selection.route.rawValue) }
                        .fixedSize(horizontal: false, vertical: true)
                        .menuStyle(.borderlessButton).frame(width: 120)
                        .padding(.horizontal, 11).frame(height: 24).background(Color.keySurface, in: Capsule())
                        .accessibilityLabel("CC74 source").accessibilityValue(selection.route.rawValue)
                    Spacer(minLength: 0)
                    Text("Bend ±48").foregroundStyle(Color.moss)
                }.frame(height: 24)
                Text(plan.drums ? "One MPE zone with bends and pressure. Drums stay out."
                     : "One MPE zone with individual bends and pressure.")
                    .foregroundStyle(Color.muted)
            } else {
                HStack {
                    let count = plan.parts.filter { included.contains($0.role) }.count
                    Text("\(count) " + (count == 1 ? "editable track" : "editable tracks"))
                        .foregroundStyle(Color.moss).fontWeight(.semibold)
                    Spacer()
                    if included.contains(.drums) { Text("Drums on channel 10").foregroundStyle(Color.muted) }
                }.frame(height: 24)
                Text(!pitched ? "Include a pitched part to use MPE."
                     : "Notes by take and part. Choose sounds in your music app.")
                    .foregroundStyle(Color.muted)
            }
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .lineLimit(1).minimumScaleFactor(0.84).foregroundStyle(Color.pearl)
        .frame(width: 382).padding(14)
        .background(LinearGradient(colors: [Color(hex: 0x17323f), .coast], startPoint: .topLeading,
                                   endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 16))
        .consoleBank(.mixer).environment(\.colorScheme, .dark).padding(.vertical, 6)
    }

    private func option(_ format: MIDIFormat, symbol: String) -> some View {
        let selected = selection.format == format
        return Button {
            let previous = selection.format
            guard previous != format else { return }
            selection.format = format
            formatChanged(previous)
        } label: {
            Label(format.rawValue, systemImage: symbol)
                .fontWeight(.semibold).padding(.horizontal, 13).frame(height: 28)
        }
        .buttonStyle(HardwareKey(lit: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The last selected part stays lit: it still goes into the file even
/// though the button cannot remove it and produce an empty export.
private struct RoleToggleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.72 : 1)
    }
}

private extension MIDITracks.Role {
    var tint: Color {
        switch self {
        case .melody: return .moss
        case .chords: return .skyBlue
        case .arp: return .sunlight
        case .duet: return .iris
        case .drums: return .apricot
        }
    }
}

private struct MIDIChart: View {
    let plan: MIDIPlan
    let expressive: Bool
    let route: MPERoute
    let included: Set<MIDITracks.Role>

    var body: some View {
        Canvas { context, size in
            let step = size.width / Double(plan.beats * MIDIWriter.ppq)
            for i in 0..<plan.beats where i % 4 == 0 {
                let x = step * Double(MIDIWriter.ppq * i)
                context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)),
                             with: .color(.muted.opacity(0.24)))
            }
            if expressive {
                let notes = plan.notes.filter { included.contains(.init($0.hit)) }
                var low = 160.0, high = 0.0
                for note in notes {
                    low = min(low, note.hit.soundingPitch)
                    high = max(high, note.hit.soundingPitch)
                    for move in note.moves {
                        low = min(low, move.hit.soundingPitch)
                        high = max(high, move.hit.soundingPitch)
                    }
                }
                for note in notes {
                    func point(_ tick: Int, _ hit: Hit) -> (CGPoint, Double) {
                        let y = 0.5 + (0.5 * (low + high) - hit.soundingPitch) / max(12, high - low)
                        let pressure = hit.mpeExpression(route: route).pressure
                        return (CGPoint(x: Double(tick) * step, y: 3 + (size.height - 6) * y), 0.6 + 2.3 * pressure)
                    }
                    let first = point(note.start, note.hit)
                    var curve = [first], last = first
                    for move in note.moves {
                        if Double(move.tick) * step - last.0.x < 0.45 { continue }
                        last = point(move.tick, move.hit)
                        curve.append(last)
                    }
                    curve.append((CGPoint(x: max(first.0.x + 2, Double(note.end) * step),
                                          y: last.0.y), last.1))
                    var ribbon = Path()
                    ribbon.move(to: first.0)
                    for (p, width) in curve { ribbon.addLine(to: CGPoint(x: p.x, y: p.y - width)) }
                    for (p, width) in curve.reversed() { ribbon.addLine(to: CGPoint(x: p.x, y: p.y + width)) }
                    ribbon.closeSubpath()
                    context.fill(ribbon, with: .color(MIDITracks.Role(note.hit).tint.opacity(0.84)))
                }
            } else {
                let parts = plan.parts.filter { included.contains($0.role) }
                let band = size.height / Double(max(1, parts.count))
                for (index, part) in parts.enumerated() {
                    let pitches = part.notes.map { Double($0.pitch) }
                    let low = pitches.min() ?? 0, high = pitches.max() ?? 0
                    let thickness = min(3.3, max(1.1, band * 0.19))
                    for key in part.notes {
                        let height = (0.5 * (low + high) - Double(key.pitch)) / max(7, high - low)
                        let y = (Double(index) + 0.5) * band + max(0, band - thickness - 2) * height
                        let rect = CGRect(x: step * Double(key.start), y: y - thickness / 2,
                                          width: max(2, step * Double(key.end - key.start) - 1), height: thickness)
                        let strength = 0.55 + 0.45 * Double(key.velocity) / 127
                        context.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                                     with: .color(part.role.tint.opacity(strength)))
                    }
                }
            }
        }
        .clipped().padding(.horizontal, 8).padding(.vertical, 4)
        .accessibilityLabel(expressive ? "Pitch and pressure of the played notes" : "Notes by take and part")
    }
}
