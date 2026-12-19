import Foundation
import Resonator
import XCTest

@testable import Instrument

/// Exercise the real arranger, monitor, transport and disk queue with
/// isolated sessions, offline rendering, and no external MIDI connection.
@MainActor final class DuetDraftTests: XCTestCase {
    private func withStudio(_ body: (Studio, URL) async throws -> Void) async throws {
        let name = "DuetDraftTests." + UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: name))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let file = folder.appendingPathComponent("current.loop")
        let s = Studio(preferences: prefs, loopFile: file)
        s.load()
        defer { XCTAssertNil(s.close()) }
        s.loop.bars = 1
        s.loop.bpm = 120
        try await body(s, file)
    }

    private func note(_ id: Int = 7, pitch: Double = 74, from start: Double = 0,
                      to end: Double = 4, part: FlowPart? = nil) -> [BeatEvent] {
        let hit = Hit(id: id, pitch: pitch, velocity: 0.72, pressure: 0.64, slide: 0.56, x: 0.6,
                      layers: [Layer(2, 0.6)], source: Keymap(), input: .keys, flowPart: part)
        return [BeatEvent(beat: start, kind: .on, hit: hit), BeatEvent(beat: end, kind: .off, hit: hit)]
    }

    private func ambient(_ s: Studio) -> DuetDraft {
        let draft = DuetDraft(s)
        draft.settings.voice = .ambient
        draft.settings.latch = true
        return draft
    }

    // The monotonic playhead cannot fall behind the declared seek. Giving
    // it a future anchor keeps the cursor exact even on a busy test host.
    private func seek(_ loop: Looper, to beat: Double, bpm: Double = 120) {
        loop.follow(ClockBeat(position: beat, time: ProcessInfo.processInfo.systemUptime + 30,
                              bpm: bpm, seek: true))
    }

    func testGeneratedPreviewIsPrivateUntilAddThenAdoptsTheHeldVoicesAndAutosavesOnce() async throws {
        try await withStudio { s, file in
            let loop = s.loop
            loop.load([note()])
            _ = try await s.readSafetyCopy() // Drain the original take's save.
            let original = try Data(contentsOf: file)
            let settings = s.flow, revision = loop.revision
            var saves = 0
            let save = loop.onSave
            loop.onSave = { saves += 1; save() }
            let draft = ambient(s)
            seek(loop, to: 1.25)
            let transport = loop.transport
            await draft.prepare()
            let plan = try XCTUnwrap(draft.plan)
            XCTAssertTrue(draft.ready)
            XCTAssertEqual(plan.events.compactMap(\.partner), [.ambient])
            let preview = loop.duetMonitor.held
            XCTAssertFalse(preview.isEmpty)
            XCTAssertTrue(preview.allSatisfy { $0.key < 0 && $0.value.flowPart == .bed })
            XCTAssertEqual(loop.duetMonitor.token, plan.id)
            XCTAssertEqual(loop.revision, revision)
            XCTAssertEqual(loop.score.count, 2)
            XCTAssertEqual(Set(loop.sounding.keys), [-7])
            XCTAssertEqual(try PerformanceFile(s).takes.count, 1)
            XCTAssertEqual(PerformanceFile(committed: s).takes.count, 1)
            XCTAssertEqual(saves, 0)
            XCTAssertEqual(try Data(contentsOf: file), original)
            XCTAssertTrue(draft.add())
            XCTAssertFalse(draft.add())
            XCTAssertEqual(loop.transport, transport)
            XCTAssertEqual(loop.position, 1.25)
            XCTAssertTrue(loop.duetMonitor.held.isEmpty)
            XCTAssertNil(loop.duetMonitor.token)
            XCTAssertNil(draft.plan)
            XCTAssertEqual(Set(loop.sounding.keys), Set(preview.keys).union([-7]))
            for (id, hit) in preview {
                XCTAssertEqual(loop.sounding[id]?.pitch, hit.pitch)
                XCTAssertEqual(loop.sounding[id]?.pressure, hit.pressure)
                XCTAssertEqual(loop.sounding[id]?.layers, hit.layers)
            }
            XCTAssertEqual(s.flow, settings)
            XCTAssertEqual(saves, 1)
            let previous = try await s.readSafetyCopy()
            XCTAssertEqual(previous.takes.count, 1)
            let saved = try PerformanceFile.session(from: Data(contentsOf: file))
            XCTAssertEqual(saved.flow, settings)
            XCTAssertEqual(saved.takes.count, 2)
            XCTAssertEqual(saved.takes.last?.first?.partner, .ambient)
            XCTAssertEqual(saved.takes.last?.map(\.hit.id), plan.events.map(\.hit.id))
            XCTAssertEqual(saved.takes.last?.map(\.beat), plan.events.map(\.beat))
        }
    }

    func testRollKeepsQuietAttacksWithTheirPeakPressureAndSeparatesActualStrikes() throws {
        var score = note()
        score[0].hit.velocity = 0.1
        var ramp = score[0]
        ramp.beat = 0.8
        ramp.kind = .move
        ramp.hit.velocity = 0.92
        ramp.hit.strikes = 0
        var strike = ramp
        strike.beat = 2
        strike.hit.velocity = 0.48
        strike.hit.strikes = 1
        let roll = DuetRoll([score[0], ramp, strike, score[1]], map: Keymap())
        XCTAssertEqual(roll.notes.map(\.beat), [0, 2])
        XCTAssertEqual(roll.notes.map(\.end), [2, 4])
        XCTAssertEqual(roll.notes.map(\.strength), [0.92, 0.48])
    }

    func testAuditionTogglePauseResumeCloseAndRecordClearOnlyTheMonitor() async throws {
        try await withStudio { s, _ in
            let loop = s.loop
            loop.load([note()], persist: false)
            let draft = ambient(s)
            draft.setListening(false)
            await draft.prepare()
            let token = try XCTUnwrap(draft.plan?.id)
            let monitor = loop.duetMonitor
            XCTAssertNil(monitor.token)
            draft.setListening(true)
            XCTAssertEqual(monitor.token, token)
            XCTAssertTrue(monitor.held.isEmpty)
            seek(loop, to: 2.125)
            let voices = Set(monitor.held.keys)
            XCTAssertFalse(voices.isEmpty)
            draft.setListening(false)
            XCTAssertNil(monitor.token)
            XCTAssertTrue(monitor.held.isEmpty)
            XCTAssertEqual(Set(loop.sounding.keys), [-7])
            draft.setListening(true)
            XCTAssertEqual(Set(monitor.held.keys), voices)
            loop.pause()
            XCTAssertTrue(loop.paused)
            XCTAssertEqual(monitor.token, token)
            XCTAssertTrue(monitor.held.isEmpty)
            loop.play(at: ProcessInfo.processInfo.systemUptime + 30)
            XCTAssertEqual(Set(monitor.held.keys), voices)
            draft.close()
            XCTAssertNil(monitor.token)
            XCTAssertTrue(monitor.held.isEmpty)
            XCTAssertTrue(loop.playing)
            XCTAssertEqual(Set(loop.sounding.keys), [-7])
            XCTAssertFalse(draft.add())
            await draft.prepare()
            XCTAssertFalse(monitor.held.isEmpty)
            loop.toggleRecord()
            XCTAssertTrue(loop.armed)
            XCTAssertNil(monitor.token)
            XCTAssertTrue(monitor.held.isEmpty)
            XCTAssertNil(draft.request)
            XCTAssertFalse(draft.add())
            await draft.prepare()
            XCTAssertNil(draft.plan)
            loop.stop()
            XCTAssertEqual(loop.count, 1)
        }
    }

    func testMonitorToTakeHandoffPreservesEveryStereoSampleOfASustainedPad() async throws {
        func render(_ ptr: OpaquePointer) -> [Float] {
            var left = [Float](repeating: 0, count: 12_288)
            var right = left
            rsRender(ptr, &left, &right, 12_288)
            return left + right
        }
        var uninterrupted = [Float]()
        for commit in [false, true] {
            try await withStudio { s, _ in
                // Only the generated voices may contribute to the waveform.
                var silent = PlaybackSound()
                silent.mix.muted = true
                s.loop.load([note()], persist: false, instruments: [silent])
                let draft = ambient(s)
                await draft.prepare()
                seek(s.loop, to: 1.25)
                XCTAssertTrue(s.loop.sounding.isEmpty)
                XCTAssertFalse(s.loop.duetMonitor.held.isEmpty)
                _ = render(s.audio.synth.ptr)
                if commit { XCTAssertTrue(draft.add()) }
                let next = render(s.audio.synth.ptr)
                XCTAssertTrue(next.allSatisfy(\.isFinite))
                XCTAssertGreaterThan(next.map { abs($0) }.max() ?? 0, 0.0001)
                if commit {
                    XCTAssertTrue(next.elementsEqual(uninterrupted), "Add must not retrigger the sustained section")
                } else { uninterrupted = next }
                draft.close()
            }
        }
    }

    func testSeekChasesOnlyUnreleasedGeneratedDrumsAndOlderPanelCannotClearNewerDraft() async throws {
        try await withStudio { s, _ in
            s.loop.load([note()], persist: false)
            let previous = ambient(s)
            await previous.prepare()
            let draft = DuetDraft(s)
            draft.settings.voice = .drums
            draft.settings.fill = 1
            await draft.prepare()
            let plan = try XCTUnwrap(draft.plan)
            previous.close()
            XCTAssertEqual(s.loop.duetMonitor.token, plan.id)
            let first = try XCTUnwrap(plan.output.notes.first)
            XCTAssertGreaterThan(first.end, first.beat)
            let middle = (first.beat + first.end) / 2
            for beat in [middle, first.end, 3.9375, middle] {
                seek(s.loop, to: beat)
                var expected = Set<Int>()
                for event in plan.events where event.beat <= beat {
                    if event.kind == .off { expected.remove(-event.hit.id) }
                    else { expected.insert(-event.hit.id) }
                }
                XCTAssertEqual(Set(s.loop.duetMonitor.held.keys), expected)
            }
            s.loop.stop()
            XCTAssertTrue(s.loop.duetMonitor.held.isEmpty)
            XCTAssertEqual(s.loop.duetMonitor.token, plan.id)
            draft.close()
            XCTAssertNil(s.loop.duetMonitor.token)
        }
    }

    func testSourcesKeepOverdubIdentitiesAndNeverFeedAPrintedPartnerBackIntoDuet() async throws {
        try await withStudio { s, _ in
            let loop = s.loop
            let human = note(7, pitch: 74, to: 3.5)
            let mixed = (human + note(90_000_001, pitch: 38, from: 0.1, to: 1.5, part: .bass))
                .sorted { $0.beat < $1.beat }
            let second = note(7, pitch: 66, from: 0.5, to: 2.75)
            let previous = note(90_000_002, pitch: 48, part: .bed)
            loop.load([mixed, second, previous], persist: false)
            let draft = ambient(s)
            XCTAssertNil(draft.source)
            XCTAssertEqual(draft.request?.sources, [0, 1])
            await draft.prepare()
            let plan = try XCTUnwrap(draft.plan)
            XCTAssertEqual(plan.input.notes.map(\.pitch), [74, 66])
            XCTAssertEqual(plan.input.notes.map(\.end), [3.5, 2.75])
            XCTAssertTrue(plan.events.allSatisfy { $0.hit.id > 90_000_002 && $0.hit.flowPart == .bed })
            XCTAssertFalse(plan.output.notes.isEmpty)
            XCTAssertTrue(plan.output.notes.allSatisfy { $0.end > $0.beat })
            loop.setTakeMix(TakeMix(solo: true), at: 1)
            XCTAssertEqual(draft.request?.sources, [1])
            XCTAssertFalse(draft.ready)
            XCTAssertFalse(draft.add())
            loop.setTakeMix(TakeMix(muted: true), at: 0)
            draft.source = 0
            XCTAssertEqual(draft.request?.sources, [0], "A muted guide can still be explicitly selected")
            await draft.prepare()
            XCTAssertEqual(draft.plan?.input.notes.map(\.pitch), [74])
            draft.source = 2
            XCTAssertNil(draft.request)
            await draft.prepare()
            XCTAssertNil(loop.duetMonitor.token)
            draft.source = nil
            loop.setTakeMix(TakeMix(level: 0, solo: true), at: 1)
            XCTAssertNil(draft.request)
            let muted = ambient(s)
            XCTAssertEqual(muted.source, 0)
            await muted.prepare()
            XCTAssertTrue(muted.add())
            XCTAssertEqual(loop.instruments.last?.mix, TakeMix(solo: true))
            XCTAssertEqual(loop.playerTakes, [0, 1])
            XCTAssertEqual(DuetDraft(s).request?.sources, [0])
            loop.load([previous], persist: false)
            XCTAssertNil(DuetDraft(s).request)
        }
    }

    func testStaleRequestsCannotCommitAndExternalTempoCorrectionsDoNotRecompose() async throws {
        try await withStudio { s, _ in
            let loop = s.loop
            loop.load([note()], persist: false)
            let draft = ambient(s)
            await draft.prepare()
            let original = try XCTUnwrap(draft.plan)
            loop.bpm = 112
            XCTAssertFalse(draft.add())
            loop.bpm = 120
            loop.bars = 2
            XCTAssertFalse(draft.add())
            loop.bars = 1
            let key = s.keymap
            s.keymap.root = 5
            XCTAssertFalse(draft.add())
            s.keymap = key
            draft.settings.voice = .drums
            XCTAssertFalse(draft.add())
            draft.settings = original.request.settings
            loop.followsClock = true
            seek(loop, to: 64.5, bpm: 119)
            XCTAssertTrue(draft.ready)
            await draft.prepare()
            XCTAssertEqual(draft.plan?.id, original.id)
            XCTAssertEqual(draft.request?.bpm, 120)
            XCTAssertFalse(loop.duetMonitor.held.isEmpty)
            loop.load([note(7, pitch: 69)], persist: false)
            XCTAssertNil(loop.duetMonitor.token)
            XCTAssertNil(draft.request)
            XCTAssertFalse(draft.add())
            XCTAssertEqual(loop.count, 1)
        }
    }

    func testCancellationAndSupersedingEditsNeverInstallALateAnswer() async throws {
        try await withStudio { s, _ in
            s.loop.load([note()], persist: false)
            let draft = ambient(s)
            let cancelled = Task { await draft.prepare() }
            cancelled.cancel()
            await cancelled.value
            XCTAssertFalse(draft.working)
            XCTAssertNil(draft.plan)
            XCTAssertNil(s.loop.duetMonitor.token)
            let old = Task { await draft.prepare() }
            for _ in 0..<100 where !draft.working { await Task.yield() }
            XCTAssertTrue(draft.working)
            draft.settings.voice = .drums
            await draft.prepare()
            await old.value
            let id = try XCTUnwrap(draft.plan?.id)
            XCTAssertEqual(draft.plan?.events.first?.partner, .drums)
            XCTAssertEqual(s.loop.duetMonitor.token, id)
            draft.settings.fill = 0
            await draft.prepare()
            XCTAssertTrue(draft.failed)
            XCTAssertFalse(draft.add())
            XCTAssertNil(s.loop.duetMonitor.token)
            draft.settings.fill = 0.87
            let closing = Task { await draft.prepare() }
            for _ in 0..<100 where !draft.working { await Task.yield() }
            XCTAssertTrue(draft.working)
            draft.close()
            await closing.value
            XCTAssertFalse(draft.working)
            XCTAssertNil(draft.plan)
            XCTAssertNil(s.loop.duetMonitor.token)
            XCTAssertEqual(s.loop.count, 1)
        }
    }
}
