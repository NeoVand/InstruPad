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
        guard let window, canTransfer, window.attachedSheet == nil else { return }
        capturing = false
        transferring = true
        Task {
            defer { transferring = false }
            let panel = NSOpenPanel()
            panel.title = "Open Performance"
            panel.allowedContentTypes = [.performance]
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = false
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            do {
                let snapshot = try await Task.detached(priority: .userInitiated) {
                    try PerformanceFile.read(from: url)
                }.value
                guard mayAudition else { throw PerformanceFile.Failure.busy }
                guard window.attachedSheet == nil, window.isVisible else { return }
                let alert = NSAlert()
                let takes = snapshot.takes.count
                let takeText = takes == 0 ? "Setup only" : "\(takes) take" + (takes == 1 ? "" : "s")
                let key = pitchNames[snapshot.map.root] + " " + snapshot.map.scale.rawValue
                alert.messageText = "Open “\(snapshot.scene.name)”?"
                alert.informativeText = "\(key)  ·  \(snapshot.bpm) BPM  ·  \(takeText)\n\n"
                    + "This replaces the current setup and takes and stops playback. "
                    + "Use File → Swap with Previous Performance to switch back before opening another file or quitting."
                alert.addButton(withTitle: "Open Performance")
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
            try restorePerformance(previousPerformance)
        } catch {
            notice = error.localizedDescription
        }
    }
}
