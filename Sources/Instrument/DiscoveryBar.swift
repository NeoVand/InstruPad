import SwiftUI

struct DiscoveryBar: View {
    @Bindable var s: Studio
    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                Button {
                    s.toggleDiscovery()
                } label: {
                    HStack(spacing: 8) {
                        SectionTitle(.discover)
                        KeyMark("I", active: s.discovering)
                    }.frame(height: 28).contentShape(Rectangle())
                }.help("Switch the preset arrows between factory sounds and Discover    I")
                Spacer(minLength: 0)
                if s.discovering {
                    Text("\(s.discovery.made) made").monospacedDigit()
                        .font(.system(size: 12)).foregroundStyle(Color.muted)
                    HStack(spacing: 0) {
                        history(forward: false)
                        history(forward: true)
                    }.background(Color.keySurface, in: Capsule())
                    Button {
                        s.toggleDiscovery()
                    } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 15))
                            .frame(width: 24, height: 28).contentShape(Rectangle())
                    }.accessibilityLabel("Close Discover")
                } else {
                    Button { s.toggleDuet() } label: {
                        HStack(spacing: 7) {
                            SectionTitle(.duet, active: s.flow.enabled)
                            KeyMark("8", active: s.flow.enabled)
                        }.frame(height: 28).contentShape(Rectangle())
                    }.help("Adaptive accompaniment    8").accessibilityLabel("Duet accompaniment")
                        .accessibilityValue(s.flow.enabled ? "On" : "Off")
                    Button { s.showingDuet.toggle() } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(s.showingDuet ? Color.moss : Color.muted)
                            .frame(width: 28, height: 28).contentShape(Rectangle())
                    }.help("Duet controls").accessibilityLabel("Duet controls")
                }
            }
            HStack(spacing: 0) {
                key(
                    s.auditioning ? "stop.fill" : "headphones", s.auditioning ? "Stop" : "Listen", shortcut: "V",
                    on: s.auditioning
                ) {
                    if !s.discovering { s.toggleDiscovery() }
                    s.audition()
                }.disabled(!s.mayAudition).help("Hear the same phrase on each instrument    V in Discover")
                Spacer(minLength: 5)
                key("hand.thumbsdown", shortcut: "−", on: s.vote == false) { s.rateSound(false) }
                    .accessibilityLabel(s.vote == false ? "Undo dislike" : "Dislike")
                    .help("Teach Discover to make fewer sounds like this. Press again to undo.    − in Discover")
                Spacer(minLength: 5)
                key("hand.thumbsup", shortcut: "=", on: s.vote == true) { s.rateSound(true) }
                    .accessibilityLabel(s.vote == true ? "Undo like" : "Like")
                    .help("Teach Discover to make more sounds like this. Press again to undo.    = in Discover")
                Spacer(minLength: 5)
                key("sparkles", "Make", shortcut: "⌥→") { s.createDiscovery() }
                    .disabled(s.creatingDiscovery)
                    .accessibilityLabel("Make a new instrument")
                    .help("Create a new synth now using your latest ratings    ⌥→")
            }
            learning
        }
    }

    private func history(forward: Bool) -> some View {
        Button {
            s.browse(forward: forward)
        } label: {
            Image(systemName: forward ? "chevron.forward" : "chevron.backward")
                .font(.system(size: 12, weight: .semibold)).frame(width: 31, height: 28)
        }.buttonStyle(HardwareKey(subtle: true))
            .disabled(forward ? !s.canGoForward : !s.canGoBack)
            .accessibilityLabel(forward ? "Newer sound in history" : "Previous sound in history")
            .help(forward ? "Revisit a newer sound    →" : "Revisit a previous sound    ←")
    }

    private var status: String {
        let model = s.discovery
        if s.creatingDiscovery { return "Preparing touch responses…" }
        let ratings = model.count == 1 ? "1 rating" : "\(model.count) ratings"
        if s.vote != nil { return "Model updated · \(ratings) on this Mac" }
        if let draw = model.latestDraw, model.recent.first == s.scene, draw.ratings == model.count {
            if draw.exploring { return "Exploring new leads · \(s.scene.name)" }
            if draw.ratings == 0 { return "Made \(s.scene.name) · Rate to guide the next" }
            return "Made \(s.scene.name) from \(ratings)"
        }
        return model.count == 0 ? "Rate sounds to train Discover" : "Trained on \(ratings) · On this Mac"
    }

    private var learning: some View {
        PanelPicker(name: "How Discover learns", value: status) {
            HStack(spacing: 7) {
                Image(systemName: s.vote != nil ? "checkmark.circle.fill" : "brain.head.profile")
                    .font(.system(size: 13)).foregroundStyle(Color.moss).frame(width: 19)
                Text(status).font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.86).monospacedDigit()
                Spacer(minLength: 0)
                Image(systemName: "info.circle").font(.system(size: 13))
            }.foregroundStyle(Color.muted).padding(.trailing, 6).frame(height: 22).contentShape(Rectangle())
        } choices: {
            let model = s.discovery
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("\(model.likes) liked", systemImage: "hand.thumbsup.fill").foregroundStyle(Color.moss)
                    Spacer()
                    Label("\(model.count - model.likes) disliked", systemImage: "hand.thumbsdown.fill")
                        .foregroundStyle(Color.apricot)
                }
                Text("Each vote immediately retrains your preference model on this Mac. Vote again to undo. Discover remembers up to 256 ratings. The heart saves a sound separately.")
                Text("Make (⌥→) builds \(Discovery.candidateCount) new combinations of layers, pressure response and effects, then loads one. Every fifth creation explores a different lead.")
                Text("In Discover, ← and → revisit sounds. At the newest sound, → makes another.")
                if let last = model.recent.first, let draw = model.latestDraw {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latest · \(last.name)").foregroundStyle(Color.moss).fontWeight(.semibold)
                        Text(last.layers.map(\.name).joined(separator: " · "))
                        if draw.exploring {
                            Text("Explored beyond recent leads")
                        } else if let parent = draw.inspiration {
                            Text("Variation on \(parent)")
                        } else {
                            Text(draw.ratings == 0 ? "First ideas without ratings" : "Fresh combination ranked by your model")
                        }
                    }
                }
            }.padding(.horizontal, 11).padding(.vertical, 6)
                .foregroundStyle(Color.pearl).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func key(
        _ icon: String, _ text: String = "", shortcut: String? = nil, on: Bool = false, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon).symbolVariant(on ? .fill : .none)
                    .font(.system(size: s.discovering ? 13.5 : 15, weight: .medium))
                if !text.isEmpty { Text(text).font(.system(size: 13, weight: .semibold)) }
                if let shortcut, (s.discovering && !s.live.active) || shortcut == "⌥→" { KeyMark(shortcut, size: 11) }
            }.frame(
                width: text.isEmpty ? 47 : (shortcut == "⌥→" ? 108 : 91),
                height: 35)
        }.buttonStyle(HardwareKey(lit: on))
    }
}
