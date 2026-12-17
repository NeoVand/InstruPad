import SwiftUI

/// A drag retains priority when the pointer crosses another control. On
/// release the control actually under the pointer takes over immediately.
@Observable final class ParameterFeedback {
    struct Reading: Equatable {
        let id: UUID
        let name: String
        let value: Double
        let text: String
        var bank: Bank = .chrome
    }
    private var hover: Reading?
    private var drag: Reading?
    @ObservationIgnored private var candidate: UUID?
    @ObservationIgnored private var pending: Task<Void, Never>?
    var current: Reading? { drag ?? hover }

    /// Wait for a deliberate hover, but read a moving control immediately.
    /// Crossing a bank of knobs should never cycle through all their captions.
    @MainActor func update(_ item: Reading, hovered: Bool, dragging: Bool) {
        if dragging {
            drag = item
        } else if drag?.id == item.id {
            drag = nil
        }
        if hovered {
            candidate = item.id
            pending?.cancel()
            if dragging || hover?.id == item.id {
                hover = item
            } else {
                let dwell = hover == nil ? 190 : 85
                pending = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(dwell))
                    guard !Task.isCancelled, self?.candidate == item.id else { return }
                    self?.hover = item
                }
            }
        } else if candidate == item.id {
            candidate = nil
            pending?.cancel()
            pending = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(130))
                guard !Task.isCancelled, self?.candidate == nil else { return }
                self?.hover = nil
            }
        }
    }

    func preview() {
        hover = Reading(id: UUID(), name: "Feedback", value: 0.72, text: "72%", bank: .effects)
    }
}

struct ParameterFocus: ViewModifier {
    let name: String
    let value: Double
    let reading: String
    let hovered, dragging: Bool
    @Environment(ParameterFeedback.self) private var feedback: ParameterFeedback?
    @State private var id = UUID()
    @Environment(\.bank) private var bank

    @MainActor private func update(hovered: Bool, dragging: Bool) {
        guard let feedback else { return }
        let item = ParameterFeedback.Reading(id: id, name: name, value: value, text: reading, bank: bank)
        feedback.update(item, hovered: hovered, dragging: dragging)
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: hovered) { update(hovered: hovered, dragging: dragging) }
            .onChange(of: dragging) { update(hovered: hovered, dragging: dragging) }
            .onChange(of: value) { if hovered || dragging { update(hovered: hovered, dragging: dragging) } }
            .onDisappear { update(hovered: false, dragging: false) }
    }
}

/// A fixed line of information above the playable glass. Neither a moving
/// cursor nor a value change needs to cover a finger or a note.
struct ParameterDisplay: View {
    let s: Studio
    @Environment(ParameterFeedback.self) private var feedback: ParameterFeedback?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let item = s.capturing ? nil : feedback?.current
        ZStack {
            if let item {
                reading(item).transition(.opacity)
            } else {
                playing.transition(.opacity)
            }
        }
        .padding(.horizontal, 18)
        .fittingPanel(654, 34, maxZoom: 1.10)
        .background {
            LinearGradient(
                colors: [.clear, .black.opacity(0.24), Color.coast.opacity(0.35)],
                startPoint: .top, endPoint: .bottom
            )
            .mask(
                LinearGradient(
                    colors: [.clear, .white, .white, .white, .white, .white, .white, .clear], startPoint: .leading,
                    endPoint: .trailing))
        }
        .overlay(alignment: .bottom) {
            LinearGradient(
                colors: [.clear, Color.moss.opacity(0.28), .clear], startPoint: .leading, endPoint: .trailing
            )
            .frame(height: 1)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.12), value: item != nil)
        .allowsHitTesting(false)
    }

    private var playing: some View {
        HStack(spacing: 0) {
            hint("1–7", "Chords", s.playingKeys.contains(where: { PlayingKeys.chords.contains($0 % 256) }))
            Spacer()
            hint("Space", "Sustain", s.sustain)
            Spacer()
            hint("B", "Hold pitch", s.pitchHeld)
            Spacer()
            hint("Shift", "Bend / accent", s.bendFree)
            Spacer()
            hint("Esc", "Silence", false)
        }.frame(maxWidth: .infinity)
    }

    private func hint(_ key: String, _ text: String, _ active: Bool) -> some View {
        HStack(spacing: 7) {
            KeyMark(key, active: active)
            Text(text).font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(active ? Color.moss : Color(hex: 0xbed0db))
        }.lineLimit(1).fixedSize().accessibilityElement(children: .ignore)
            .accessibilityLabel("\(key), \(text)")
    }

    private func reading(_ item: ParameterFeedback.Reading) -> some View {
        HStack(spacing: 12) {
            Text(item.name).font(.system(size: 15, weight: .semibold))
            Text(item.text).font(.system(size: 16, weight: .semibold, design: .rounded))
                .monospacedDigit().foregroundStyle(item.bank.light)
            Groove(vertical: true).frame(height: 15)
            Text(explanation(item.name)).font(.system(size: 13)).foregroundStyle(Color(hex: 0xc1d6df))
                .minimumScaleFactor(0.84)
            Spacer(minLength: 3)
            rule(item).frame(width: 145, height: 17).accessibilityHidden(true)
        }.lineLimit(1).accessibilityElement(children: .combine)
    }

    private func rule(_ item: ParameterFeedback.Reading) -> some View {
        Canvas { ctx, size in
            let v = unit(item.value)
            let y = size.height / 2
            let zero = item.name.hasSuffix("Pan") ? 0.5 : 0
            for i in 0...40 {
                let x = Double(i) / 40
                let h: CGFloat = i.isMultiple(of: 10) ? 11 : i.isMultiple(of: 5) ? 7 : 4
                let color = x >= min(zero, v) && x <= max(zero, v) ? item.bank.light : Color(hex: 0x4b6879)
                let tick = CGRect(x: x * size.width - 0.6, y: y - h / 2, width: 1.2, height: h)
                ctx.fill(Path(roundedRect: tick, cornerRadius: 0.6), with: .color(color))
            }
            let cursor = CGRect(x: v * size.width - 1.2, y: 0, width: 2.4, height: size.height)
            ctx.fill(Path(roundedRect: cursor, cornerRadius: 1), with: .color(.white))
        }
    }

    private func explanation(_ name: String) -> String {
        switch name {
        case "Echo": return "Level of the delayed repeats"
        case "Feedback": return "How much of each echo feeds the next"
        case "Reverb": return "Balance of room reflections and direct sound"
        case "Compress": return "Reduces the gap between quiet and loud notes"
        case "Drive": return "Adds harmonics as peaks saturate"
        case "Timbre": return "Opens the filter for a brighter sound"
        case "Attack": return "Time for a new note to swell"
        case "Release": return "How long a note lingers after lift"
        case "Vibrato": return "Pitch variation on sustained notes"
        case "Finger vib": return "Pitch range when you rock a fingertip"
        case "LFO depth": return "Strength of the motion oscillator"
        case "Fade": return "How long modulation lasts after motion stops"
        case "Tremolo": return "Volume variation from rhythmic movement"
        case "Neural depth": return "How much your gestures reshape the tone"
        case "Motion": return "Response to fingertip speed"
        case "Hand link": return "Let held notes ring with shared harmonics"
        #if !APP_STORE
        case "Area blend": return "Mixes in the second profile as contact widens"
        #endif
        case "Light": return "Pressure where a quiet note begins to swell"
        case "Sense": return "Response to lighter touches"
        case "Full": return "Pressure needed for full volume"
        case "Bloom": return "Time for a firm press to build intensity"
        case "Body": return "Fundamental and octave at the first click"
        case "Air": return "Upper harmonics at the second click"
        case "Pull": return "Bend range after a deep click and sideways pull"
        case "Master": return "Output level of the whole instrument"
        default: return name.hasSuffix("Pan") ? "Position in the stereo field" : "Level in the mix"
        }
    }
}
