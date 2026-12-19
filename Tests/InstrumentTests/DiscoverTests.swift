import XCTest

@testable import Instrument

final class DiscoverTests: XCTestCase {
    /// PAD_BENCH=1 swift test -c release --filter DiscoverTests.testDiscoveryBench
    /// The timbre survey is a cold-start job. Measure only the interactive
    /// work after it's ready, keeping app preferences and the audio device out.
    func testDiscoveryBench() throws {
        guard ProcessInfo.processInfo.environment["PAD_BENCH"] == "1" else { return }
        let bank = TimbreBank.build(useMetal: false)
        var generator = Discovery(seed: 64)
        let examples = (0..<256).map { _ in generator.next(bank: bank) }
        func now() -> Double { ProcessInfo.processInfo.systemUptime * 1_000 }
        func summary(_ samples: [Double]) -> String {
            let sorted = samples.sorted()
            return String(format: "%.3f / %.3f", sorted[sorted.count / 2], sorted[sorted.count - 1])
        }
        for size in [12, 256] {
            var model = Discovery(seed: 91)
            for i in 0..<size { model.rate(examples[i], liked: i.isMultiple(of: 3)) }
            for _ in 0..<12 { _ = model.next(bank: bank) }
            var training = [Double]()
            var creation = [Double]()
            var encoding = [Double]()
            for i in 0..<41 {
                let example = examples[(i * 11) % size]
                let vote = try XCTUnwrap(model.rating(example))
                let start = now()
                model.rate(example, liked: !vote)
                let fitted = now()
                let scene = model.next(bank: bank)
                let made = now()
                let data = try JSONEncoder().encode(model)
                let encoded = now()
                training.append(fitted - start)
                creation.append(made - fitted)
                encoding.append(encoded - made)
                XCTAssertFalse(data.isEmpty)
                XCTAssertEqual(model.rating(example), !vote)
                XCTAssertEqual(model.latestDraw?.ratings, size)
                XCTAssertEqual(model.recent.first, scene)
            }
            print("Discover \(size) ratings · median / max ms · refit \(summary(training)) · "
                  + "make \(summary(creation)) · JSON encode \(summary(encoding))")
        }
    }

    func testOldRatingsRefitOnFirstDrawAndReceiptSurvivesRelaunch() throws {
        var model = Discovery(seed: 4)
        model.rate(.seaGlass, liked: true)
        model.rate(.undertow, liked: false)
        for _ in 0..<4 { _ = model.next() }
        var legacy = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(model)) as? [String: Any])
        legacy.removeValue(forKey: "latestDraw")
        legacy["weights"] = [0.01, 0.02]
        var restored = try JSONDecoder().decode(Discovery.self, from: JSONSerialization.data(withJSONObject: legacy))
        XCTAssertNil(restored.latestDraw)
        XCTAssertEqual(restored.next(), model.next())
        XCTAssertEqual(restored.made, 5)
        XCTAssertEqual(restored.latestDraw?.exploring, true)
        XCTAssertNil(restored.latestDraw?.inspiration)
        restored.unrate(.undertow)
        let resumed = try JSONDecoder().decode(Discovery.self, from: JSONEncoder().encode(restored))
        XCTAssertEqual(resumed.count, 1)
        XCTAssertEqual(resumed.likes, 1)
        XCTAssertEqual(resumed.latestDraw?.ratings, 2)
    }

    func testLearnsPreferredPairsEvenWithIdenticalIndividualVoteTotals() {
        var model = Discovery(seed: 21)
        func scene(_ lead: Int, _ support: Int) -> Scene {
            Scene(name: "Pair", layers: [Layer(lead, 0.65), Layer(support, 0.49), Layer(3, 0.1, route: .keys)])
        }
        // Each sound alone receives one like and one dislike. Only the
        // specific combinations predict the vote.
        model.rate(scene(0, 14), liked: true)
        model.rate(scene(0, 16), liked: false)
        model.rate(scene(6, 14), liked: false)
        model.rate(scene(6, 16), liked: true)
        XCTAssertGreaterThan(model.preference(for: scene(0, 14)), model.preference(for: scene(0, 16)) + 0.2)
        XCTAssertGreaterThan(model.preference(for: scene(6, 16)), model.preference(for: scene(6, 14)) + 0.2)
        // A different lead in the same instrument family benefits too.
        XCTAssertGreaterThan(model.preference(for: scene(1, 14)), model.preference(for: scene(1, 16)) + 0.2)
    }

    func testVotesChangePressureBlendsWithoutLosingExplorationOrSustain() {
        var morph = Discovery(seed: 73)
        var rise = morph
        for mode in [LayerBlend.morph, .rise] {
            var scene = Scene.seaGlass
            scene.layerMode = mode
            morph.rate(scene, liked: mode == .morph)
            rise.rate(scene, liked: mode == .rise)
        }
        var morphCount = 0
        var otherCount = 0
        for _ in 0..<50 {
            let selection = morph.next()
            if selection.layerMode == .morph {
                morphCount += 1
                let pair = selection.layers.filter { $0.route.allows(.pad) }
                XCTAssertEqual(pair.count, 2)
                XCTAssertTrue(pair.allSatisfy { !Layer.struck.contains($0.patch) && $0.gain > 0.5 })
            }
            if rise.next().layerMode == .morph { otherCount += 1 }
        }
        XCTAssertGreaterThan(morphCount, otherCount + 15)
    }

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
