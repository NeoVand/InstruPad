import AppKit
import UniformTypeIdentifiers

extension UTType {
    static let performance = UTType(exportedAs: "music.instrupad.performance", conformingTo: .json)
}

extension Studio {
    var canTransfer: Bool { !transferring && mayAudition && !exporting }

    @MainActor func savePerformance() {
        guard let window, canTransfer, window.attachedSheet == nil else { return }
        capturing = false
        transferring = true
        Task {
            defer { transferring = false }
            let panel = NSSavePanel()
            panel.title = "Save Performance"
            panel.message = "Keep the synths, mix, expression and editable takes in one file."
            panel.allowedContentTypes = [.performance]
            panel.canCreateDirectories = true
            panel.nameFieldStringValue = scene.name.replacingOccurrences(of: "/", with: "–")
                + "." + PerformanceFile.pathExtension
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            do {
                let snapshot = try PerformanceFile(self)
                try await writePerformance(snapshot, to: url)
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    @MainActor func openPerformance() {
        openPerformance(from: .file)
    }

    @MainActor func openSafetyCopy() {
        guard hasSafetyCopy else { return }
        openPerformance(from: .safetyCopy)
    }

    private enum PerformanceSource { case file, safetyCopy }

    @MainActor private func openPerformance(from source: PerformanceSource) {
        guard let window, canTransfer, window.attachedSheet == nil else { return }
        capturing = false
        transferring = true
        Task {
            defer { transferring = false }
            do {
                let snapshot: PerformanceFile
                switch source {
                case .file:
                    let panel = NSOpenPanel()
                    panel.title = "Open Performance"
                    panel.allowedContentTypes = [.performance]
                    panel.allowsMultipleSelection = false
                    panel.canChooseDirectories = false
                    guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
                    snapshot = try await Task.detached(priority: .userInitiated) {
                        try PerformanceFile.read(from: url)
                    }.value
                case .safetyCopy:
                    snapshot = try await readSafetyCopy()
                }
                guard mayAudition else { throw PerformanceFile.Failure.busy }
                guard window.attachedSheet == nil, window.isVisible else { return }
                let alert = NSAlert()
                let takes = snapshot.takes.count
                let takeText = takes == 0 ? "Setup only" : "\(takes) take" + (takes == 1 ? "" : "s")
                let key = pitchNames[snapshot.map.root] + " " + snapshot.map.scale.rawValue
                let safety = source == .safetyCopy
                alert.messageText = safety ? "Open the safety copy of “\(snapshot.scene.name)”?"
                                           : "Open “\(snapshot.scene.name)”?"
                let action = safety ? "Opening the previous saved version" : "Opening this performance"
                alert.informativeText = "\(key)  ·  \(snapshot.bpm) BPM  ·  \(takeText)\n\n"
                    + "\(action) stops playback and replaces your setup and takes.\n\n"
                    + "To switch back, choose File → Swap with Previous Performance before opening another performance or quitting."
                alert.addButton(withTitle: safety ? "Open Safety Copy" : "Open Performance")
                alert.addButton(withTitle: "Cancel")
                guard await alert.beginSheetModal(for: window) == .alertFirstButtonReturn else { return }
                try restorePerformance(snapshot)
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    @MainActor func swapPerformance() {
        guard canTransfer, let previousPerformance else { return }
        do {
            let guide = previousGuide
            try restorePerformance(previousPerformance)
            loop.showPadGuide(for: guide)
        } catch {
            notice = error.localizedDescription
        }
    }
}
