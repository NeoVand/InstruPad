import SwiftUI

struct MIDIClockMenu: View {
    let s: Studio
    private var clock: MIDIClock { s.midiClock }

    var body: some View {
        Menu {
            choice("Off", .off)
            Menu("Send clock to") {
                choice("Virtual output · InstruPad Clock", .send(.virtual))
                ForEach(clock.outputs) { port in choice(port.title, .send(port)) }
            }
            Menu("Follow clock from") {
                choice("Virtual input · InstruPad Clock", .follow(.virtual))
                ForEach(clock.inputs) { port in choice(port.title, .follow(port)) }
            }
            Divider()
            Button("Refresh MIDI ports") { clock.scan() }
            if clock.route != .off {
                Text(clock.status)
            }
        } label: {
            Label("MIDI clock · \(title)", systemImage: "metronome")
        }
        .onAppear { clock.scan() }
    }

    private var title: String {
        switch clock.route {
        case .off: return "Off"
        case .send(let port): return "Send to \(port.title)"
        case .follow(let port): return "Follow \(port.title)"
        }
    }

    private func choice(_ title: String, _ route: ClockRoute) -> some View {
        Button {
            clock.select(route, transport: s.loop.transport)
        } label: {
            if clock.route == route { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }
}
