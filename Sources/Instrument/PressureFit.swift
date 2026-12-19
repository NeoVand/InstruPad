// Calibration stays on the main thread, downstream of live audio. Only
// the three accepted curve parameters belong to a session or performance.
enum PressureReading {
    case lift, one(Int, Double), other
}

struct PressureSample {
    let at: Double
    let reading: PressureReading
}

struct PressureFit: Equatable {
    enum Phase { case waiting, measuring, retry, comparing }

    var phase = Phase.waiting
    var message = "Find your natural pressure range."
    var trace = [Double]()
    var proposed: PressureCurve?
    var hearingFit = false
    var shared: Bool
}

struct PressureMeasurement {
    private var swell = PressureSwell()
    private var finger: Int?
    private var needsLift = false
    private var displayInterval = 1.0 / 48
    private var lastPoint = -Double.infinity

    init(held: Bool = false) { needsLift = held }

    // Never fit across fingers. Even a momentary second contact in a batch
    // invalidates that attempt, including when the last frame is a lift.
    mutating func consume(_ sample: PressureSample, fit: inout PressureFit) {
        guard fit.phase != .comparing else { return }
        if needsLift {
            if case .lift = sample.reading {
                needsLift = false
                if fit.trace.isEmpty { fit = PressureFit(shared: fit.shared) }
            }
            return
        }
        switch sample.reading {
        case .lift:
            guard finger != nil else { return }
            let result = swell.finish(at: sample.at)
            self = PressureMeasurement()
            switch result {
            case .success(let curve):
                fit.phase = .comparing
                fit.message = "Play a few notes and compare."
                fit.proposed = curve
                fit.hearingFit = true
            case .failure(let failure):
                fit.phase = .retry
                switch failure {
                case .tooFast: fit.message = "Take a second or two to press."
                case .tooNarrow:
                    fit.message = fit.shared ? "Press through the first click." : "Try a wider range of pressure."
                case .unstable: fit.message = "Try one smooth rise in pressure."
                }
            }
        case .one(let id, let load) where finger == nil || id == finger:
            if finger == nil {
                finger = id
                fit.phase = .measuring
                fit.message = "Press slowly, then hold and lift."
                fit.trace.removeAll(keepingCapacity: true)
            }
            swell.observe(load, at: sample.at)
            // Draw a compact trace independently of the estimator's rate.
            if sample.at - lastPoint >= displayInterval {
                lastPoint = sample.at
                if fit.trace.count >= 150 {
                    fit.trace = stride(from: 0, to: fit.trace.count, by: 2).map { fit.trace[$0] }
                    displayInterval *= 2
                }
                fit.trace.append(load)
            }
        default:
            self = PressureMeasurement(held: true)
            fit.phase = .retry
            fit.message = "Use one finger from start to finish."
        }
    }
}

extension Studio {
    var effectivePressureCurve: PressureCurve {
        guard let fit = pressureFit, fit.hearingFit, let curve = fit.proposed else { return pressureCurve }
        return curve
    }

    func pressureFitCommand() {
        if pressureFit == nil { retryPressureFit() }
        else if pressureFit?.phase == .comparing { keepPressureFit() }
    }

    func retryPressureFit() {
        guard !loop.armed && !loop.recording else {
            notice = "Finish or disarm recording before fitting your touch."
            return
        }
        let revert = pressureFit?.hearingFit == true
        live.active = false
        showingTakeMixer = false
        showingPressure = true
        editingAftertouch = false
        calibrationHint = nil
        let held = player.measurePressure(capturing) && capturing
        measurement = PressureMeasurement(held: held)
        var fit = PressureFit(shared: !rawActive)
        if held {
            fit.phase = .retry
            fit.message = "Lift before you start."
        }
        pressureFit = fit
        if revert { refreshPressure() }
    }

    // A fallback to shared force can enqueue an empty frame before the
    // source-change notification. Fence it off, including a queued lift.
    func pressureSourceChanged() {
        guard capturing, let fit = pressureFit else { return }
        if fit.shared == rawActive || fit.phase == .waiting {
            retryPressureFit()
        }
    }

    func tunePressureFit(_ step: Int) -> Bool {
        guard var fit = pressureFit, var curve = fit.proposed else { return false }
        curve.sensitivity = unit((curve.sensitivity * 100 + Double(step)).rounded() / 100)
        fit.proposed = curve
        fit.hearingFit = true
        pressureFit = fit
        refreshPressure()
        return true
    }

    func updatePressureFit(_ changes: [HandPipeline.Change]) {
        guard var fit = pressureFit, fit.phase != .comparing else { return }
        for batch in changes {
            guard let sample = batch.pressureSample else { continue }
            fit.shared = !rawActive
            measurement.consume(sample, fit: &fit)
            if fit.phase == .comparing { break }
        }
        if fit != pressureFit { pressureFit = fit }
        if fit.phase == .comparing {
            player.measurePressure(false)
            refreshPressure()
        }
    }

    func comparePressureFit(_ useFit: Bool) {
        guard let fit = pressureFit, fit.phase == .comparing, fit.hearingFit != useFit else { return }
        pressureFit?.hearingFit = useFit
        refreshPressure()
    }

    func clearPressureFit() {
        guard pressureFit != nil else { return }
        pressureFit = nil
        player.measurePressure(false)
        measurement = PressureMeasurement()
    }

    func cancelPressureFit() {
        let revert = pressureFit?.hearingFit == true
        clearPressureFit()
        if revert { refreshPressure() }
    }

    func keepPressureFit() {
        guard let fit = pressureFit, fit.phase == .comparing, let curve = fit.proposed else { return }
        pressureCurve = curve
        calibrationHint = "Fitted to your touch. Play to feel the new range."
        save()
    }
}
