import XCTest
@testable import Instrument

final class LearnDuetTests: XCTestCase {
    func testOpeningKeysAndTheirContourUseTheCurrentScale() {
        XCTAssertEqual(DuetLessonPhrase.initial.map { Keymap.keys[$0] }.joined(), "HJKL")
        for scale in Scale.allCases {
            for octave in [-2, 2] {
                let map = Keymap(root: 11, octave: octave, scale: scale, mode: .free)
                for response in [FlowResponse.echo, .mirror] {
                    let phrase = DuetLessonPhrase(map: map, response: response)
                    XCTAssertEqual(phrase.call.map { Int($0.pitch) }, (5...8).map { map.pitch($0) })
                    let reply = phrase.reply.map(\.pitch)
                    XCTAssertEqual(reply.count, 4)
                    XCTAssertTrue(reply.allSatisfy { scale.steps.contains(($0 + 12 - map.root) % 12) })
                    let directions = zip(reply, reply.dropFirst()).map { ($1 - $0).signum() }
                    XCTAssertEqual(directions, response == .mirror ? [-1, -1, -1] : [1, 1, 1], "\(scale)")
                }
            }
        }
    }

    func testEditedFigureAgreesWithTheActualDetachedKeyPerformance() {
        let map = Keymap(root: 1, scale: .dorian)
        for response in [FlowResponse.echo, .mirror] {
            let lanes = [10, 5, 5, 0]
            let phrase = DuetLessonPhrase(map: map, lanes: lanes, response: response)
            XCTAssertEqual(phrase.call.map { map.index($0.x) }, lanes)
            XCTAssertEqual(phrase.reply.count, 4)
            let transport = FlowTransport(bpm: DuetLessonPhrase.bpm, anchor: 0)
            let seconds = 60 / Double(transport.bpm)
            var engine = FlowEngine()
            _ = engine.configure(phrase.settings, map: map, transport: transport, at: 0)
            var serial = 100
            var played = [Int]()
            for tick in 0...500 {
                let time = Double(tick) / 100 * seconds
                let index = tick / 50
                if index < phrase.call.count {
                    if tick % 50 == 0 { _ = engine.listen([phrase.call[index]], at: time) }
                    if tick % 50 == 36 { _ = engine.listen([], at: time) }
                }
                for event in engine.advance(at: time, serial: &serial) where event.kind == .on {
                    XCTAssertEqual(event.hit.flowPart, .reply)
                    played.append(Int(event.hit.pitch))
                }
            }
            XCTAssertEqual(played, phrase.reply.map(\.pitch))
            XCTAssertFalse(engine.running)
        }
    }
}
