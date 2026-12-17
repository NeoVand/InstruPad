import XCTest

@testable import Instrument

final class DiscoverTests: XCTestCase {
    func testRevisedFeedbackAndPersistedGenerator() throws {
        var a = Discovery(seed: 97)
        let scene = a.next()
        XCTAssertNil(a.rating(scene))
        a.rate(scene, liked: true)
        a.rate(scene, liked: true)
        a.rate(scene, liked: false)
        XCTAssertEqual(a.count, 1)
        XCTAssertEqual(a.rating(scene), false)
        a.rate(.undertow, liked: true)
        var b = try JSONDecoder().decode(Discovery.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(b.count, 2)
        XCTAssertEqual(b.rating(.undertow), true)
        XCTAssertEqual(b.rating(scene), false)
        XCTAssertEqual(a.next(), b.next())
        XCTAssertEqual(a.recent, b.recent)
    }

    func testLearnsBrightnessFromOpposingVotesAndKeepsExploring() {
        var bright = Discovery(seed: 931)
        var dark = bright
        var neutral = bright
        // Every other attribute is matched, so brightness is the only signal.
        for scene in Scene.library.prefix(8) {
            for light in [false, true] {
                var example = scene
                example.tone = light ? 0.81 : 0.30
                bright.rate(example, liked: light)
                dark.rate(example, liked: !light)
            }
        }
        var means = [0.0, 0.0, 0.0]
        var leads = Set<Int>()
        let draws = 100
        for turn in 1...draws {
            let history = bright.recent.map { $0.layers[0].patch }
            let scene = bright.next()
            let lead = scene.layers[0].patch
            XCTAssertNotEqual(lead, history.first)
            if turn.isMultiple(of: 5) { XCTAssertFalse(history.contains(lead)) }
            leads.insert(lead)
            means[0] += dark.next().tone / Double(draws)
            means[1] += neutral.next().tone / Double(draws)
            means[2] += scene.tone / Double(draws)
        }
        print("Mean tone after dark votes, no votes, bright votes", means, "distinct bright leads", leads.count)
        XCTAssertLessThan(means[0], means[1] - 0.07)
        XCTAssertGreaterThan(means[2], means[1] + 0.07)
        XCTAssertGreaterThanOrEqual(leads.count, 10)
        XCTAssertEqual(bright.recent.count, 12)
    }

    func testFavoriteLeadAppearsMoreOftenButCannotTakeOver() {
        var model = Discovery(seed: 331)
        var reverse = model
        for liked in [true, false] {
            var scene = Scene.undertow
            scene.layers[0].patch = liked ? 16 : 6
            model.rate(scene, liked: liked)
            reverse.rate(scene, liked: !liked)
        }
        var hits = 0
        var avoided = 0
        for _ in 0..<80 {
            if model.next().layers[0].patch == 16 { hits += 1 }
            if reverse.next().layers[0].patch == 16 { avoided += 1 }
        }
        XCTAssertGreaterThan(hits, avoided + 5)
        XCTAssertLessThanOrEqual(hits, 40)
    }

    func testGeneratedVoicesArePlayableAndNamed() {
        var model = Discovery(seed: 14)
        var names = Set(Scene.library.map(\.name))
        for _ in 0..<270 {
            let scene = model.next()
            XCTAssertTrue(names.insert(scene.name).inserted)
            XCTAssertEqual(scene.layers.count, 3)
            XCTAssertEqual(Set(scene.layers.map(\.patch)).count, 3)
            for layer in scene.layers {
                XCTAssertTrue(Scene.patches.indices.contains(layer.patch))
                XCTAssertTrue((0...1).contains(layer.gain) && layer.gain > 0)
                XCTAssertTrue((-1...1).contains(layer.pan))
            }
            for route in [Routing.pad, .keys, .chords] {
                let active = scene.layers.filter { $0.enabled && $0.route.allows(route) }
                XCTAssertTrue(active.contains { ![2, 3, 5, 10].contains($0.patch) })
                XCTAssertLessThan(active.reduce(0) { $0 + $1.gain * $1.gain }, 1)
            }
        }
    }
}
