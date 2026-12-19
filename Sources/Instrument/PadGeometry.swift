import AppKit
#if !APP_STORE
import IOKit
#endif

/// Geometry of the active sensor area, in physical millimetres and logical
/// screen points. Read when the window changes displays or display mode.
struct PadGeometry: Equatable {
    // Only the two sensor extents are reported. The glass fillet is an
    // estimate in physical units, editable independently of touch mapping.
    static let defaultCornerMM: CGFloat = 4
    let widthMM, heightMM: CGFloat
    let displayWidthMM, displayHeightMM: CGFloat
    let scaleX, scaleY: CGFloat
    let autoDetected, isBuiltin: Bool

    @MainActor static func read(screen: NSScreen?) -> Self {
        guard let screen = screen ?? NSScreen.main,
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return Self() }
        let id = CGDirectDisplayID(number.uint32Value)
        // The whole panel determines the physical pitch. Using the visible
        // frame or the backing texture here would make the pad change size
        // with the Dock, the notch, or a Retina scaling change.
        return Self(
            screenPoints: screen.frame.size, displayMM: CGDisplayScreenSize(id),
            sensorMM: builtinSensorMM, isBuiltin: CGDisplayIsBuiltin(id) != 0)
    }

    #if APP_STORE
    // Use the calibrated or default dimensions without querying the IORegistry.
    private static let builtinSensorMM: CGSize? = nil
    #else
    /// Only inspect dimensions. This never opens a touch stream and does
    /// not depend on the optional raw-contact framework being enabled.
    private static let builtinSensorMM: CGSize? = {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("AppleMultitouchDevice"), &iterator
        ) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while true {
            let device = IOIteratorNext(iterator)
            guard device != 0 else { return nil }
            defer { IOObjectRelease(device) }
            func number(_ key: String) -> NSNumber? {
                IORegistryEntryCreateCFProperty(device, key as CFString, kCFAllocatorDefault, 0)?
                    .takeRetainedValue() as? NSNumber
            }
            guard number("MT Built-In")?.boolValue == true,
                let width = number("Sensor Surface Width"), let height = number("Sensor Surface Height")
            else { continue }
            // AppleMultitouchDevice reports hundredths of a millimetre.
            let mm = CGSize(width: width.doubleValue / 100, height: height.doubleValue / 100)
            if validSensor(mm) { return mm }
        }
    }()
    #endif

    private static func validSensor(_ mm: CGSize) -> Bool {
        (55...240).contains(mm.width) && (35...160).contains(mm.height)
            && (1.05...2.5).contains(mm.width / mm.height)
    }

    init(screenPoints: CGSize = .zero, displayMM: CGSize = .zero, sensorMM: CGSize? = nil, isBuiltin: Bool = false) {
        self.isBuiltin = isBuiltin
        let knownSensor = sensorMM.flatMap { Self.validSensor($0) ? $0 : nil }
        widthMM = knownSensor?.width ?? 130
        heightMM = knownSensor?.height ?? 80
        let knownFrame = (100...32_768).contains(screenPoints.width) && (100...32_768).contains(screenPoints.height)
        let frame = knownFrame ? screenPoints : CGSize(width: 1440, height: 900)
        var physical = displayMM
        // CG can supply the unrotated EDID dimensions of a portrait display.
        if (frame.width > frame.height) != (physical.width > physical.height) {
            physical = CGSize(width: displayMM.height, height: displayMM.width)
        }
        let wide = physical.width > 0 ? frame.width / physical.width : 0
        let high = physical.height > 0 ? frame.height / physical.height : 0
        // Core Graphics reports an assumed 72 dpi on screens with no EDID.
        // External displays may also be displaced relative to the laptop.
        let plausible = knownFrame && (0.3...15).contains(wide) && (0.3...15).contains(high)
            && abs(wide / high - 1) < 0.055
        let assumed = abs(wide - 72 / 25.4) < 0.002 && abs(high - 72 / 25.4) < 0.002
        autoDetected = isBuiltin && knownSensor != nil && plausible && !assumed
        let fallback: CGFloat = isBuiltin || !knownFrame ? 4.5 : 72 / 25.4
        scaleX = plausible ? wide : fallback
        scaleY = plausible ? high : fallback
        displayWidthMM = frame.width / scaleX
        displayHeightMM = frame.height / scaleY
    }

    /// A measured display width calibrates both axes on square-pixel panels.
    /// A zero preference restores just that dimension to its automatic value.
    func size(widthMM: CGFloat = 0, heightMM: CGFloat = 0, displayWidthMM: CGFloat = 0) -> CGSize {
        let width = (20...500).contains(widthMM) ? widthMM : self.widthMM
        let height = (20...500).contains(heightMM) ? heightMM : self.heightMM
        let measured = calibratedScale(displayWidthMM)
        return CGSize(width: width * (measured ?? scaleX), height: height * (measured ?? scaleY))
    }

    func cornerRadius(mm: CGFloat = 0, displayWidthMM: CGFloat = 0) -> CGFloat {
        offset(pointsForMM: (1...20).contains(mm) ? mm : Self.defaultCornerMM, displayWidthMM: displayWidthMM)
    }

    func offset(pointsForMM mm: CGFloat, displayWidthMM: CGFloat = 0) -> CGFloat {
        guard mm.isFinite else { return 0 }
        return mm * (calibratedScale(displayWidthMM) ?? scaleX)
    }

    private func calibratedScale(_ width: CGFloat) -> CGFloat? {
        (60...5_000).contains(width) ? scaleX * displayWidthMM / width : nil
    }
}
