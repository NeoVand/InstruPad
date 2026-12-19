import Foundation
import Darwin

/// Only the old format needs preferences to reconstruct its sound. Keep
/// the two-field decoder narrow so a damaged modern mix can't slip through.
struct LegacyLoop: Decodable {
    let bars: Int
    let takes: [[BeatEvent]]

    private enum Keys: String, CodingKey { case bars, takes, format, version, scene, instruments }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        guard !c.contains(.format), !c.contains(.version), !c.contains(.scene), !c.contains(.instruments)
        else { throw PerformanceFile.Failure.unknown }
        bars = try c.decode(Int.self, forKey: .bars)
        takes = try c.decode([[BeatEvent]].self, forKey: .takes)
        try PerformanceFile.validateTakes(takes, bars: bars)
    }
}

/// All access runs on the studio's serial disk queue. Capture value types
/// on main and leave validation, encoding and file replacement to the queue.
final class SessionStore: @unchecked Sendable {
    let queue = DispatchQueue(label: "music.instrupad.save", qos: .utility)

    struct Opening {
        var music: PerformanceFile?
        var legacy: LegacyLoop?
        var message: String?
        var copyInfo: String?
    }

    private struct Stamp: Equatable {
        let inode: UInt64
        let bytes: Int
        let modified: Date
    }

    private let file: URL
    private let safety: URL
    private var expected: Stamp?
    private var expectedCopy: Stamp?
    private var preserveBadCopy = false
    private var protectedCopy = false
    private var preserveUnreadable = false
    private var blocked: String?
    private var savedRevision: Int?
    private var savedSettings: Studio.Settings?
    private var migration: PerformanceFile?
    private(set) var copyInfo: String?
    private var savedInfo: String?
    private static func describe(_ music: PerformanceFile) -> String {
        let count = music.takes.count
        let label = count == 1 ? "1 take" : "\(count) takes"
        return "\(music.scene.name) · \(music.bpm) BPM · \(label)"
    }
    private(set) var issue: String?

    init(file: URL) {
        self.file = file
        safety = file.deletingPathExtension().appendingPathExtension("previous.loop")
    }

    private enum Failure: LocalizedError {
        case changed, unavailable, protected(String)
        var errorDescription: String? {
            switch self {
            case .changed: return "The session changed on disk. Save this performance separately with ⌘S."
            case .unavailable: return "The session file is unavailable."
            case .protected(let reason): return reason
            }
        }
    }

    private func stamp(_ url: URL) throws -> Stamp? {
        let info: [FileAttributeKey: Any]
        do { info = try FileManager.default.attributesOfItem(atPath: url.path) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        }
        guard info[.type] as? FileAttributeType == .typeRegular,
              let inode = info[.systemFileNumber] as? NSNumber, let size = info[.size] as? NSNumber,
              let modified = info[.modificationDate] as? Date else { throw Failure.unavailable }
        guard size.uint64Value <= PerformanceFile.byteLimit else { throw PerformanceFile.Failure.tooLarge }
        return Stamp(inode: inode.uint64Value, bytes: size.intValue, modified: modified)
    }

    private func bytes(_ url: URL) throws -> Data {
        guard try stamp(url) != nil else { throw Failure.unavailable }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    func readCopy() throws -> PerformanceFile {
        dispatchPrecondition(condition: .onQueue(queue))
        return try PerformanceFile.session(from: bytes(safety))
    }

    func open() -> Opening {
        dispatchPrecondition(condition: .onQueue(queue))
        var result = Opening()
        // A file at the right path isn't necessarily a working backup.
        // Validate one at a time to avoid retaining two large recordings.
        do {
            expectedCopy = try stamp(safety)
            if expectedCopy != nil {
                copyInfo = Self.describe(try readCopy())
            }
        } catch PerformanceFile.Failure.version {
            protectedCopy = true
        } catch {
            if expectedCopy != nil { preserveBadCopy = true }
            else { protectedCopy = true }
        }
        result.copyInfo = copyInfo
        do {
            expected = try stamp(file)
            if expected != nil {
                let data = try bytes(file)
                do {
                    result.music = try PerformanceFile.session(from: data)
                } catch PerformanceFile.Failure.unknown {
                    result.legacy = try PropertyListDecoder().decode(LegacyLoop.self, from: data)
                }
                return result
            }
            if copyInfo == nil {
                if protectedCopy {
                    let warning = "The safety copy is unavailable or needs a different version of InstruPad."
                    blocked = warning
                    result.message = warning + " Use ⌘S to save new work."
                } else if preserveBadCopy {
                    result.message = "The safety copy couldn’t be opened. The original file will be kept."
                }
                return result
            }
        } catch PerformanceFile.Failure.version {
            blocked = "The saved session needs a different version of InstruPad."
        } catch {
            // A directory, inaccessible file or unsupported size must
            // never be mistaken for a vacant slot on the next auto-save.
            if expected != nil {
                preserveUnreadable = true
            } else {
                blocked = error.localizedDescription
            }
        }
        if copyInfo != nil, let recovered = try? readCopy() {
            result.music = recovered
            result.message = "InstruPad opened the safety copy because the latest session couldn’t be read."
        } else {
            copyInfo = nil
            result.copyInfo = nil
            result.message = "The saved session couldn’t be opened. The original file will be kept."
        }
        if let blocked { result.message = blocked + " " + (result.message ?? "") + " Use ⌘S to save new work." }
        return result
    }

    // An older file must be paired with its own settings before the player
    // can switch projects. Only a legacy migration keeps a reference to notes.
    func didOpen(_ opening: Opening, revision: Int, settings: Studio.Settings, music: PerformanceFile) {
        dispatchPrecondition(condition: .onQueue(queue))
        guard expected != nil, opening.message == nil else { return }
        savedRevision = revision
        savedInfo = music.takes.isEmpty ? nil : Self.describe(music)
        if opening.legacy != nil { migration = music }
        else { savedSettings = settings }
    }

    private func preserve(_ url: URL) throws {
        let damaged = file.deletingLastPathComponent().appendingPathComponent("Unreadable-\(UUID()).loop")
        try FileManager.default.copyItem(at: url, to: damaged)
    }

    private func replaceCopy(with data: Data) throws {
        guard !protectedCopy else {
            throw Failure.protected("The safety copy is unavailable or needs a different version. Use ⌘S to save new work.")
        }
        guard try stamp(safety) == expectedCopy else { throw Failure.changed }
        if preserveBadCopy {
            try preserve(safety)
            preserveBadCopy = false
        }
        try data.write(to: safety, options: .atomic)
        expectedCopy = try stamp(safety)
    }

    // Commit the whole song before publishing preferences to older apps.
    // Device choices are deliberately never read from a musical snapshot.
    func save(_ music: PerformanceFile, revision: Int, settings: Studio.Settings, preferences: UserDefaults) {
        dispatchPrecondition(condition: .onQueue(queue))
        do {
            guard savedRevision != revision || settings != savedSettings || issue != nil else { return }
            if let blocked { throw Failure.protected(blocked) }
            let data = try music.sessionData()
            let prefs = try JSONEncoder().encode(settings)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            // Don't evict the last safety copy on a full disk. Write the
            // new performance in this directory before rotating the old one.
            let staged = file.deletingLastPathComponent().appendingPathComponent(".\(UUID()).pending")
            defer { try? FileManager.default.removeItem(at: staged) }
            try data.write(to: staged, options: .withoutOverwriting)
            guard try stamp(file) == expected else { throw Failure.changed }
            if preserveUnreadable {
                try preserve(file)
                preserveUnreadable = false
            }
            // Deleting the last take, overdubbing and replacing a project
            // protect the previous music. Slider moves never evict that copy.
            if let savedInfo, savedRevision != revision || migration != nil {
                let previous = try migration?.sessionData() ?? bytes(file)
                try replaceCopy(with: previous)
                copyInfo = savedInfo
            } else if copyInfo == nil && !music.takes.isEmpty {
                // Protect the very first take even before a second exists.
                try replaceCopy(with: data)
                copyInfo = Self.describe(music)
            }
            guard try stamp(file) == expected else { throw Failure.changed }
            guard rename(staged.path, file.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            expected = try stamp(file)
            migration = nil
            savedInfo = music.takes.isEmpty ? nil : Self.describe(music)
            savedRevision = revision
            savedSettings = settings
            preferences.set(prefs, forKey: "session")
            issue = nil
        } catch {
            issue = error.localizedDescription
        }
    }
}
