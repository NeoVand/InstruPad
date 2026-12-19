import XCTest

@testable import Instrument

final class PressureCurveTests: XCTestCase {
    @MainActor func testLiveMarkersFollowRawPressureThroughFastChangesAndVibrato() throws {
        let s = Studio()
        var hand = HandEngine()
        let level = PressurePlot(curve: .gentle)
        let after = hand.config.settings.aftertouch
        let expression = PressurePlot(curve: .gentle, after: after)
        var sawProtectedLevel = false
        var sawAftertouchLag = false
        for i in 0...120 {
            let time = Double(i) / 120
            let rock = sin(time * 12 * .pi)
            let a = PadFinger(id: 1, x: 0.3 + 0.016 * rock, y: 0.5, pressure: 0.7 + 0.13 * rock)
            let b = PadFinger(id: 2, x: 0.8, y: 0.5, pressure: i % 8 < 4 ? 0.95 : 0.2)
            _ = hand.frame([a, b], at: time)
            for (id, hit) in hand.active { s.hits[.finger(id)] = hit }
            s.lights.sample(s, at: time)
            let voiceLevel = try XCTUnwrap(hand.active[1]?.touch?.level)
            let voiceAftertouch = try XCTUnwrap(hand.active[2]?.neural?.aftertouch)
            if abs(voiceLevel - level.output(a.load)) > 0.05 { sawProtectedLevel = true }
            if abs(Double(voiceAftertouch) - expression.output(b.load)) > 0.05 { sawAftertouchLag = true }
            XCTAssertEqual(s.lights.contacts.sorted(), [a.load, b.load].sorted())
            let size = CGSize(width: 180, height: 62)
            for input in s.lights.contacts {
                let p = level.point(input, in: size)
                XCTAssertEqual(p.x, input * size.width, accuracy: 1e-9)
                XCTAssertEqual(p.y, (1 - PressureCurve.gentle.level(input)) * size.height, accuracy: 1e-9)
                let q = expression.point(input, in: size)
                XCTAssertEqual(q.y, (1 - after.amount(input)) * size.height, accuracy: 1e-9)
            }
        }
        XCTAssertTrue(sawProtectedLevel)
        XCTAssertTrue(sawAftertouchLag)
        s.hits.removeAll()
        s.lights.sample(s, at: 1.1)
        XCTAssertTrue(s.lights.contacts.isEmpty)
    }

    func testCompactAndExpandedMarkersStayWithinQuarterPointOfSteepTrace() {
        let curve = PressureCurve(light: 0.533, full: 0.653, sensitivity: 0)
        var after = AftertouchCurve()
        after.start = 0.631
        after.peak = 0.711
        for plot in [PressurePlot(curve: curve), PressurePlot(curve: curve, after: after)] {
            for size in [CGSize(width: 153, height: 62), CGSize(width: 332, height: 124)] {
                let samples = plot.samples(width: size.width)
                for anchor in plot.anchors { XCTAssertTrue(samples.contains(anchor)) }
                for (a, b) in zip(samples, samples.dropFirst()) {
                    let middle = plot.point((a + b) / 2, in: size)
                    let trace = (plot.point(a, in: size).y + plot.point(b, in: size).y) / 2
                    XCTAssertEqual(middle.y, trace, accuracy: 0.25)
                }
            }
        }
    }

    func testCalibrationShortcutsOpenPanelFromControlsOrPerform() {
        let s = Studio()
        defer { s.panic() }
        for light in [true, false] {
            s.showingPressure = false
            s.pressureShortcut(light: light)
            XCTAssertTrue(s.showingPressure)
            XCTAssertTrue(s.calibrationHint?.contains("Return") == true)
            XCTAssertEqual(s.pressureCurve, .gentle)
        }
        s.capturing = true
        XCTAssertNil(s.calibrationHint)
        s.pressureShortcut(light: true)
        XCTAssertEqual(s.pressureCurve, .gentle)
        XCTAssertTrue(s.calibrationHint?.contains("one finger") == true)
        s.showingPressure = false
        s.touches([PadFinger(id: 4, x: 0.25, y: 0.45, pressure: 0.32)])
        s.pressureShortcut(light: true)
        XCTAssertTrue(s.showingPressure)
        XCTAssertEqual(s.pressureCurve.softPoint, 0.32)
        s.showingPressure = false
        s.touches([PadFinger(id: 4, x: 0.25, y: 0.45, pressure: 0.86)])
        s.pressureShortcut(light: false)
        XCTAssertTrue(s.showingPressure)
        XCTAssertEqual(s.pressureCurve.fullPoint, 0.86)
        s.capturing = false
        XCTAssertNil(s.calibrationHint)
    }

    func testProgressiveCurveAndLinearReference() {
        let soft = PressureCurve.gentle
        XCTAssertLessThan(soft.level(0.3), 0.025)
        XCTAssertLessThan(soft.level(0.5), 0.09)
        XCTAssertGreaterThan(soft.level(0.85), 0.6)
        var refined = soft
        refined.sensitivity = 0.2
        XCTAssertLessThan(refined.level(0.3), soft.level(0.3))
        XCTAssertLessThan(refined.level(0.55), soft.level(0.55))
        XCTAssertEqual(refined.level(1), soft.level(1))
        for (_, curve) in PressureCurve.presets {
            XCTAssertEqual(curve.level(0), 0)
            XCTAssertEqual(curve.level(1), 1, accuracy: 1e-12)
            var previous = 0.0
            for step in 1...1000 {
                let pressure = Double(step) / 1000
                let level = curve.level(pressure)
                XCTAssertGreaterThanOrEqual(level, previous)
                if pressure < curve.fullPoint { XCTAssertGreaterThan(level, previous) }
                XCTAssertEqual(PressureCurve.linear.level(pressure), pressure, accuracy: 1e-12)
                previous = level
            }
        }
    }

    func testCalibrationHasHeadroomAndHandlesOldSettings() throws {
        var curve = PressureCurve.gentle
        curve.setLight(1)
        XCTAssertEqual(curve.fullPoint - curve.softPoint, PressureCurve.span, accuracy: 0.00001)
        curve.setFull(0)
        XCTAssertTrue(curve.level(0.9).isFinite)
        let saved = try JSONEncoder().encode(curve)
        XCTAssertEqual(try JSONDecoder().decode(PressureCurve.self, from: saved), curve)
        let old = Data(#"{"root":6,"octave":0,"scale":"Major pentatonic","mode":"Guided","sensitivity":0.95}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(Keymap.self, from: old), Keymap(root: 6))
    }

    func testRecalibrationAffectsASustainedNoteAndLeavesItsRecordingAlone() throws {
        let s = Studio()
        s.loop.onSave = {}
        defer { s.panic() }
        let finger = PadFinger(id: 7, x: 0.4, y: 0.8, pressure: 0.57)
        s.touches([finger])
        let old = try XCTUnwrap(s.hits[.finger(7)])
        let initial = try XCTUnwrap(old.touch)
        let data = try JSONEncoder().encode(old)
        s.calibratePressure(light: true)
        let quiet = try XCTUnwrap(s.hits[.finger(7)])
        XCTAssertEqual(quiet.id, old.id)
        XCTAssertEqual(quiet.pressure, old.pressure)
        XCTAssertLessThan(try XCTUnwrap(quiet.touch?.level), initial.level)
        var firm = finger
        firm.pressure = 0.79
        s.touches([firm])
        s.calibratePressure(light: false)
        XCTAssertEqual(s.hits[.finger(7)]?.id, old.id)
        XCTAssertEqual(try XCTUnwrap(s.hits[.finger(7)]?.touch?.level), 1, accuracy: 0.00001)
        XCTAssertEqual(try JSONDecoder().decode(Hit.self, from: data).touch, initial)
        var oldObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        oldObject.removeValue(forKey: "touch")
        XCTAssertNil(
            try JSONDecoder().decode(Hit.self, from: JSONSerialization.data(withJSONObject: oldObject)).touch)
    }

    func testLightContactIsIndependentOfOtherFingersAndStrikePosition() throws {
        var hand = HandEngine()
        hand.config.settings.depth = 1
        hand.config.map.mode = .snap
        var light = PadFinger(id: 1, x: 0.1, y: 1, pressure: 0.3)
        let heavy = PadFinger(id: 2, x: 0.7, y: 0, pressure: 1)
        _ = hand.frame([light, heavy], at: 0)
        let first = try XCTUnwrap(hand.active[1])
        XCTAssertLessThan(first.velocity, 0.06)
        XCTAssertLessThan(first.mpeExpression(useModel: true).pressure, 0.03)
        XCTAssertEqual(hand.active[2]?.touch?.level, 1)
        light = PadFinger(id: 1, x: 0.33, y: 0, pressure: light.pressure)
        _ = hand.frame([light, heavy], at: 0.1)
        let struck = try XCTUnwrap(hand.active[1])
        XCTAssertNotEqual(struck.pitch, first.pitch)
        XCTAssertEqual(struck.velocity, first.velocity)
        XCTAssertEqual(struck.touch, first.touch)
    }

    func testAttackRelativeTimbreDoesNotAmplifyVolumeJitter() throws {
        var pad = PadExpression(enhanced: true)
        var f = PadFinger(id: 5, x: 0.5, y: 0.5, pressure: 0.5)
        _ = pad.update([f])
        f.pressure = 0.51
        let next = try XCTUnwrap(pad.update([f])?.first)
        XCTAssertGreaterThan(next.pressure, 0.515)
        XCTAssertEqual(next.load, 0.51)
        XCTAssertEqual(TouchDynamics(next, curve: .gentle).level, PressureCurve.gentle.level(0.51))
        let click = try XCTUnwrap(pad.pressure(stage: 2, value: 0, time: 0.2)?.first)
        // The sensor no longer bakes the whole pad's click into every contact.
        XCTAssertEqual(click.load, next.load)
        let lifted = try XCTUnwrap(pad.pressure(stage: 0, value: 0, time: 0.4)?.first)
        XCTAssertEqual(lifted.load, next.load)
    }
}
