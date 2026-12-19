import Foundation

extension Studio {
    /// Keep full-screen fingers in the hand engine when the performer
    /// reaches for the mixer. The same shortcut opens the popover in Controls.
    func toggleTakeMixer() {
        guard loop.count > 0 else { return }
        cancelPressureFit()
        if capturing {
            if live.active && live.section == .loop { live.active = false }
            else { live.focusTakes() }
        } else {
            showingTakeMixer.toggle()
        }
    }

    var liveTakeIndex: Int? {
        guard !loop.instruments.isEmpty else { return nil }
        let last = loop.instruments.count - 1
        return min(last, max(0, live.takeCursor ?? last))
    }

    var liveTakeTitle: String {
        liveTakeIndex.map { "Take \($0 + 1)" } ?? "Loop"
    }
}

extension LiveControls.Parameter {
    static var takeParameters: [Self] {
        func strip(_ title: String, repeatKey: Bool = false, playerOnly: Bool = false,
                   read: @escaping (TakeMix) -> (String, Double),
                   change: @escaping (inout TakeMix, Int) -> Void) -> Self {
            Self(name: title, allowsRepeat: repeatKey) { s in
                guard let i = s.liveTakeIndex else { return ("No takes", 0) }
                if playerOnly && !s.loop.playerTakes.contains(i) { return ("Duet", 0) }
                return read(s.loop.instruments[i].mix)
            } adjust: { s, delta in
                guard let i = s.liveTakeIndex, !playerOnly || s.loop.playerTakes.contains(i) else { return }
                var mix = s.loop.instruments[i].mix
                change(&mix, delta)
                s.loop.setTakeMix(mix, at: i)
            }
        }
        func state(_ on: Bool) -> (String, Double) { on ? ("On", 1) : ("Off", 0) }

        return [
            Self(name: "Select") { s in
                guard let i = s.liveTakeIndex else { return ("No takes", 0) }
                let count = s.loop.instruments.count
                return ("\(i + 1) / \(count)", Double(i + 1) / Double(count))
            } adjust: { s, delta in
                guard let i = s.liveTakeIndex else { return }
                let count = s.loop.instruments.count
                s.live.takeCursor = (i + delta + count) % count
            },
            strip("Level", repeatKey: true, read: { ("\(Int(($0.level * 100).rounded()))%", $0.level) }) {
                $0.level = unit((($0.level * 100).rounded() + 5 * Double($1)) / 100)
            },
            strip("Mute", read: { state($0.muted) }) {
                $0.muted = $1 > 0
                if $0.muted { $0.solo = false }
            },
            strip("Solo", read: { state($0.solo) }) {
                $0.solo = $1 > 0
                if $0.solo { $0.muted = false }
            },
            strip("Pin", playerOnly: true, read: { state($0.pinned) }) { $0.pinned = $1 > 0 },
            // No copying effects or global controls into the loop. Use
            // whichever stack is under the hands, or undo that assignment.
            Self(name: "Use live layers", allowsRepeat: false) { s in
                guard let i = s.liveTakeIndex else { return ("No takes", 0) }
                guard s.loop.playerTakes.contains(i) else { return ("Duet", 0) }
                let sound = s.loop.instruments[i]
                return sound.isOriginal ? ("Recorded", 0) : ("Assigned", 1)
            } adjust: { s, delta in
                guard let i = s.liveTakeIndex, s.loop.playerTakes.contains(i) else { return }
                s.loop.setTakeScene(delta > 0 ? s.scene : nil, at: i)
            },
        ]
    }
}
